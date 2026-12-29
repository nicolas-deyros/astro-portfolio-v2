#!/usr/bin/env bash
set -euo pipefail

# Phase 4 step 5 as a script: a new test must fail without the fix and pass with it.
# Run it from the repository, with the fix and its tests committed on HEAD.
#
# Usage: ./tools/prove-fix.sh <base-ref> -- <test command...>
#   <base-ref>  where the work branched off (for example main, or HEAD~1); the merge-base with HEAD is used
#   A scratch worktree gets the merge-base tree plus the test files the branch changed; the command must
#   fail there, and pass on HEAD.
#   HARNESS_TEST_PATHS is an extended regex for the paths that count as tests
#   (default: a test, tests, __tests__ or spec folder, or a .test. or .spec. file name).
# Exit: 0 red then green; 1 the command passes without the fix (proves nothing); 2 it fails with the fix; 3 bad usage.

BASE="${1:-}"
[[ -n "$BASE" && "${2:-}" == "--" && $# -ge 3 ]] || { sed -n '6,7p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 3; }
shift 2
TEST_RE="${HARNESS_TEST_PATHS:-(^|/)(tests?|__tests__|spec)/|\.(test|spec)\.[^/]*$}"

# bash reports a bad regex as status 2; without this check every file would count as source
{ [[ "" =~ $TEST_RE ]]; RE_RC=$?; } || true
[[ $RE_RC -ne 2 ]] || { echo "Error: HARNESS_TEST_PATHS is not a valid regex" >&2; exit 3; }

ROOT="$(git rev-parse --show-toplevel)"
git -C "$ROOT" rev-parse --verify -q "$BASE^{commit}" >/dev/null || { echo "Error: unknown ref $BASE" >&2; exit 3; }
FORK="$(git -C "$ROOT" merge-base "$BASE" HEAD)" || { echo "Error: $BASE and HEAD share no history" >&2; exit 3; }
SCRATCH="$(mktemp -d)"
cleanup() {
	local w
	for w in fix nofix; do git -C "$ROOT" worktree remove --force "$SCRATCH/$w" 2>/dev/null || true; done
	rm -rf "$SCRATCH"
}
trap cleanup EXIT

# -z keeps names with non-ASCII or odd characters intact
mapfile -d '' -t CHANGED < <(git -C "$ROOT" diff -z --name-only --no-renames "$FORK" HEAD)
TESTS=() SRC_COUNT=0
for f in "${CHANGED[@]}"; do
	if [[ "$f" =~ $TEST_RE ]]; then TESTS+=("$f"); else SRC_COUNT=$((SRC_COUNT + 1)); fi
done
[[ $SRC_COUNT -gt 0 ]] || { echo "Error: nothing but tests changed since $BASE, so there is no fix to undo" >&2; exit 3; }

git -C "$ROOT" worktree add -q --detach "$SCRATCH/fix" HEAD
git -C "$ROOT" worktree add -q --detach "$SCRATCH/nofix" "$FORK"
# The branch's tests run against the code from before the branch. git checkout writes them as committed on
# HEAD (symlinks, modes, a file turned into a folder); a deleted test stays as it was.
KEEP=()
for f in "${TESTS[@]}"; do
	[[ "$(git -C "$ROOT" cat-file -t "HEAD:$f" 2>/dev/null)" == blob ]] && KEEP+=("$f")
done
if [[ ${#KEEP[@]} -gt 0 ]]; then
	printf '%s\0' "${KEEP[@]}" | git -C "$SCRATCH/nofix" checkout -q "$(git -C "$ROOT" rev-parse HEAD)" --pathspec-from-file=- --pathspec-file-nul
fi
# Same dependencies in both. A symlink inside node_modules (a workspace package) is copied as it is, so
# its relative target lands in the scratch worktree and not in the main checkout.
# shortcut: scoped workspace packages (node_modules/@scope/x) still point to the main checkout, link them one by one if one breaks a result
if [[ -d "$ROOT/node_modules" ]]; then
	for w in fix nofix; do
		mkdir -p "$SCRATCH/$w/node_modules"
		for e in "$ROOT"/node_modules/* "$ROOT"/node_modules/.[!.]*; do
			[[ -e "$e" || -L "$e" ]] || continue
			dest="$SCRATCH/$w/node_modules/$(basename -- "$e")"
			[[ ! -e "$dest" && ! -L "$dest" ]] || continue # a file the repo tracks
			# .bin holds relative links to workspace packages, so it is copied, not linked
			if [[ -L "$e" || "$e" == */.bin ]]; then cp -a "$e" "$dest"; else ln -s "$e" "$dest"; fi
		done
	done
fi

echo "[prove-fix] without the fix (tree of ${FORK:0:8}, $SRC_COUNT non-test file(s) changed since): $*"
if (cd "$SCRATCH/nofix" && "$@") >"$SCRATCH/nofix.log" 2>&1; then
	echo "[prove-fix] FAIL: the command passes without the fix, so the test proves nothing" >&2
	exit 1
fi
echo "[prove-fix] with the fix: $*"
if ! (cd "$SCRATCH/fix" && "$@") >"$SCRATCH/fix.log" 2>&1; then
	tail -n 20 "$SCRATCH/fix.log" >&2
	echo "[prove-fix] FAIL: the command fails with the fix" >&2
	exit 2
fi
echo "[prove-fix] ok: fails without the fix, passes with it"
