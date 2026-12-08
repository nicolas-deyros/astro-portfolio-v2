#!/usr/bin/env bash
# Enables auto-merge (squash) on one pull request: the last step of the delivery
# workflow in CLAUDE.md. It runs through `npm run pr:automerge -- <number>`, which
# the shared `npm run *` permission allows, while `gh pr merge *` keeps asking.
# It takes only a PR number, so it cannot pass --admin or merge right away.
set -euo pipefail

if [[ $# -ne 1 || ! "$1" =~ ^[1-9][0-9]*$ ]]; then
	echo "Usage: npm run pr:automerge -- <pr-number>" >&2
	exit 2
fi

exec gh pr merge "$1" --auto --squash
