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
		-h|--help)
			sed -n '4,14p' "$0" | sed 's/^# \{0,1\}//'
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

# The SessionStart message mentions verify-repo.sh; the Stop hook must not count it as proof of a run
SESSION_MSG_PREFIX="Repository verification active"

# Injected session messages (verification, worktree setup, pending verdicts) mention verify-repo.sh
# and npm test: they are not proof of a run.
# One awk pass: a grep pipeline would die of SIGPIPE under pipefail on big transcripts.
transcript_shows_verification() {
	TEST_CMD_PATTERN="$TEST_CMD" SESSION_PREFIX="$SESSION_MSG_PREFIX" awk '
		index($0, ENVIRON["SESSION_PREFIX"]) || index(tolower($0), "worktree dev environment") || index($0, "[Adversarial Review]") { next }
		/verify-repo\.sh|npm test|pytest|cargo test/ { found = 1 }
		ENVIRON["TEST_CMD_PATTERN"] != "" && index($0, ENVIRON["TEST_CMD_PATTERN"]) { found = 1 }
		END { exit !found }' <"$1" 2>/dev/null
}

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
transcript = str(data.get("transcriptPath") or "")
print(f"{reason}\t{cont}\t{transcript}")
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
			const transcript = String(data.transcriptPath || "");
			console.log(`${reason}\t${cont}\t${transcript}`);
		'
		return 0
	elif command -v jq >/dev/null 2>&1; then
		printf '%s' "$payload" | jq -r '[(.terminationReason // ""), (if (.continuationActive or .continuation_active or .stop_hook_active or ((.executionNum // 0) | (type == "number" and . > 0))) then "true" else "false" end), (.transcriptPath // "")] | @tsv' 2>/dev/null || printf '\tfalse\t\n'
		return 0
	fi
	return 1
}

# --- Antigravity SessionStart hook ---
if [[ "$MODE" == "hook-session-start" ]]; then
	# Consume stdin (common hook metadata) without failing if empty
	cat >/dev/null || true
	if [[ -n "${ADV_REVIEW_HEADLESS:-}" ]]; then
		echo '{}'
		exit 0
	fi
	MSG="${SESSION_MSG_PREFIX} (${REPO_NAME}): Before finishing any code change, verify git state directly and run ./tools/verify-repo.sh to confirm tests pass."
	if [[ -f "$REPO_ROOT/.agents/review-config.sh" ]]; then
		# shellcheck disable=SC1091
		source "$REPO_ROOT/.agents/review-config.sh"
		if [[ -n "${HARNESS_ISOLATION_RULES:-}" ]]; then
			MSG="${MSG} Isolation rules: ${HARNESS_ISOLATION_RULES}"
		fi
	fi
	printf '{"injectSteps":[{"systemMessage":{"systemMessage":"%s"}}]}\n' "$(json_escape "$MSG")"
	exit 0
fi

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
		if ! {
			echo "Repo: $REPO_ROOT (branch=$branch head=$head_sha)"
			echo "Command: $test_cmd"
			bash -c "$test_cmd"
		} >"$log_file" 2>&1; then
			cat "$log_file" >&2
			rm -f "$log_file"
			return 1
		fi
		rm -f "$log_file"
	fi
}

# --- Antigravity Stop hook ---
if [[ "$MODE" == "hook-stop" ]]; then
	STDIN_PAYLOAD="$(cat || true)"

	# Headless adversarial reviewers report findings; they must not be pushed into fixing them
	if [[ -n "${ADV_REVIEW_HEADLESS:-}" ]] || ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
		echo '{"decision":"allow"}'
		exit 0
	fi

	# Allow if no test command is configured or auto-detected for this repository
	if ! TEST_CMD="$(resolve_test_cmd)"; then
		echo '{"decision":"allow"}'
		exit 0
	fi

	# Parse Stop hook fields safely (allow if no JSON parser is available)
	if ! PARSED_LINE="$(parse_stop_hook_payload "$STDIN_PAYLOAD")"; then
		echo '{"decision":"allow"}'
		exit 0
	fi

	IFS=$'\t' read -r TERM_REASON CONT_ACTIVE TRANSCRIPT_PATH <<<"$PARSED_LINE"

	# Never block cancellation, errors, max-invocations, or a second stop pass (prevents loops)
	if [[ "$TERM_REASON" != "NO_TOOL_CALL" || "$CONT_ACTIVE" == "true" ]]; then
		echo '{"decision":"allow"}'
		exit 0
	fi

	# Run quiet verification to check actual test status
	QUIET=true
	VERIFY_ERR=""
	if ! VERIFY_ERR="$(run_verification 2>&1)"; then
		TRUNCATED_ERR="${VERIFY_ERR:0:2000}"
		MSG="Repository verification failed (./tools/verify-repo.sh). Fix or accurately report these test failures before finishing:

${TRUNCATED_ERR}"
		printf '{"decision":"continue","reason":"%s"}\n' "$(json_escape "$MSG")"
		exit 0
	fi

	# If the tree has changes and a transcript exists, check the agent actually ran verification/tests.
	# A clean tree was still verified above, since the session may have committed its changes.
	if [[ -n "$(git status --porcelain)" && -n "$TRANSCRIPT_PATH" && -f "$TRANSCRIPT_PATH" ]]; then
		if ! transcript_shows_verification "$TRANSCRIPT_PATH"; then
			echo '{"decision":"continue","reason":"Before finishing, run ./tools/verify-repo.sh so your answer is grounded in verified git state and test results."}'
			exit 0
		fi
	fi

	echo '{"decision":"allow"}'
	exit 0
fi

# --- Standard CLI verification mode ---
run_verification
