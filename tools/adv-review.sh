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
#   --model <model>           Optional model override passed to the engine
#   --engine <e>              agy (default, or $ADV_REVIEW_ENGINE), codex, auto (first installed of $HARNESS_ENGINE_ORDER)
#                             or mixed (reviewer 2 starts on the second engine). A usage limit moves a run to the next engine.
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
  --model <model>           Optional model override for the engine
  --engine <e>              agy (default, or $ADV_REVIEW_ENGINE), codex, auto or mixed; a usage limit moves a run to the next engine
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
ENGINE="${ADV_REVIEW_ENGINE:-agy}"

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
		--engine)
			[[ $# -ge 2 ]] || { echo "Error: --engine requires agy, codex, auto or mixed" >&2; exit 1; }
			ENGINE="$2"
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

case "$ENGINE" in
	agy|codex|auto|mixed) ;;
	*) echo "Error: --engine must be agy, codex, auto or mixed" >&2; exit 1 ;;
esac

REPO_ROOT="$(git rev-parse --show-toplevel)"
REPO_NAME="$(basename "$REPO_ROOT")"
PARENT_DIR="$(dirname "$REPO_ROOT")"

# A review killed without a chance to clean up leaves its worktrees next to the repo: remove the ones older than 2 hours
# Only registered worktrees with the name this script gives them: any other folder is not ours to delete.
while IFS= read -r old; do
	[[ "$old" =~ ^$PARENT_DIR/$REPO_NAME-review-(1|2|judge)-[0-9]{8}-[0-9]{6}-[0-9]+$ ]] || continue
	[[ -d "$old" && -n "$(find "$old" -maxdepth 0 -mmin +120)" ]] || continue
	git -C "$REPO_ROOT" worktree remove --force "$old" >/dev/null 2>&1 || true
done < <(git -C "$REPO_ROOT" worktree list --porcelain | sed -n 's/^worktree //p')
git -C "$REPO_ROOT" worktree prune >/dev/null 2>&1 || true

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
# Engines this run may use, in order. A named engine must be installed; auto and mixed take the installed ones.
ENGINES=()
for e in $([[ "$ENGINE" == auto || "$ENGINE" == mixed ]] && echo "${HARNESS_ENGINE_ORDER:-agy codex}" || echo "$ENGINE"); do
	command -v "$e" >/dev/null 2>&1 && ENGINES+=("$e")
done
if (( ${#ENGINES[@]} == 0 )); then
	echo "Error: no engine CLI found in PATH for --engine $ENGINE (agy or codex)." >&2
	exit 1
elif [[ "$ENGINE" != auto && "$ENGINE" != mixed && "${ENGINES[0]}" != "$ENGINE" ]]; then
	echo "Error: '$ENGINE' CLI not found in PATH." >&2
	exit 1
fi
: "${HARNESS_REVIEWER_2_FOCUS:=Focus aggressively on hollow or brittle tests, missing negative/error-path coverage, resource leaks, error-handling gaps, and UX/CLI/state synchronization bugs in the changed code and tests.}"

# The harness's own files come from upstream and have their own self-check: reviewing them in every project
# only breeds findings about the harness. Set HARNESS_REVIEW_EXCLUDE="" in review-config.sh to review them.
: "${HARNESS_REVIEW_EXCLUDE=tools/adv-review.sh tools/adv-review-pending.sh tools/adv-review-watch.sh tools/verify-repo.sh tools/judge-calibration.sh tools/prove-fix.sh scripts/setup-worktree.sh .agents/hooks.json .agents/review-config.example.sh .agents/skills/adversarial-review .agents/skills/harness-improve .githooks tools/lib test/agy-sandbox.sh}"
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

# The engines run inside bwrap (no $HOME, no .env of the main repo); the wrapper comes from the base commit, like the rest of the host code.
SANDBOX=off
if [[ "${HARNESS_UNSANDBOXED:-}" == 1 ]]; then
	echo "Warning: HARNESS_UNSANDBOXED=1, so the engines run without a sandbox." >&2
elif trusted_source tools/lib/agy-sandbox.sh && command -v bwrap >/dev/null 2>&1; then
	SANDBOX=on
else
	echo "Error: the review will not run without a sandbox: it needs tools/lib/agy-sandbox.sh in $BASE_REF and the bwrap command. Set HARNESS_UNSANDBOXED=1 to run without one." >&2
	exit 1
fi
CODEX_JS="" CODEX_NODE=""
if [[ "$SANDBOX" == on && " ${ENGINES[*]} " == *" codex "* ]]; then
	# Codex is a Node script: it runs as <node> <codex.js>, both mounted read-only in the sandbox
	CODEX_JS="$(readlink -f -- "$(type -P codex 2>/dev/null || true)" 2>/dev/null || true)"
	CODEX_NODE="$(readlink -f -- "$(type -P node 2>/dev/null || true)" 2>/dev/null || true)"
	[[ -f "$CODEX_JS" && -x "$CODEX_NODE" ]] || { echo "Error: 'codex' (a Node script) or 'node' not found in PATH." >&2; exit 1; }
	[[ -s "$HOME/.codex/auth.json" ]] || { echo "Error: Codex is not logged in (run: codex login --device-auth)." >&2; exit 1; }
fi

# Prepare report directory (gitignored under .claude/adversarial-review/)
TIMESTAMP="$(date +%Y%m%d-%H%M%S)-$$"
BRANCH_SLUG="$(printf '%s' "$TARGET_REF" | tr '/: ' '---' | tr -cd 'a-zA-Z0-9._-')"
RUN_DIR="$MAIN_ROOT/.claude/adversarial-review/${BRANCH_SLUG}-${TIMESTAMP}"
mkdir -p "$RUN_DIR"
# Reviewed commit and branch, so adv-review-pending.sh can tell when a verdict is out of date
TARGET_BRANCH="$(git -C "${WIP_DIR:-$REPO_ROOT}" rev-parse --symbolic-full-name "$([[ -n "$WIP_DIR" ]] && echo HEAD || echo "$TARGET_REF")" 2>/dev/null || true)"
[[ "$TARGET_BRANCH" == refs/heads/* ]] || TARGET_BRANCH=""
printf '%s %s\n' "$TARGET_COMMIT" "$TARGET_BRANCH" >"$RUN_DIR/target.txt"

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
	local pattern='(^|/)(\.agents|\.claude|\.codex|\.gemini)(/|$)|(^|/)(AGENTS|CLAUDE|GEMINI)\.md$'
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
	clear_path "$wt_path" .codex/hooks.json
}

# A monorepo's node_modules links each workspace package to the main repo, which the sandbox hides (and which is not the
# code under review). A closer apps/node_modules takes precedence, so link those packages to the worktree's own copy.
link_workspaces() {
	local wt_path="$1" entry target
	for entry in "$REPO_ROOT"/node_modules/* "$REPO_ROOT"/node_modules/@*/*; do
		[[ -L "$entry" ]] || continue
		target="$(readlink -f -- "$entry")"
		[[ "$target" == "$REPO_ROOT/"* && "$target" != "$REPO_ROOT/node_modules/"* ]] || continue
		entry="${entry#"$REPO_ROOT/node_modules/"}"
		clear_path "$wt_path" "apps/node_modules/$entry"
		mkdir -p "$(dirname "$wt_path/apps/node_modules/$entry")"
		ln -s "$wt_path/${target#"$REPO_ROOT/"}" "$wt_path/apps/node_modules/$entry"
	done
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
		link_workspaces "$wt_path"
	fi
}

# Runs a command in a worktree, inside the sandbox unless this run is unsandboxed
in_sandbox() {
	local wt="$1"
	shift
	if [[ "$SANDBOX" == on ]]; then agy_sandboxed "$wt" "$@"; else (cd "$wt" && "$@"); fi
}

# Prints "in=N out=M" for one engine run. agy answers with a JSON envelope: the report file is replaced by its response.
read_usage() {
	python3 -I - "$1" "$2" 2>/dev/null <<'PY' || true
import json, sys
eng, path = sys.argv[1:]
text = open(path, errors="replace").read()
if eng == "agy":
    data = json.loads(text)
    usages = [data["usage"]]
    with open(path, "w") as f:
        f.write(data.get("response") or "")
else:
    usages = []
    for line in text.splitlines():
        if line.startswith('{"type":"turn.completed"'):
            usages.append(json.loads(line)["usage"])
if usages:
    print("in=%d out=%d" % tuple(sum(u[k] for u in usages) for k in ("input_tokens", "output_tokens")))
PY
}

# One headless session of one engine: run_engine <engine> <worktree> <prompt> <report> <log>
run_engine() {
	local eng="$1" wt="$2" prompt="$3" report="$4" log="$5" last home status=0
	USAGE=""
	if [[ "$eng" == agy ]]; then
		# the envelope is JSON whatever the report format is: it carries the token counts
		local -a args=(--sandbox --dangerously-skip-permissions --output-format json --print-timeout "$PRINT_TIMEOUT")
		[[ "$SANDBOX" != on ]] || args+=(--settings "$AGY_SANDBOX_SETTINGS")
		[[ -z "$MODEL_OVERRIDE" ]] || args+=(--model "$MODEL_OVERRIDE")
		in_sandbox "$wt" agy -p "$prompt" "${args[@]}" >"$report" 2>"$log" || status=$?
		# a failed run may explain itself only on stdout, and the usage-limit check reads the log
		[[ "$status" -eq 0 ]] || cat -- "$report" >>"$log"
		USAGE="$(read_usage agy "$report")"
		return "$status"
	fi
	# Only the last message of Codex is the report
	last="$wt/.codex-last-message"
	local -a args=(exec --json --ephemeral --ignore-user-config --skip-git-repo-check --color never -C "$wt" -o "$last")
	[[ -z "$MODEL_OVERRIDE" ]] || args+=(-m "$MODEL_OVERRIDE")
	if [[ "$SANDBOX" == on ]]; then
		# Codex sees an empty home inside bwrap: its login is copied into the worktree (the only writable place) and
		# handed over with CODEX_HOME. A refreshed login is copied back. bwrap is the sandbox, as for agy: Codex's own cannot nest in it.
		home="$wt/.codex-home"
		mkdir -m 700 "$home"
		cp -p "$HOME/.codex/auth.json" "$home/auth.json"
		CODEX_HOME="$home" agy_sandboxed "$wt" timeout "$PRINT_TIMEOUT" "$CODEX_NODE" "$CODEX_JS" "${args[@]}" --dangerously-bypass-approvals-and-sandbox "$prompt" </dev/null >"$log" 2>&1 || status=$?
		# a refreshed login comes back only if it is a plain, newer JSON object: the sandbox could have written anything there
		if [[ "$home/auth.json" -nt "$HOME/.codex/auth.json" && -f "$home/auth.json" && ! -L "$home/auth.json" ]] &&
			python3 -c 'import json,sys; sys.exit(not isinstance(json.load(open(sys.argv[1])), dict))' "$home/auth.json" 2>/dev/null; then
			cp -p "$home/auth.json" "$HOME/.codex/auth.json"
		fi
		rm -rf -- "$home"
	else
		(cd "$wt" && timeout "$PRINT_TIMEOUT" codex "${args[@]}" --sandbox workspace-write "$prompt" </dev/null) >"$log" 2>&1 || status=$?
	fi
	USAGE="$(read_usage codex "$log")"
	: >"$report"
	# a symlink here would make cp read a host file into the report
	[[ ! -f "$last" || -L "$last" || ! -s "$last" ]] || cp -- "$last" "$report"
	rm -f -- "$last"
	return "$status"
}

# The engines a role tries, in order; mixed starts reviewer 2 on the second engine
role_engines() {
	local -a o=("${ENGINES[@]}")
	if [[ "$ENGINE" == mixed && "$1" == 2 && ${#o[@]} -gt 1 ]]; then o=("${o[@]:1}" "${o[0]}"); fi
	printf '%s\n' "${o[@]}"
}

# Runs a role on its first engine, and on the next one when the first ends on a usage limit
run_role() {
	local role="$1" wt="$2" prompt="$3" report="$4" log="$5" eng status=0 n=0
	local -a order
	local t0
	mapfile -t order < <(role_engines "$role")
	for eng in "${order[@]}"; do
		n=$((n + 1))
		status=0
		t0=$SECONDS
		run_engine "$eng" "$wt" "$prompt" "$report" "$log" || status=$?
		if [[ "$status" -eq 0 && -s "$report" ]]; then
			echo "[adv-review] $role ran on $eng in $((SECONDS - t0))s"
			echo "$role $eng $((SECONDS - t0))s${USAGE:+ $USAGE}" >>"$RUN_DIR/timing.txt"
			return 0
		fi
		# only the end of the log: the model's own text (a review of rate-limit code) must not look like a usage limit
		(( n < ${#order[@]} )) && grep -qiE "${HARNESS_QUOTA_PATTERN:-quota|rate.?limit|usage limit|resource.?exhausted|too many requests|credits|\b429\b}" < <(tail -n 20 -- "$log" 2>/dev/null | grep -v '^{"type":"item\.') || return "$status"
		echo "[adv-review] $eng hit a usage limit on $role; trying ${order[n]}" >&2
	done
	return "$status"
}

# What the sandbox may read besides the worktree: the run folder (the judge reads the reports) and the Codex package and node
AGY_SANDBOX_RO=("$RUN_DIR")
[[ -z "$CODEX_JS" ]] || AGY_SANDBOX_RO+=("$(dirname -- "$(dirname -- "$CODEX_JS")")" "$CODEX_NODE")
# HARNESS_SANDBOX_RO: folders under $HOME the project's tests need (a browser cache), read-only, space separated
for _ro in ${HARNESS_SANDBOX_RO:-}; do [[ "$_ro" == *..* ]] || AGY_SANDBOX_RO+=("$HOME/$_ro"); done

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
if [[ "$OUTPUT_FORMAT" == "json" ]]; then
	FORMAT_INSTRUCTION="Return a valid JSON object with a 'findings' array (each item having file, line, reproduction, expected, actual, severity, confidence)."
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
- Every finding MUST include: (1) Exact file path and line number, (2) Concrete reproduction input or scenario, (3) Expected behavior vs. actual broken behavior, (4) Severity (Critical, High, Medium, Low) and confidence (reproduced, traced in code, or suspected).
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

echo "[adv-review] Launching Reviewer 1 and Reviewer 2 in parallel..."

run_role 1 "$WT_1" "$PROMPT_1" "$REVIEW_1_FILE" "$LOG_1_FILE" &
PID_1=$!

run_role 2 "$WT_2" "$PROMPT_2" "$REVIEW_2_FILE" "$LOG_2_FILE" &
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
8. For every Accepted finding, also write a standalone bash script at .adv-repro/<ID>.sh in this worktree (ID as in the table, e.g. V-01). It runs from the repository root, exits non-zero while the bug exists and 0 once it is fixed, and touches nothing outside a temporary directory. The author runs it in Phase 4. In the Handoff, name each script as repro/<ID>.sh: the run folder holds the copies, and the author never sees your worktree.
You have at most ${PRINT_TIMEOUT} of wall-clock time. Deliver your verdict before it runs out.
Only if the environment kept you from running the tests or verifying the code, add a line starting with 'ENVIRONMENT PROBLEM:' that says what failed."

	JUDGE_STATUS=0
	run_role judge "$WT_JUDGE" "$JUDGE_PROMPT" "$VERDICT_FILE" "$RUN_DIR/judge.stderr.log" || JUDGE_STATUS=$?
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
	echo "  \"Act as the Judge (Phase 3 of adversarial-review) using $REVIEW_1_FILE and $REVIEW_2_FILE against $TARGET_REF.\""
fi

if [[ "$RUN_JUDGE" == true ]] && [[ "$JUDGE_STATUS" -ne 0 || ! -s "$VERDICT_FILE" ]]; then
	echo "Error: Judge failed (exit $JUDGE_STATUS) or produced an empty verdict. Check $RUN_DIR/judge.stderr.log." >&2
	exit 1
fi

# A review that could not run the code is not a clean pass; the watcher reports this exit as a failure
# shortcut: matches markdown reports only, parse the findings if --format json gets real use
REPORTS=("$REVIEW_1_FILE" "$REVIEW_2_FILE")
[[ "$RUN_JUDGE" == true ]] && REPORTS+=("$VERDICT_FILE")
if grep -hE '^[[:space:]#*>-]*ENVIRONMENT PROBLEM:' "${REPORTS[@]}" >&2; then
	echo "Error: A review hit an environment problem, so it is not a clean pass. Reports in $RUN_DIR." >&2
	exit 1
fi
