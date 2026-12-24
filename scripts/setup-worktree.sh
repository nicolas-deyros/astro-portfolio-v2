#!/usr/bin/env bash
# Initialize Node (via NVM) and ensure node_modules is linked/installed in a git worktree.
#
# Usage:
#   ./scripts/setup-worktree.sh                 # Setup Node + node_modules in current repo/worktree
#   ./scripts/setup-worktree.sh -- <cmd...>     # Setup and exec <cmd...> with Node in PATH
#   source ./scripts/setup-worktree.sh          # Export NVM PATH into the current shell & ensure node_modules
#   ./scripts/setup-worktree.sh --hook          # Antigravity SessionStart hook mode (reads stdin JSON, emits JSON)
#   ./scripts/setup-worktree.sh --quiet         # Suppress informational output

_setup_worktree_is_sourced() {
	[[ "${BASH_SOURCE[0]}" != "$0" ]]
}

_setup_worktree_json_escape() {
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

_setup_worktree_init_node() {
	local worktree_root="$1"
	local quiet="$2"

	export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"

	# 1. Try loading nvm.sh (handles default alias and .nvmrc).
	#    Disable nounset temporarily because nvm.sh may reference unset vars.
	if [[ -s "$NVM_DIR/nvm.sh" ]]; then
		local had_u=0
		[[ $- == *u* ]] && had_u=1
		set +u
		# shellcheck disable=SC1091
		. "$NVM_DIR/nvm.sh" >/dev/null 2>&1 || true
		# The nvm-selected node must come before any older node already in PATH
		if [[ -n "${NVM_BIN:-}" && -x "$NVM_BIN/node" ]]; then
			export PATH="$NVM_BIN:$PATH"
		fi
		# nvm reads .nvmrc from the current directory, which is not necessarily the worktree
		if [[ -f "$worktree_root/.nvmrc" ]] && command -v nvm >/dev/null 2>&1; then
			(cd "$worktree_root" && nvm use --silent >/dev/null 2>&1) || true
			# nvm use ran in a subshell: resolve the version it picked and put it first in PATH
			local nvmrc_ver
			nvmrc_ver="$(cd "$worktree_root" && nvm version "$(cat .nvmrc)" 2>/dev/null)" || nvmrc_ver=""
			if [[ -n "$nvmrc_ver" && "$nvmrc_ver" != "N/A" && -x "$NVM_DIR/versions/node/$nvmrc_ver/bin/node" ]]; then
				export PATH="$NVM_DIR/versions/node/$nvmrc_ver/bin:$PATH"
			fi
		fi
		[[ $had_u -eq 1 ]] && set -u
	fi

	# 2. Fallback: if node still isn't runnable (e.g., broken symlink or nvm.sh missing),
	#    prepend the newest installed NVM node version directly to PATH.
	if ! node -v >/dev/null 2>&1; then
		if [[ -d "$NVM_DIR/versions/node" ]]; then
			local latest_ver
			latest_ver="$(ls -1 "$NVM_DIR/versions/node" 2>/dev/null | sort -V | tail -n 1 || true)"
			if [[ -n "$latest_ver" && -x "$NVM_DIR/versions/node/$latest_ver/bin/node" ]]; then
				export PATH="$NVM_DIR/versions/node/$latest_ver/bin:$PATH"
			fi
		fi
	fi

	# 3. Verify node & npm actually execute (guards against circular/broken symlinks).
	if ! node -v >/dev/null 2>&1; then
		[[ "$quiet" != "1" ]] && echo "Error: 'node' could not be initialized (checked PATH and NVM_DIR=$NVM_DIR)." >&2
		return 1
	fi
	if ! npm -v >/dev/null 2>&1; then
		[[ "$quiet" != "1" ]] && echo "Error: 'npm' could not be initialized (node=$(command -v node))." >&2
		return 1
	fi

	return 0
}

_setup_worktree_ensure_node_modules() {
	local worktree_root="$1"
	local quiet="$2"
	local nm_path="$worktree_root/node_modules"

	if [[ ! -f "$worktree_root/package.json" ]]; then
		SETUP_NM_STATUS="skipped (no package.json)"
		return 0
	fi

	# Remove broken symlink if present.
	if [[ -L "$nm_path" && ! -e "$nm_path" ]]; then
		rm -f "$nm_path"
	fi

	if [[ -d "$nm_path" ]]; then
		SETUP_NM_STATUS="already present"
		return 0
	fi

	# Try symlinking from the main git worktree when lockfiles match (fast & offline-safe).
	local common_git_dir main_root
	common_git_dir="$(git -C "$worktree_root" rev-parse --git-common-dir 2>/dev/null || true)"
	if [[ -n "$common_git_dir" ]]; then
		main_root="$(cd "$worktree_root" && cd "$common_git_dir/.." && pwd -P 2>/dev/null || true)"
		local worktree_real
		worktree_real="$(cd "$worktree_root" && pwd -P)"

		if [[ -n "$main_root" && "$main_root" != "$worktree_real" && -d "$main_root/node_modules" ]]; then
			local lock_matches=1
			# Same lockfile on both sides, or none on either: a lockfile on one side only means the dependencies differ
			if [[ -f "$worktree_root/package-lock.json" || -f "$main_root/package-lock.json" ]]; then
				if ! cmp -s "$worktree_root/package-lock.json" "$main_root/package-lock.json"; then
					lock_matches=0
				fi
			fi

			if [[ "$lock_matches" -eq 1 ]]; then
				ln -s "$main_root/node_modules" "$nm_path"
				SETUP_NM_STATUS="symlinked from $main_root/node_modules"
				return 0
			fi
		fi
	fi

	# Fallback: install dependencies locally in this worktree.
	[[ "$quiet" != "1" ]] && echo "Installing node_modules in $worktree_root..." >&2
	if [[ -f "$worktree_root/package-lock.json" ]]; then
		if (cd "$worktree_root" && npm ci --no-audit --no-fund >/dev/null 2>&1); then
			SETUP_NM_STATUS="installed via npm ci"
			return 0
		fi
	fi

	# HARNESS_LOCK_GUARD=1: a project that pins exact versions wants to hear when npm install rewrites its lockfile
	local lock_before lock_after
	lock_before="$(sha256sum "$worktree_root/package-lock.json" 2>/dev/null || echo absent)"
	if (cd "$worktree_root" && npm install --no-audit --no-fund >/dev/null 2>&1); then
		lock_after="$(sha256sum "$worktree_root/package-lock.json" 2>/dev/null || echo absent)"
		if [[ "${HARNESS_LOCK_GUARD:-}" == 1 && "$lock_before" != "$lock_after" ]]; then
			echo "Error: npm install changed package-lock.json; review it before continuing." >&2
			SETUP_NM_STATUS="npm install changed package-lock.json"
			return 1
		fi
		SETUP_NM_STATUS="installed via npm install"
		return 0
	fi

	SETUP_NM_STATUS="failed to link or install"
	return 1
}

_setup_worktree_main() {
	local mode="setup"
	local quiet=0
	local node_only=0
	local -a cmd=()

	while [[ $# -gt 0 ]]; do
		case "$1" in
			--hook)
				mode="hook"
				quiet=1
				shift
				;;
			--quiet|-q)
				quiet=1
				shift
				;;
			--node-only)
				node_only=1
				shift
				;;
			-h|--help)
				cat <<'EOF'
Usage:
  ./scripts/setup-worktree.sh                 Initialize Node (NVM) and link/install node_modules
  ./scripts/setup-worktree.sh -- <cmd...>     Initialize environment and exec <cmd...>
  source ./scripts/setup-worktree.sh          Load Node (NVM) into current shell and ensure node_modules
  ./scripts/setup-worktree.sh --hook          Antigravity SessionStart hook mode (JSON stdin/stdout)
  ./scripts/setup-worktree.sh --node-only     Load Node only: never link or install node_modules
EOF
				return 0
				;;
			--)
				shift
				cmd=("$@")
				mode="exec"
				break
				;;
			*)
				echo "Error: Unknown option '$1'. Use '-- <cmd>' to run a command." >&2
				return 1
				;;
		esac
	done

	local target_dir=""
	if [[ "$mode" == "hook" ]]; then
		# Read stdin JSON payload (if any) and extract "cwd" without requiring jq or node yet.
		local payload=""
		if [[ ! -t 0 ]]; then
			payload="$(cat || true)"
		fi
		if [[ -n "$payload" ]]; then
			target_dir="$(printf '%s' "$payload" | sed -n 's/.*"cwd"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)"
		fi
	fi

	if [[ -z "$target_dir" || ! -d "$target_dir" ]]; then
		local script_dir
		script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
		target_dir="$(git -C "$script_dir" rev-parse --show-toplevel 2>/dev/null || pwd -P)"
	fi

	local worktree_root
	worktree_root="$(git -C "$target_dir" rev-parse --show-toplevel 2>/dev/null || printf '%s' "$target_dir")"

	# In non-Node repositories (no package.json), skip Node/npm setup unless explicitly exec'ing a command.
	if [[ ! -f "$worktree_root/package.json" && "$mode" != "exec" ]]; then
		if [[ "$mode" == "hook" ]]; then
			printf '{}\n'
		elif [[ "$quiet" != "1" ]]; then
			echo "No package.json in $worktree_root; skipping Node worktree setup."
		fi
		return 0
	fi

	SETUP_NM_STATUS="unknown"

	local node_ok=1
	local nm_ok=1
	_setup_worktree_init_node "$worktree_root" "$quiet" || node_ok=0
	if [[ "$node_only" -eq 1 ]]; then
		SETUP_NM_STATUS="skipped (--node-only)"
	elif [[ "$node_ok" -eq 1 ]]; then
		_setup_worktree_ensure_node_modules "$worktree_root" "$quiet" || nm_ok=0
	fi

	if [[ "$mode" == "hook" ]]; then
		local msg
		if [[ "$node_ok" -eq 1 && "$nm_ok" -eq 1 ]]; then
			local node_ver node_bin
			node_ver="$(node -v 2>/dev/null || echo 'unknown')"
			node_bin="$(dirname "$(command -v node)")"
			msg="Worktree dev environment ready: Node ${node_ver} (${node_bin}), node_modules ${SETUP_NM_STATUS}. Each run_command starts a fresh shell without nvm in PATH, so run Node/npm/tsc commands via \`./scripts/setup-worktree.sh -- <cmd>\` (e.g., \`./scripts/setup-worktree.sh -- npm test\` or \`./scripts/setup-worktree.sh -- npx tsc -p . --noEmit\`)."
		else
			msg="Warning: worktree dev environment setup incomplete (node_ok=${node_ok}, node_modules=${SETUP_NM_STATUS}). Run \`./scripts/setup-worktree.sh\` before running npm/tsc."
		fi
		printf '{"injectSteps":[{"systemMessage":{"systemMessage":"%s"}}]}\n' "$(_setup_worktree_json_escape "$msg")"
		return 0
	fi

	if [[ "$node_ok" -ne 1 || "$nm_ok" -ne 1 ]]; then
		return 1
	fi

	if [[ "$mode" == "exec" ]]; then
		if [[ ${#cmd[@]} -eq 0 ]]; then
			echo "Error: No command specified after '--'." >&2
			return 1
		fi
		exec "${cmd[@]}"
	fi

	if [[ "$quiet" != "1" ]]; then
		echo "Worktree ready: node $(node -v) ($(command -v node)), npm $(npm -v), node_modules ${SETUP_NM_STATUS}"
	fi
	return 0
}

if _setup_worktree_is_sourced; then
	_setup_worktree_main "$@"
else
	set -euo pipefail
	_setup_worktree_main "$@"
fi
