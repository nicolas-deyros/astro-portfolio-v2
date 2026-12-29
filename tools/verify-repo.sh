#!/usr/bin/env bash
set -euo pipefail

# Generalized repository verification script for AI agent harnesses.
# Loads .agents/review-config.sh if present and runs HARNESS_TEST_CMD
# (with automatic fallback to npm test, pytest, or cargo test based on repo files).
# Isolates XDG directories so tests never touch live user config/data.
#
# Usage:
#   ./tools/verify-repo.sh                      # Run full verification
#   ./tools/verify-repo.sh --quiet              # Minimal output unless failing
#   ./tools/verify-repo.sh --hook-session-start # Antigravity SessionStart hook
#   ./tools/verify-repo.sh --hook-stop          # Antigravity Stop hook
#   ./tools/verify-repo.sh --agent-stop         # Claude Code and Codex Stop hook

MODE="verify"
QUIET=false

while [[ $# -gt 0 ]]; do
	case "$1" in
		-q|--quiet)
			QUIET=true
			shift
			;;
		--hook-session-start)
			MODE="hook-session-start"
			shift
			;;
		--hook-stop)
			MODE="hook-stop"
			shift
			;;
		--agent-stop)
			MODE="agent-stop"
			shift
			;;
		-h|--help)
			sed -n '4,15p' "$0" | sed 's/^# \{0,1\}//'
			exit 0
			;;
		*)
			echo "Error: Unknown option '$1'" >&2
			exit 2
			;;
	esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(git -C "$SCRIPT_DIR/.." rev-parse --show-toplevel 2>/dev/null || (cd "$SCRIPT_DIR/.." && pwd))"
REPO_NAME="$(basename "$REPO_ROOT")"
cd "$REPO_ROOT"

# --- JSON helpers (portable across python3, node, jq, or pure bash) ---
json_escape() {
	local s="$1"
	s="${s//\\/\\\\}"
	s="${s//\"/\\\"}"
	s="${s//$'\n'/\\n}"
	s="${s//$'\r'/\\r}"
	s="${s//$'\t'/\\t}"
	local i ch
	for i in {1..31}; do
		printf -v ch "\\x$(printf '%02x' "$i")"
		s="${s//$ch/$(printf '\\u%04x' "$i")}"
	done
	printf '%s' "$s"
}

parse_stop_hook_payload() {
	local payload="$1"
	if command -v python3 >/dev/null 2>&1; then
		HOOK_PAYLOAD="$payload" python3 - <<'PY'
import json, os
try:
    data = json.loads(os.environ.get("HOOK_PAYLOAD") or "{}")
except Exception:
    data = {}
if not isinstance(data, dict):
    data = {}
reason = str(data.get("terminationReason") or "")
def flag(k):
    v = data.get(k)
    return bool(v) and v != "false"
cont = "true" if (flag("continuationActive") or flag("continuation_active") or flag("stop_hook_active") or (isinstance(data.get("executionNum"), int) and data["executionNum"] > 0)) else "false"
print(f"{reason}\t{cont}")
PY
		return 0
	elif command -v node >/dev/null 2>&1; then
		HOOK_PAYLOAD="$payload" node -e '
			let data = {};
			try { data = JSON.parse(process.env.HOOK_PAYLOAD || "{}"); } catch {}
			if (typeof data !== "object" || data === null || Array.isArray(data)) data = {}
			const reason = String(data.terminationReason || "");
			const on = (k) => data[k] && data[k] !== "false";
			const cont = on("continuationActive") || on("continuation_active") || on("stop_hook_active") || Number(data.executionNum) > 0 ? "true" : "false";
			console.log(`${reason}\t${cont}`);
		'
		return 0
	elif command -v jq >/dev/null 2>&1; then
		printf '%s' "$payload" | jq -r '[(.terminationReason // ""), (if (.continuationActive or .continuation_active or .stop_hook_active or ((.executionNum // 0) | (type == "number" and . > 0))) then "true" else "false" end)] | @tsv' 2>/dev/null || printf '\tfalse\n'
		return 0
	fi
	return 1
}

# --- Load project configuration ---
if [[ -f "$REPO_ROOT/.agents/review-config.sh" ]]; then
	# shellcheck disable=SC1091
	source "$REPO_ROOT/.agents/review-config.sh"
fi

# --- Resolve test command ---
resolve_test_cmd() {
	if [[ -n "${HARNESS_TEST_CMD:-}" ]]; then
		# Guard against accidental self-recursion if HARNESS_TEST_CMD points to verify-repo.sh
		if [[ "$HARNESS_TEST_CMD" != *"verify-repo.sh"* ]]; then
			printf '%s' "$HARNESS_TEST_CMD"
			return 0
		fi
	fi

	if [[ -f "$REPO_ROOT/package.json" ]]; then
		if [[ -x "$REPO_ROOT/scripts/setup-worktree.sh" ]]; then
			printf '%s' "./scripts/setup-worktree.sh -- npm test"
		else
			printf '%s' "npm test"
		fi
		return 0
	fi

	if [[ -f "$REPO_ROOT/pyproject.toml" || -f "$REPO_ROOT/pytest.ini" || -f "$REPO_ROOT/setup.cfg" || -f "$REPO_ROOT/setup.py" || -f "$REPO_ROOT/requirements.txt" ]]; then
		printf '%s' "pytest"
		return 0
	fi

	if [[ -f "$REPO_ROOT/Cargo.toml" ]]; then
		printf '%s' "cargo test"
		return 0
	fi

	return 1
}

# --- Core verification runner ---
TMP_XDG=""

cleanup() {
	if [[ -n "$TMP_XDG" && -d "$TMP_XDG" ]]; then
		rm -rf "$TMP_XDG"
	fi
}
trap cleanup EXIT

run_verification() {
	trap cleanup EXIT

	local test_cmd
	if ! test_cmd="$(resolve_test_cmd)"; then
		echo "ERROR: Could not determine test command. Set HARNESS_TEST_CMD in .agents/review-config.sh or add a supported project manifest (package.json, pyproject.toml/pytest.ini, Cargo.toml)." >&2
		return 1
	fi

	local branch="unknown" head_sha="unknown" status_short=""
	if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
		branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo 'unknown')"
		head_sha="$(git rev-parse --short HEAD 2>/dev/null || echo 'unborn')"
		status_short="$(git status --short 2>/dev/null || true)"
	fi

	# Isolate XDG directories so tests never touch live user config/data
	TMP_XDG="$(mktemp -d)"
	export XDG_CONFIG_HOME="$TMP_XDG/config"
	export XDG_DATA_HOME="$TMP_XDG/data"
	mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"

	if [[ "$QUIET" == false ]]; then
		echo "==> Repo: $REPO_ROOT"
		echo "==> Git:  branch=$branch head=$head_sha"
		if [[ -n "$status_short" ]]; then
			echo "==> Working tree changes:"
			echo "$status_short"
		else
			echo "==> Working tree: clean"
		fi
		echo "==> Running: $test_cmd"
		bash -c "$test_cmd"
		echo "==> All checks passed."
	else
		local log_file
		log_file="$(mktemp)"
		# A hung test must not keep the agent from stopping: the Stop hook gives up after HARNESS_STOP_TIMEOUT seconds
		local -a wrap=()
		[[ "$MODE" != *-stop ]] || wrap=(timeout -k 10 "${HARNESS_STOP_TIMEOUT:-600}")
		if ! {
			echo "Repo: $REPO_ROOT (branch=$branch head=$head_sha)"
			echo "Command: $test_cmd"
			"${wrap[@]}" bash -c "$test_cmd" || { rc=$?; [[ "$rc" -ne 124 ]] || echo "Timed out after ${HARNESS_STOP_TIMEOUT:-600}s (HARNESS_STOP_TIMEOUT)"; false; }
		} >"$log_file" 2>&1; then
			cat "$log_file" >&2
			rm -f "$log_file"
			return 1
		fi
		rm -f "$log_file"
	fi
}

# A pass says nothing when the agent edited what does the checking; only uncommitted edits to tracked files are seen
changed_checks() {
	git diff --name-only HEAD -- .agents/review-config.sh .agents/hooks.json tools/verify-repo.sh .claude/settings.json .codex/hooks.json 2>/dev/null | tr '\n' ' '
}
checks_notice() { # $1: the changed files
	printf 'You changed the checks themselves (%s). Say what changed and why in your final report.' "${1% }"
}

# --- Antigravity SessionStart hook ---
if [[ "$MODE" == "hook-session-start" ]]; then
	# Consume stdin (common hook metadata) without failing if empty
	cat >/dev/null || true
	if [[ -n "${ADV_REVIEW_HEADLESS:-}" ]]; then
		echo '{}'
		exit 0
	fi
	MSG="Repository verification active (${REPO_NAME}): the Stop hook runs ./tools/verify-repo.sh when you finish. Fix or report any failure it returns."
	if [[ -f "$REPO_ROOT/.agents/review-config.sh" ]]; then
		# shellcheck disable=SC1091
		source "$REPO_ROOT/.agents/review-config.sh"
		if [[ -n "${HARNESS_ISOLATION_RULES:-}" ]]; then
			MSG="${MSG} Isolation rules: ${HARNESS_ISOLATION_RULES}"
		fi
	fi
	if ! resolve_test_cmd >/dev/null; then
		MSG="NOT VERIFIED (${REPO_NAME}): no test command is configured, so the Stop hook checks nothing. Say so in your final report. Set HARNESS_TEST_CMD in .agents/review-config.sh to enable verification."
	fi
	printf '{"injectSteps":[{"systemMessage":{"systemMessage":"%s"}}]}\n' "$(json_escape "$MSG")"
	exit 0
fi

# --- Antigravity Stop hook ---
if [[ "$MODE" == "hook-stop" ]]; then
	STDIN_PAYLOAD="$(cat || true)"

	# Headless adversarial reviewers report findings; they must not be pushed into fixing them
	if [[ -n "${ADV_REVIEW_HEADLESS:-}" ]] || ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
		echo '{"decision":"allow"}'
		exit 0
	fi

	# Without a test command there is nothing to run; the pass below tells the agent once that its changes are unverified
	NO_TESTS=false
	resolve_test_cmd >/dev/null || NO_TESTS=true

	# Parse Stop hook fields safely (allow if no JSON parser is available)
	if ! PARSED_LINE="$(parse_stop_hook_payload "$STDIN_PAYLOAD")"; then
		echo '{"decision":"allow"}'
		exit 0
	fi

	IFS=$'\t' read -r TERM_REASON CONT_ACTIVE <<<"$PARSED_LINE"

	# Never block cancellation, errors, max-invocations, or a second stop pass (prevents loops)
	if [[ "$TERM_REASON" != "NO_TOOL_CALL" || "$CONT_ACTIVE" == "true" ]]; then
		echo '{"decision":"allow"}'
		exit 0
	fi

	if [[ "$NO_TESTS" == true ]]; then
		# a clean tree has nothing to report
		[[ -n "$(git status --porcelain)" ]] || { echo '{"decision":"allow"}'; exit 0; }
		MSG="NOT VERIFIED (${REPO_NAME}): no test command is configured, so nothing checked these changes. Say so in your final report. Set HARNESS_TEST_CMD in .agents/review-config.sh to enable verification."
		printf '{"decision":"continue","reason":"%s"}\n' "$(json_escape "$MSG")"
		exit 0
	fi

	# Run quiet verification to check actual test status
	QUIET=true
	VERIFY_ERR=""
	if ! VERIFY_ERR="$(run_verification 2>&1)"; then
		# keep the end: test runners put the reason there
		(( ${#VERIFY_ERR} <= 2000 )) || VERIFY_ERR="${VERIFY_ERR: -2000}"
		MSG="Repository verification failed (./tools/verify-repo.sh). Fix or accurately report these test failures before finishing:

${VERIFY_ERR}"
		printf '{"decision":"continue","reason":"%s"}\n' "$(json_escape "$MSG")"
		exit 0
	fi

	if CHANGED="$(changed_checks)" && [[ -n "$CHANGED" ]]; then
		printf '{"decision":"continue","reason":"%s"}\n' "$(json_escape "$(checks_notice "$CHANGED")")"
		exit 0
	fi

	echo '{"decision":"allow"}'
	exit 0
fi

# --- Claude Code and Codex Stop hook: exit 2 blocks the stop and hands stderr to the agent ---
if [[ "$MODE" == "agent-stop" ]]; then
	STDIN_PAYLOAD="$(cat || true)"
	if [[ -n "${ADV_REVIEW_HEADLESS:-}" ]] || ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
		exit 0
	fi
	# Without a JSON parser a second pass cannot be told apart, so never block (prevents loops)
	PARSED_LINE="$(parse_stop_hook_payload "$STDIN_PAYLOAD")" || exit 0
	# the last field; `read` would drop the empty terminationReason before it
	[[ "${PARSED_LINE##*$'\t'}" != "true" ]] || exit 0

	if ! resolve_test_cmd >/dev/null; then
		[[ -n "$(git status --porcelain)" ]] || exit 0
		echo "NOT VERIFIED (${REPO_NAME}): no test command is configured, so nothing checked these changes. Say so in your final report. Set HARNESS_TEST_CMD in .agents/review-config.sh to enable verification." >&2
		exit 2
	fi

	QUIET=true
	if ! VERIFY_ERR="$(run_verification 2>&1)"; then
		(( ${#VERIFY_ERR} <= 2000 )) || VERIFY_ERR="${VERIFY_ERR: -2000}"
		printf 'Repository verification failed (./tools/verify-repo.sh). Fix or accurately report these test failures before finishing:\n\n%s\n' "$VERIFY_ERR" >&2
		exit 2
	fi
	if CHANGED="$(changed_checks)" && [[ -n "$CHANGED" ]]; then
		checks_notice "$CHANGED" >&2
		exit 2
	fi
	exit 0
fi

# --- Standard CLI verification mode ---
run_verification
