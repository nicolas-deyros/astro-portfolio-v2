#!/usr/bin/env bash
set -euo pipefail

# Adversarial Review automation (detached ephemeral worktrees + parallel agy reviewers)
# Usage:
#   ./tools/adv-review.sh <target-branch-or-commit> [base-branch] [options]
#
# Options:
#   --wip <author-worktree>   Also snapshot uncommitted changes (tracked + untracked) from an author worktree
#   --judge                   Run Phase 3 (Verification Judge) sequentially after reviewers complete
#   --judge-from <dir>        Skip the reviewers: grade review-1.md and review-2.md from <dir> (implies --judge)
#   --format <md|json>        Output format for reviewer reports (default: md)
#   --timeout <duration>      Timeout per agy headless run (default: 15m, passed to agy --print-timeout)
#   --model <model>           Optional model override passed to agy --model
#   -h, --help                Show this help

usage() {
	cat <<'EOF'
Usage:
  adv-review.sh <target-branch-or-commit> [base-branch] [options]

Options:
  --wip <author-worktree>   Snapshot uncommitted changes from an author worktree (non-destructive)
  --judge                   Run Phase 3 (Verification Judge) after reviewers and save verdict.md
  --judge-from <dir>        Skip the reviewers and grade review-1.md and review-2.md from <dir> (implies --judge)
  --format <md|json>        Reviewer output format: md (default) or json
  --timeout <duration>      Timeout per agy call (default: 15m)
  --model <model>           Optional model override for agy
  -h, --help                Show this help

Examples:
  ./tools/adv-review.sh feat/v1
  ./tools/adv-review.sh feat/v1 main --judge
  ./tools/adv-review.sh HEAD main --wip .claude/worktrees/feat-example
EOF
}

TARGET_REF=""
BASE_REF=""
WIP_DIR=""
RUN_JUDGE=false
JUDGE_FROM=""
OUTPUT_FORMAT="md"
PRINT_TIMEOUT="15m"
MODEL_OVERRIDE=""

while [[ $# -gt 0 ]]; do
	case "$1" in
		--wip)
			[[ $# -ge 2 ]] || { echo "Error: --wip requires a directory path" >&2; exit 1; }
			WIP_DIR="$2"
			shift 2
			;;
		--judge)
			RUN_JUDGE=true
			shift
			;;
		--judge-from)
			[[ $# -ge 2 ]] || { echo "Error: --judge-from requires a directory" >&2; exit 1; }
			JUDGE_FROM="$2"
			RUN_JUDGE=true
			shift 2
			;;
		--format)
			[[ $# -ge 2 ]] || { echo "Error: --format requires md or json" >&2; exit 1; }
			OUTPUT_FORMAT="$2"
			[[ "$OUTPUT_FORMAT" == "md" || "$OUTPUT_FORMAT" == "json" ]] || {
				echo "Error: --format must be 'md' or 'json'" >&2
				exit 1
			}
			shift 2
			;;
		--timeout)
			[[ $# -ge 2 ]] || { echo "Error: --timeout requires a duration (e.g. 5m)" >&2; exit 1; }
			PRINT_TIMEOUT="$2"
			shift 2
			;;
		--model)
			[[ $# -ge 2 ]] || { echo "Error: --model requires a model name" >&2; exit 1; }
			MODEL_OVERRIDE="$2"
			shift 2
			;;
		-h|--help)
			usage
			exit 0
			;;
		-*)
			echo "Error: Unknown option '$1'" >&2
			usage >&2
			exit 1
			;;
		*)
			if [[ -z "$TARGET_REF" ]]; then
				TARGET_REF="$1"
			elif [[ -z "$BASE_REF" ]]; then
				BASE_REF="$1"
			else
				echo "Error: Unexpected positional argument '$1'" >&2
				usage >&2
				exit 1
			fi
			shift
			;;
	esac
done

if [[ -z "$TARGET_REF" ]]; then
	echo "Error: Missing <target-branch-or-commit>" >&2
	usage >&2
	exit 1
fi

if ! command -v agy >/dev/null 2>&1; then
	echo "Error: 'agy' CLI not found in PATH." >&2
	exit 1
fi

REPO_ROOT="$(git rev-parse --show-toplevel)"
REPO_NAME="$(basename "$REPO_ROOT")"
PARENT_DIR="$(dirname "$REPO_ROOT")"

# Verdicts belong to the main checkout even when this runs from a linked worktree
MAIN_ROOT="$(cd "$(git -C "$REPO_ROOT" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)"

# Auto-detect default base branch if omitted
if [[ -z "$BASE_REF" ]]; then
	if ORIGIN_HEAD="$(git -C "$REPO_ROOT" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null)"; then
		BASE_REF="${ORIGIN_HEAD#origin/}"
	elif git -C "$REPO_ROOT" rev-parse --verify --quiet main >/dev/null; then
		BASE_REF="main"
	else
		BASE_REF="master"
	fi
fi

# Resolve target commit
TARGET_COMMIT="$(git -C "$REPO_ROOT" rev-parse --verify "${TARGET_REF}^{commit}")" || {
	echo "Error: Cannot resolve target ref '$TARGET_REF'" >&2
	exit 1
}
BASE_COMMIT="$(git -C "$REPO_ROOT" rev-parse --verify "${BASE_REF}^{commit}")" || {
	echo "Error: Cannot resolve base ref '$BASE_REF'" >&2
	exit 1
}

if [[ -n "$WIP_DIR" ]]; then
	WIP_DIR="$(cd "$WIP_DIR" && pwd)"
	if ! git -C "$WIP_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
		echo "Error: --wip path '$WIP_DIR' is not a git worktree." >&2
		exit 1
	fi
	TARGET_COMMIT="$(git -C "$WIP_DIR" rev-parse HEAD)"
fi

# Shell code that runs on the host comes from the base commit, never from the reviewed branch,
# even when that branch is the one checked out here.
TRUSTED_DIR="$(mktemp -d)"
trap 'rm -rf "$TRUSTED_DIR"' EXIT
trusted_source() {
	local rel="$1"
	git -C "$REPO_ROOT" cat-file -e "$BASE_COMMIT:$rel" 2>/dev/null || return 1
	mkdir -p "$TRUSTED_DIR/$(dirname "$rel")"
	git -C "$REPO_ROOT" show "$BASE_COMMIT:$rel" >"$TRUSTED_DIR/$rel"
	# shellcheck disable=SC1090
	source "$TRUSTED_DIR/$rel" "${@:2}"
}

# Initialize Node/NVM environment in current shell only for Node repos
if [[ -f "$REPO_ROOT/package.json" ]]; then
	cd "$REPO_ROOT"
	# --node-only: npm ci would run the reviewed branch's lifecycle scripts on the host
	trusted_source scripts/setup-worktree.sh --quiet --node-only || true
fi

# Load project-specific review rules if present, with generic fallbacks
trusted_source .agents/review-config.sh || true
: "${HARNESS_TEST_CMD:=./tools/verify-repo.sh (or ./scripts/setup-worktree.sh -- npm test)}"
: "${HARNESS_ISOLATION_RULES:=isolate any filesystem, database, config, or network side effects inside temporary directories (e.g. mktemp -d). Never touch real user config/data directories or system services.}"
: "${HARNESS_REVIEWER_1_FOCUS:=Focus aggressively on core logic, input validation, boundary conditions, concurrency/state corruption, and security vulnerabilities in the changed production code.}"
: "${HARNESS_REVIEWER_2_FOCUS:=Focus aggressively on hollow or brittle tests, missing negative/error-path coverage, resource leaks, error-handling gaps, and UX/CLI/state synchronization bugs in the changed code and tests.}"

# The harness's own files come from upstream and have their own self-check: reviewing them in every project
# only breeds findings about the harness. Set HARNESS_REVIEW_EXCLUDE="" in review-config.sh to review them.
: "${HARNESS_REVIEW_EXCLUDE=tools/adv-review.sh tools/adv-review-pending.sh tools/adv-review-watch.sh tools/verify-repo.sh tools/judge-calibration.sh scripts/setup-worktree.sh .agents/hooks.json .agents/review-config.example.sh .agents/skills/adversarial-review .agents/skills/harness-improve .githooks}"
EXCLUDE_SPECS=()
EXCLUDE_STR=""
for p in $HARNESS_REVIEW_EXCLUDE; do
	EXCLUDE_SPECS+=(":(exclude)$p")
	EXCLUDE_STR+=" ':(exclude)$p'"
done

# Verify there is something to review
DIFF_STAT="$(git -C "$REPO_ROOT" diff --stat "${BASE_COMMIT}...${TARGET_COMMIT}" -- . "${EXCLUDE_SPECS[@]}")"
if [[ -z "$DIFF_STAT" && -z "$WIP_DIR" ]]; then
	echo "Nothing to review: no diff between '$BASE_REF' ($BASE_COMMIT) and '$TARGET_REF' ($TARGET_COMMIT)." >&2
	exit 0
fi

# Prepare report directory (gitignored under .claude/adversarial-review/)
TIMESTAMP="$(date +%Y%m%d-%H%M%S)-$$"
BRANCH_SLUG="$(printf '%s' "$TARGET_REF" | tr '/: ' '---' | tr -cd 'a-zA-Z0-9._-')"
RUN_DIR="$MAIN_ROOT/.claude/adversarial-review/${BRANCH_SLUG}-${TIMESTAMP}"
mkdir -p "$RUN_DIR"

EXT="$OUTPUT_FORMAT"
REVIEW_1_FILE="$RUN_DIR/review-1.${EXT}"
REVIEW_2_FILE="$RUN_DIR/review-2.${EXT}"
VERDICT_FILE="$RUN_DIR/verdict.md"
LOG_1_FILE="$RUN_DIR/review-1.stderr.log"
LOG_2_FILE="$RUN_DIR/review-2.stderr.log"
WIP_PATCH_FILE="$RUN_DIR/wip.patch"
WIP_FULL_PATCH_FILE="$RUN_DIR/wip-full.patch"

WT_1="${PARENT_DIR}/${REPO_NAME}-review-1-${TIMESTAMP}"
WT_2="${PARENT_DIR}/${REPO_NAME}-review-2-${TIMESTAMP}"
WT_JUDGE="${PARENT_DIR}/${REPO_NAME}-review-judge-${TIMESTAMP}"

cleanup() {
	rm -rf "$TRUSTED_DIR"
	local wt
	for wt in "$WT_1" "$WT_2" "$WT_JUDGE"; do
		if [[ -d "$wt" ]]; then
			git -C "$REPO_ROOT" worktree remove --force "$wt" >/dev/null 2>&1 || rm -rf "$wt"
		fi
	done
	git -C "$REPO_ROOT" worktree prune >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

# The reviewed branch must not instruct its own reviewer: agent config comes from the base commit.
# Its changes to these files are still visible in the diff.
# Removes whatever the reviewed branch put at a path (file, directory, symlink), never following a symlink out of the worktree
clear_path() {
	local cur="$1" part
	local -a parts
	IFS=/ read -ra parts <<<"$2"
	for part in "${parts[@]}"; do
		cur="$cur/$part"
		if [[ -L "$cur" ]]; then
			rm -f -- "$cur"
			return 0
		fi
		[[ -e "$cur" ]] || return 0
	done
	rm -rf -- "$cur"
}

use_base_instructions() {
	local wt_path="$1" path
	local pattern='(^|/)(\.agents|\.claude|\.gemini)(/|$)|(^|/)(AGENTS|CLAUDE|GEMINI)\.md$'
	local -a trusted=()

	while IFS= read -r -d '' path; do
		git -C "$wt_path" update-index --skip-worktree -- "$path" 2>/dev/null || true # fails for untracked WIP files
		rm -f -- "$wt_path/$path"
	done < <(git -C "$wt_path" ls-files --cached --others -z | grep -zE "$pattern" || true)

	mapfile -d '' trusted < <(git -C "$REPO_ROOT" ls-tree -r -z --name-only "$BASE_COMMIT" | grep -zE "$pattern" || true)
	for path in "${trusted[@]}"; do
		clear_path "$wt_path" "$path"
	done
	if (( ${#trusted[@]} )); then
		git -C "$REPO_ROOT" archive "$BASE_COMMIT" -- "${trusted[@]}" | tar -x -C "$wt_path"
	fi

	# agy runs hooks.json on the host, so review sessions get none at all
	clear_path "$wt_path" .agents/hooks.json
}

setup_worktree() {
	local wt_path="$1"

	git -C "$REPO_ROOT" worktree add --detach "$wt_path" "$TARGET_COMMIT" >/dev/null 2>&1

	# Apply uncommitted WIP snapshot non-destructively (never mutates author's git index)
	if [[ -n "$WIP_DIR" ]]; then
		if [[ -s "$WIP_PATCH_FILE" ]]; then
			git -C "$wt_path" apply --whitespace=nowarn "$WIP_PATCH_FILE"
		fi
		while IFS= read -r -d '' untracked; do
			mkdir -p "$wt_path/$(dirname "$untracked")"
			cp -a "$WIP_DIR/$untracked" "$wt_path/$untracked"
		done < <(git -C "$WIP_DIR" ls-files --others --exclude-standard -z)
	fi

	use_base_instructions "$wt_path"

	# Link dependencies only: scripts from the reviewed branch must never run on the host, outside the sandbox
	if [[ -d "$REPO_ROOT/node_modules" ]]; then
		clear_path "$wt_path" node_modules
		ln -s "$REPO_ROOT/node_modules" "$wt_path/node_modules"
	fi
}

echo "[adv-review] Target : $TARGET_REF (${TARGET_COMMIT:0:8})"
echo "[adv-review] Base   : $BASE_REF (${BASE_COMMIT:0:8})"
[[ -n "$WIP_DIR" ]] && echo "[adv-review] WIP    : $WIP_DIR"
echo "[adv-review] Output : $RUN_DIR"

if [[ -n "$WIP_DIR" ]]; then
	git -C "$WIP_DIR" diff --binary HEAD > "$WIP_PATCH_FILE"
	# Reviewer worktrees hide the agent config files, so hand them every uncommitted change as a patch,
	# untracked files included. A temporary index keeps the author's own index untouched.
	wip_index="$(mktemp -u)"
	GIT_INDEX_FILE="$wip_index" git -C "$WIP_DIR" read-tree HEAD
	GIT_INDEX_FILE="$wip_index" git -C "$WIP_DIR" add -A
	GIT_INDEX_FILE="$wip_index" git -C "$WIP_DIR" diff --cached --binary HEAD > "$WIP_FULL_PATCH_FILE"
	rm -f "$wip_index"
fi

# Tells the repo's agy hooks that these sessions are headless reviews
export ADV_REVIEW_HEADLESS=1

if [[ -n "$JUDGE_FROM" ]]; then
	[[ -s "$JUDGE_FROM/review-1.md" && -s "$JUDGE_FROM/review-2.md" ]] || { echo "Error: --judge-from needs non-empty review-1.md and review-2.md in $JUDGE_FROM" >&2; exit 1; }
	cp "$JUDGE_FROM/review-1.md" "$REVIEW_1_FILE"
	cp "$JUDGE_FROM/review-2.md" "$REVIEW_2_FILE"
	STATUS_1=0
	STATUS_2=0
else # the reviewer block below is not indented, to keep the diff small
echo "[adv-review] Creating isolated detached worktrees..."
setup_worktree "$WT_1"
setup_worktree "$WT_2"

FORMAT_INSTRUCTION="Return a structured Markdown report."
AGY_OUT_FMT="text"
if [[ "$OUTPUT_FORMAT" == "json" ]]; then
	FORMAT_INSTRUCTION="Return a valid JSON object with a 'findings' array (each item having file, line, reproduction, expected, actual, severity, confidence)."
	AGY_OUT_FMT="json"
fi

DIFF_CMD="git diff ${BASE_COMMIT}...HEAD -- .${EXCLUDE_STR}"
if [[ -n "$WIP_DIR" ]]; then
	DIFF_CMD="git diff ${BASE_COMMIT}...HEAD -- .${EXCLUDE_STR} AND read ${WIP_FULL_PATCH_FILE}, the complete uncommitted diff of the author, including changes to agent config files (CLAUDE.md, .agents/, .claude/) that are hidden from this worktree"
fi

COMMON_RULES="You are an independent adversarial code reviewer following the adversarial-review skill (Phase 1 and Phase 2 ONLY).
STRICT ROLE BOUNDARY:
- Operate strictly in read-only reporting mode. Do NOT modify production source files, test files, or create commits.
- Inspect changes using: ${DIFF_CMD}
- You MAY run verification via ${HARNESS_TEST_CMD} (or one-off reproduction scripts placed inside this disposable worktree).
- ISOLATION: ${HARNESS_ISOLATION_RULES}
- Do NOT praise the code or summarize what works.
- Competitive scoring: you only score points for verified, reproducible bugs; fabricated or non-reproducible claims are penalized.
- Every finding MUST include: (1) Exact file path and line number, (2) Concrete reproduction input or scenario, (3) Expected behavior vs. actual broken behavior, (4) Severity (Critical, High, Medium, Low) and confidence level.
- If you find zero verified bugs, state 'No verified bugs found.'
- You have at most ${PRINT_TIMEOUT} of wall-clock time. Deliver your report before it runs out.
- Only if the environment kept you from running the tests or verifying the code, add a line starting with 'ENVIRONMENT PROBLEM:' that says what failed.
- ${FORMAT_INSTRUCTION}"

PROMPT_1="${COMMON_RULES}

REVIEWER 1 SPECIALIZATION:
${HARNESS_REVIEWER_1_FOCUS}"

PROMPT_2="${COMMON_RULES}

REVIEWER 2 SPECIALIZATION:
${HARNESS_REVIEWER_2_FOCUS}"

AGY_COMMON_ARGS=(--sandbox --dangerously-skip-permissions --output-format "$AGY_OUT_FMT" --print-timeout "$PRINT_TIMEOUT")
if [[ -n "$MODEL_OVERRIDE" ]]; then
	AGY_COMMON_ARGS+=(--model "$MODEL_OVERRIDE")
fi

echo "[adv-review] Launching Reviewer 1 and Reviewer 2 in parallel..."

(
	cd "$WT_1"
	agy -p "$PROMPT_1" "${AGY_COMMON_ARGS[@]}" > "$REVIEW_1_FILE" 2> "$LOG_1_FILE"
) &
PID_1=$!

(
	cd "$WT_2"
	agy -p "$PROMPT_2" "${AGY_COMMON_ARGS[@]}" > "$REVIEW_2_FILE" 2> "$LOG_2_FILE"
) &
PID_2=$!

STATUS_1=0
STATUS_2=0
wait "$PID_1" || STATUS_1=$?
wait "$PID_2" || STATUS_2=$?

echo "[adv-review] Reviewer 1 finished (exit $STATUS_1) -> $REVIEW_1_FILE"
echo "[adv-review] Reviewer 2 finished (exit $STATUS_2) -> $REVIEW_2_FILE"
fi

# A failed or empty report must never pass as a clean review, and a judge must not grade it
if [[ "$STATUS_1" -ne 0 || "$STATUS_2" -ne 0 || ! -s "$REVIEW_1_FILE" || ! -s "$REVIEW_2_FILE" ]]; then
	echo "Error: A reviewer failed or wrote an empty report (timeout?). Judge skipped. Check *.stderr.log in $RUN_DIR." >&2
	exit 1
fi

if [[ "$RUN_JUDGE" == true ]]; then
	echo "[adv-review] Launching Phase 3 Verification Judge..."
	setup_worktree "$WT_JUDGE"

	JUDGE_PROMPT="You are the Verification Judge (Phase 3 of the adversarial-review skill).
Read both reviewer reports:
- Reviewer 1: ${REVIEW_1_FILE}
- Reviewer 2: ${REVIEW_2_FILE}

Your mandate:
1. Do NOT modify production code or create commits.
2. For every finding reported by Reviewer 1 and Reviewer 2, reproduce or verify it directly against the code and runtime in this worktree (using ${HARNESS_TEST_CMD}; ISOLATION: ${HARNESS_ISOLATION_RULES}).
3. Reject findings that rely on impossible inputs already blocked by the runtime/parser or behavior explicitly allowed by the contract.
4. Deduplicate overlapping findings from both reviewers into a single canonical issue.
5. Produce a Markdown Verdict Table with columns: ID | Finding | Source Reviewer | Status (Accepted / Rejected / Noted) | Severity | Technical Justification.
6. Use Noted, never Accepted, for a Low finding that only reports missing test coverage or an untested branch while the code behaves correctly. Keep it in the table, but leave it out of the Handoff.
7. After the table, include a concise 'Handoff to Author (Phase 4)' section listing only Accepted findings with exact reproduction steps so the author agent can write failing tests first and then fix them.
8. For every Accepted finding, also write a standalone bash script at .adv-repro/<ID>.sh in this worktree (ID as in the table, e.g. V-01). It runs from the repository root, exits non-zero while the bug exists and 0 once it is fixed, and touches nothing outside a temporary directory. The author runs it in Phase 4.
You have at most ${PRINT_TIMEOUT} of wall-clock time. Deliver your verdict before it runs out.
Only if the environment kept you from running the tests or verifying the code, add a line starting with 'ENVIRONMENT PROBLEM:' that says what failed."

	AGY_JUDGE_ARGS=(--sandbox --dangerously-skip-permissions --output-format text --print-timeout "$PRINT_TIMEOUT")
	if [[ -n "$MODEL_OVERRIDE" ]]; then
		AGY_JUDGE_ARGS+=(--model "$MODEL_OVERRIDE")
	fi

	JUDGE_STATUS=0
	(
		cd "$WT_JUDGE"
		agy -p "$JUDGE_PROMPT" "${AGY_JUDGE_ARGS[@]}" > "$VERDICT_FILE" 2> "$RUN_DIR/judge.stderr.log"
	) || JUDGE_STATUS=$?
	echo "[adv-review] Judge finished (exit $JUDGE_STATUS) -> $VERDICT_FILE"
	# Only plain scripts leave the worktree: a symlink or a directory made there could point anywhere
	if [[ -d "$WT_JUDGE/.adv-repro" ]]; then
		mkdir -p "$RUN_DIR/repro"
		find "$WT_JUDGE/.adv-repro" -maxdepth 1 -type f -name '[A-Za-z0-9._-]*.sh' -exec cp {} "$RUN_DIR/repro/" \;
	fi
fi

echo ""
echo "=== Adversarial Review Complete ==="
echo "Reviewer 1 : $REVIEW_1_FILE"
echo "Reviewer 2 : $REVIEW_2_FILE"
if [[ "$RUN_JUDGE" == true ]]; then
	echo "Verdict    : $VERDICT_FILE"
else
	echo ""
	echo "Next step (Phase 3 - Judge):"
	echo "  Open Antigravity and ask:"
	echo "  \"Actúa como Juez (Fase 3 de adversarial-review) usando $REVIEW_1_FILE y $REVIEW_2_FILE contra $TARGET_REF.\""
fi

if [[ "$RUN_JUDGE" == true ]] && [[ "$JUDGE_STATUS" -ne 0 || ! -s "$VERDICT_FILE" ]]; then
	echo "Error: Judge failed (exit $JUDGE_STATUS) or produced an empty verdict. Check $RUN_DIR/judge.stderr.log." >&2
	exit 1
fi

# A review that could not run the code is not a clean pass; the watcher reports this exit as a failure
# shortcut: matches markdown reports only, parse the envelope if --format json gets real use
REPORTS=("$REVIEW_1_FILE" "$REVIEW_2_FILE")
[[ "$RUN_JUDGE" == true ]] && REPORTS+=("$VERDICT_FILE")
if grep -hE '^[[:space:]#*>-]*ENVIRONMENT PROBLEM:' "${REPORTS[@]}" >&2; then
	echo "Error: A review hit an environment problem, so it is not a clean pass. Reports in $RUN_DIR." >&2
	exit 1
fi
