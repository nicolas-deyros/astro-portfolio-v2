#!/usr/bin/env bash
set -euo pipefail

# Inspect or resolve pending Adversarial Review verdicts (.claude/adversarial-review/*/verdict.md).
# Designed for manual checks, Claude Code's SessionStart hook (--hook), and Antigravity's SessionStart hook (--agy-hook).
#
# Usage:
#   ./tools/adv-review-pending.sh                  # List pending verdicts with Accepted findings
#   ./tools/adv-review-pending.sh --hook           # Silent if none; prints concise notice for Claude Code
#   ./tools/adv-review-pending.sh --agy-hook       # Antigravity SessionStart hook (emits injectSteps JSON if pending, {} otherwise)
#   ./tools/adv-review-pending.sh --resolve <path> # Mark a run directory (or verdict.md) as resolved

MODE="list"
RESOLVE_TARGET=""

while [[ $# -gt 0 ]]; do
	case "$1" in
		--hook)
			MODE="hook"
			shift
			;;
		--agy-hook)
			MODE="agy-hook"
			shift
			;;
		--resolve)
			[[ $# -ge 2 ]] || { echo "Error: --resolve requires a run directory or verdict.md path" >&2; exit 1; }
			MODE="resolve"
			RESOLVE_TARGET="$2"
			shift 2
			;;
		-h|--help)
			sed -n '3,12p' "$0" | sed 's/^# \{0,1\}//'
			exit 0
			;;
		*)
			echo "Error: Unknown option '$1'" >&2
			exit 1
			;;
	esac
done

# Resolve repository root and common main repo root (works in linked worktrees and non-git dirs)
if REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)"; then
	GIT_COMMON_DIR="$(git -C "$REPO_ROOT" rev-parse --git-common-dir 2>/dev/null || true)"
	if [[ -n "$GIT_COMMON_DIR" && -d "$REPO_ROOT/$GIT_COMMON_DIR" ]]; then
		MAIN_REPO_ROOT="$(cd "$REPO_ROOT/$GIT_COMMON_DIR/.." && pwd -P)"
	elif [[ -n "$GIT_COMMON_DIR" && -d "$GIT_COMMON_DIR" ]]; then
		MAIN_REPO_ROOT="$(cd "$GIT_COMMON_DIR/.." && pwd -P)"
	else
		MAIN_REPO_ROOT="$(cd "$REPO_ROOT" && pwd -P)"
	fi
	REPO_ROOT="$(cd "$REPO_ROOT" && pwd -P)"
else
	REPO_ROOT="$(pwd -P)"
	MAIN_REPO_ROOT="$REPO_ROOT"
fi

REVIEW_DIR="${MAIN_REPO_ROOT}/.claude/adversarial-review"

count_accepted_findings() {
	python3 - "$1" <<'PY'
import re, sys
from pathlib import Path

text = Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace")
lines = text.splitlines()

def split_row(line: str):
    # GFM tables may omit the outer pipes, but a row always has at least one pipe
    s = line.strip()
    if "|" not in s:
        return None
    if s.startswith("|"):
        s = s[1:]
    if s.endswith("|") and not s.endswith("\\|"):
        s = s[:-1]
    return [c.strip() for c in re.split(r"(?<!\\)\|", s)]

def is_separator(cells) -> bool:
    return bool(cells) and all(re.fullmatch(r":?-+:?", c) for c in cells)

def mask_fences(lines):
    # Tables inside fenced code blocks are examples, not findings
    out, fence = [], None
    for line in lines:
        # Any indent: fences inside list items are examples too
        m = re.match(r"^[ \t]*(`{3,}|~{3,})", line)
        if fence is None:
            # A backtick fence's info string cannot hold a backtick: that line is an inline code span
            if m and not (m.group(1)[0] == "`" and "`" in line[m.end():]):
                fence = m.group(1)
                out.append("")
                continue
            out.append(line)
        else:
            if m and m.group(1)[0] == fence[0] and len(m.group(1)) >= len(fence) and not line.strip().strip(fence[0]):
                fence = None
            out.append("")
    return out

lines = mask_fences(lines)

accepted = 0
severities = []
i = 0
while i < len(lines):
    header = split_row(lines[i])
    if header and i + 1 < len(lines):
        sep = split_row(lines[i + 1])
        if sep and len(sep) == len(header) and is_separator(sep):
            status_idx = next(
                (idx for idx, h in enumerate(header) if re.search(r"\bstatus\b", h, re.IGNORECASE)),
                None,
            )
            severity_idx = next(
                (idx for idx, h in enumerate(header) if re.search(r"\bseverity\b", h, re.IGNORECASE)),
                None,
            )
            i += 2
            while i < len(lines):
                row = split_row(lines[i])
                if not row:
                    break
                if status_idx is not None and status_idx < len(row):
                    if re.match(r"^[^a-zA-Z]*accepted(?![a-z])", row[status_idx], re.IGNORECASE):
                        accepted += 1
                        cell = row[severity_idx] if severity_idx is not None and severity_idx < len(row) else ""
                        word = re.search(r"\b(critical|high|medium|low)\b", cell, re.IGNORECASE)
                        severities.append(word.group(1).capitalize() if word else "unrated")
                i += 1
            continue
    i += 1

order = ["Critical", "High", "Medium", "Low", "unrated"]
rated = any(s != "unrated" for s in severities)
print(accepted, ", ".join(f"{severities.count(s)} {s}" for s in order if s in severities) if rated else "", sep="\t")
PY
}

# Says so when the reviewed branch has moved since the review (runs without target.txt say nothing)
stale_note() { # $1: run directory
	local sha="" ref="" moved
	[[ -f "$1/target.txt" ]] && read -r sha ref <"$1/target.txt"
	[[ -n "$sha" && -n "$ref" ]] || return 0
	moved="$(git -C "$MAIN_REPO_ROOT" rev-list --count "${sha}..${ref}" 2>/dev/null)" || return 0
	[[ "$moved" == 0 ]] || printf '(stale: %s has %s new commit(s) since this review)' "${ref#refs/heads/}" "$moved"
}

if [[ "$MODE" == "resolve" ]]; then
	if [[ -z "$RESOLVE_TARGET" ]]; then
		echo "Error: --resolve requires a non-empty run directory or verdict.md path" >&2
		exit 1
	fi
	if [[ ! -d "$REVIEW_DIR" ]]; then
		echo "Error: Review directory not found: $REVIEW_DIR" >&2
		exit 1
	fi
	CANON_REVIEW_DIR="$(cd "$REVIEW_DIR" && pwd -P)"

	# A run directory wins over a local path of the same name; any existing path only feeds the error below
	candidate=""
	for strict in true false; do
		for probe in \
			"${REVIEW_DIR}/${RESOLVE_TARGET}" \
			"$RESOLVE_TARGET" \
			"${MAIN_REPO_ROOT}/${RESOLVE_TARGET}"; do
			if [[ "$strict" == true && ! -f "$probe/verdict.md" && ! ( -f "$probe" && "$(basename "$probe")" == verdict.md ) ]]; then
				continue
			fi
			if [[ -e "$probe" ]]; then
				candidate="$probe"
				break 2
			fi
		done
	done

	if [[ -z "$candidate" ]]; then
		echo "Error: Run directory not found: $RESOLVE_TARGET" >&2
		exit 1
	fi

	if [[ -f "$candidate" ]]; then
		candidate="$(dirname "$candidate")"
	fi
	if [[ ! -d "$candidate" ]]; then
		echo "Error: Not a directory: $RESOLVE_TARGET" >&2
		exit 1
	fi

	CANON_TARGET="$(cd "$candidate" && pwd -P)"
	if [[ "$(dirname "$CANON_TARGET")" != "$CANON_REVIEW_DIR" || ! -f "${CANON_TARGET}/verdict.md" ]]; then
		echo "Error: Target must be a run directory under ${CANON_REVIEW_DIR} containing verdict.md: $RESOLVE_TARGET" >&2
		exit 1
	fi

	printf 'resolved %s\n' "$(date -Iseconds)" > "${CANON_TARGET}/.resolved"
	echo "Marked as resolved: ${CANON_TARGET}/.resolved"
	exit 0
fi

if [[ "$MODE" == "agy-hook" && ! -t 0 ]]; then
	cat >/dev/null || true
fi

# Reviewers and the judge need a fresh context, without pending verdicts
if [[ "$MODE" == "agy-hook" && -n "${ADV_REVIEW_HEADLESS:-}" ]]; then
	echo '{}'
	exit 0
fi

[[ -d "$REVIEW_DIR" ]] || {
	if [[ "$MODE" == "list" ]]; then
		echo "No pending adversarial review verdicts."
	elif [[ "$MODE" == "agy-hook" ]]; then
		echo '{}'
	fi
	exit 0
}

PENDING_LINES=()

while IFS= read -r verdict; do
	[[ -f "$verdict" ]] || continue
	run_dir="$(dirname "$verdict")"
	[[ -f "${run_dir}/.resolved" ]] && continue

	IFS=$'\t' read -r accepted_count breakdown <<< "$(count_accepted_findings "$verdict")"
	if (( accepted_count > 0 )); then
		run_name="$(basename "$run_dir")"
		if [[ "$REPO_ROOT" == "$MAIN_REPO_ROOT" ]]; then
			display_path=".claude/adversarial-review/${run_name}/verdict.md"
		else
			display_path="${REVIEW_DIR}/${run_name}/verdict.md"
		fi
		note="$(stale_note "$run_dir")"
		PENDING_LINES+=("${run_name}|${accepted_count} Accepted${breakdown:+ (${breakdown})}|${display_path}${note:+ ${note}}")
	fi
done < <(find "$REVIEW_DIR" -mindepth 2 -maxdepth 2 -name 'verdict.md' | sort -r)

if [[ ${#PENDING_LINES[@]} -eq 0 ]]; then
	if [[ "$MODE" == "list" ]]; then
		echo "No pending adversarial review verdicts."
	elif [[ "$MODE" == "agy-hook" ]]; then
		echo '{}'
	fi
	exit 0
fi

if [[ "$MODE" == "hook" ]]; then
	echo "[Adversarial Review] There are ${#PENDING_LINES[@]} pending verdict(s) with Accepted findings:"
	for entry in "${PENDING_LINES[@]}"; do
		IFS='|' read -r run_name count display_path <<< "$entry"
		echo "  - ${run_name}: ${count} -> ${display_path}"
	done
	echo "Tell the user in your reply and ask whether to run Phase 4 (red test -> fix -> ./tools/verify-repo.sh green -> ./tools/adv-review-pending.sh --resolve <folder>)."
elif [[ "$MODE" == "agy-hook" ]]; then
	{
		echo "[Adversarial Review] There are ${#PENDING_LINES[@]} pending verdict(s) with Accepted findings:"
		for entry in "${PENDING_LINES[@]}"; do
			IFS='|' read -r run_name count display_path <<< "$entry"
			echo "  - ${run_name}: ${count} -> ${display_path}"
		done
		echo "Tell the user in your reply and ask whether to run Phase 4 (red test -> fix -> ./tools/verify-repo.sh green -> ./tools/adv-review-pending.sh --resolve <folder>)."
	} | python3 -c 'import json, sys; print(json.dumps({"injectSteps": [{"systemMessage": {"systemMessage": sys.stdin.read().rstrip("\n")}}]}))'
else
	echo "Pending adversarial review verdicts (${#PENDING_LINES[@]}):"
	for entry in "${PENDING_LINES[@]}"; do
		IFS='|' read -r run_name count display_path <<< "$entry"
		echo "  - ${run_name}: ${count} -> ${display_path}"
	done
fi
