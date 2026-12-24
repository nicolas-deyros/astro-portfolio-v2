#!/usr/bin/env bash
# Runs a command (agy or codex) inside bubblewrap so it cannot see $HOME or the main repo.
# Kept in step with health-agents/tools/lib/agy-sandbox.sh.
# The agy --sandbox flag only restricts the terminal, and the user config may set allowNonWorkspaceAccess=true:
# this is the real barrier; the permissions.deny rules in AGY_SANDBOX_SETTINGS are only an extra layer.
#
# Usage (source this file): agy_sandboxed <worktree> <command...>
#   AGY_SANDBOX_RO: optional array of extra read-only paths (e.g. the judge's reports folder).

# agy rules for its own read_file tool; they do not cover `cat` in the shell (bwrap covers that).
# Escapes \, " and control characters 0x01-0x1F so the JSON is valid for any $HOME.
_agy_json_escape() {
	local s="$1" i ch
	s="${s//\\/\\\\}"; s="${s//\"/\\\"}"
	for i in {1..31}; do
		printf -v ch "\\x$(printf '%02x' "$i")"
		s="${s//$ch/$(printf '\\u%04x' "$i")}"
	done
	printf '%s' "$s"
}
# pwd -P may return "//path" (POSIX leaves a leading double slash implementation-defined): collapse it.
_agy_collapse() { local p="$1"; while [[ "$p" == //* ]]; do p="${p#/}"; done; printf '%s' "$p"; }
# Physical path of a directory, without CDPATH or a double slash; fails if it does not exist.
_agy_realdir() { local d; d="$(CDPATH='' cd -- "$1" 2>/dev/null && pwd -P)" && [[ -n "$d" ]] && _agy_collapse "$d"; }
# The deny rule uses the same canonical home the sandbox sees (--setenv HOME), not the raw $HOME.
_agy_home_json="$(_agy_json_escape "$(_agy_realdir "${HOME:-/nonexistent}" || printf '%s' "${HOME:-}")")"
AGY_SANDBOX_SETTINGS='{"permissions":{"deny":["read_file(**/.env*)","read_file('"$_agy_home_json"'/.ssh/**)","read_file('"$_agy_home_json"'/.aws/**)"'
# HARNESS_SANDBOX_DENY: more folders under $HOME that agy's own read tool must not open (a project's private data), space separated
for _agy_dir in ${HARNESS_SANDBOX_DENY:-}; do
	AGY_SANDBOX_SETTINGS+=',"read_file('"$_agy_home_json/$(_agy_json_escape "$_agy_dir")"'/**)"'
done
AGY_SANDBOX_SETTINGS+=']}}'

# git without the inherited GIT_* variables (GIT_DIR, GIT_WORK_TREE...), which override -C and falsify the validation.
_agy_git_vars() { compgen -e | grep -E '^GIT_[A-Za-z0-9_]+$' || true; }
_agy_git() {
	local -a u=(); local v
	while IFS= read -r v; do u+=(-u "$v"); done < <(_agy_git_vars)
	env ${u[@]+"${u[@]}"} git "$@"
}

agy_sandboxed() {
	(( $# >= 2 )) || { echo "Usage: agy_sandboxed <worktree> <command...>" >&2; return 1; }
	local wt="$1"; shift
	local CDPATH='' # an inherited CDPATH would make cd print the path and corrupt wt_real
	command -v bwrap >/dev/null 2>&1 || { echo "Error: bwrap is not installed; refusing to run agy without a sandbox." >&2; return 1; }

	# An empty, relative or "/" $HOME would point --tmpfs at nothing or at the root.
	local home_real
	home_real="$(_agy_realdir "${HOME:-}")" && [[ "${HOME:-}" == /* && -n "$home_real" && "$home_real" != / ]] || { echo "Error: invalid HOME (empty, relative or /): '${HOME:-}'" >&2; return 1; }

	local wt_real gitdir common main_root p nm agy_bin pb pd
	# Fail closed on any error: without set -e, an empty value would end up in --tmpfs / or --bind "" "".
	wt_real="$(_agy_realdir "$wt")" && [[ -n "$wt_real" ]] || { echo "Error: invalid worktree: $wt" >&2; return 1; }
	gitdir="$(_agy_git -C "$wt_real" rev-parse --absolute-git-dir 2>/dev/null)" && [[ -n "$gitdir" ]] || { echo "Error: $wt_real is not a git repo" >&2; return 1; }
	common="$(_agy_git -C "$wt_real" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" && [[ -n "$common" ]] || { echo "Error: no git-common-dir in $wt_real" >&2; return 1; }
	main_root="$(_agy_realdir "$common/..")" && [[ -n "$main_root" ]] || { echo "Error: could not resolve the main repo" >&2; return 1; }
	# The main repo (with its .env) is never a valid worktree.
	if [[ "$wt_real" == "$main_root" || "$gitdir" == "$common" ]]; then
		echo "Error: $wt_real is the main repo, not a linked worktree" >&2; return 1
	fi

	# Everything is built from the canonical home (no symlinks or ..): if $HOME were a symlink under /tmp,
	# masking it would leave the real home visible. Inside the sandbox HOME also points to the canonical one.
	local -a a=(--ro-bind / / --dev /dev --proc /proc --tmpfs /tmp --tmpfs "$home_real" --setenv HOME "$home_real"
		--unshare-pid --unshare-ipc --die-with-parent --new-session)
	# Inherited GIT_* variables (GIT_DIR...) are also cleared inside: they would point at the main repo, which is read-only.
	local v
	while IFS= read -r v; do a+=(--unsetenv "$v"); done < <(_agy_git_vars)
	# If the main repo lives outside the home, mask its root too (the .env is there).
	case "$main_root" in "$home_real"/*) ;; *) a+=(--tmpfs "$main_root");; esac

	# Binds come after the tmpfs mounts. Only the worktree and its gitdir are writable.
	a+=(--ro-bind "$common" "$common" --bind "$gitdir" "$gitdir" --bind "$wt_real" "$wt_real")
	# node_modules is mounted only if it resolves exactly to <main repo>/node_modules (adv-review.sh creates the symlink), read-only for the host.
	nm="$(readlink -f -- "$wt_real/node_modules" 2>/dev/null || true)"
	if [[ -n "$nm" && "$nm" == "$main_root/node_modules" && -d "$nm" ]]; then
		# An overlay, so tools that keep a cache in node_modules (astro check, vite) can write: the writes stay in memory
		# and the real folder never changes. Read-only where this bwrap or kernel has no overlay.
		if bwrap --ro-bind / / --overlay-src "$nm" --tmp-overlay "$nm" -- true >/dev/null 2>&1; then
			a+=(--overlay-src "$nm" --tmp-overlay "$nm")
		else
			a+=(--ro-bind "$nm" "$nm")
		fi
	fi
	# type -P ignores functions and aliases. Each path is made absolute here (bwrap runs after a cd) and mounted
	# at its logical path (the one the command will see, even if it is a symlink) and at the real one, if different.
	agy_bin="$(type -P agy 2>/dev/null || true)"
	for p in "$agy_bin" "$home_real/.nvm" ${AGY_SANDBOX_RO[@]+"${AGY_SANDBOX_RO[@]}"}; do
		[[ -n "$p" ]] || continue
		[[ "$p" == /* ]] || p="$PWD/$p"
		[[ -e "$p" ]] || continue
		nm="$(readlink -f -- "$p" 2>/dev/null || true)"
		[[ -n "$nm" && -e "$nm" ]] || continue
		# Destination without ".", ".." or "//": physical parent directory + name of the last component
		# (which keeps a final symlink). If the last component is "." or "..", the real path is used.
		pb="$(basename -- "$p")"
		if [[ "$pb" == . || "$pb" == .. ]] || ! pd="$(_agy_realdir "$(dirname -- "$p")")"; then p="$nm"; else p="${pd%/}/$pb"; fi
		a+=(--ro-bind "$nm" "$p")
		[[ "$nm" == "$p" ]] || a+=(--ro-bind "$nm" "$nm")
	done
	# agy's own state and credentials: it needs to write them (token refresh, conversations). No other command gets them.
	if [[ "$(basename -- "$1")" == agy ]]; then
		for p in "$home_real/.gemini" "$home_real/.config/antigravity" "$home_real/.cache/antigravity"; do
			[[ -e "$p" ]] && a+=(--bind "$p" "$p")
		done
	fi

	(cd -- "$wt_real" && exec bwrap "${a[@]}" --chdir "$wt_real" -- "$@")
}
