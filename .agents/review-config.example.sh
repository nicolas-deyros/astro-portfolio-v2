#!/usr/bin/env bash
# shellcheck disable=SC2034 # sourced by the tools
# Project-specific configuration for adv-review.sh and verify-repo.sh

# Command used to typecheck and run tests in isolated worktrees.
# Leave commented out to let tools/verify-repo.sh auto-detect (package.json, pytest, Cargo.toml):
# HARNESS_TEST_CMD="./scripts/setup-worktree.sh -- npm test"

# A project that pins exact versions: fail when setup-worktree's npm install rewrites package-lock.json:
# HARNESS_TEST_CMD="HARNESS_LOCK_GUARD=1 ./scripts/setup-worktree.sh -- npm test"

# Environment & data isolation rules enforced on reviewers and judge:
HARNESS_ISOLATION_RULES="Use temporary directories for any local state/DB/cache. Never touch live user configs, production credentials, or system services."

# Seconds the Stop hook waits for the tests before it gives up (default 600):
# HARNESS_STOP_TIMEOUT=600

# Text of an engine's error that means "usage limit"; the review then moves to the next engine (see --engine):
# HARNESS_QUOTA_PATTERN="quota|rate.?limit|usage limit|resource.?exhausted|too many requests|credits|\b429\b"

# Order of engines for --engine auto and mixed:
# HARNESS_ENGINE_ORDER="agy codex"

# Folders under $HOME that agy's read tool must not open, space separated (bwrap already hides all of $HOME):
# HARNESS_SANDBOX_DENY="private-data"

# Folders under $HOME the project's tests need inside the sandbox, mounted read-only, space separated (for example a browser cache):
# HARNESS_SANDBOX_RO=".cache/ms-playwright"

# Paths left out of reviews (default: the harness's own files). Set to "" to review everything:
# HARNESS_REVIEW_EXCLUDE="tools/verify-repo.sh .githooks"

# Domain-specific focus areas for Reviewer 1 (security, data integrity, business rules):
HARNESS_REVIEWER_1_FOCUS="Focus aggressively on input validation, injection vectors, boundary values, state corruption, partial failures, and configuration parsing."

# Domain-specific focus areas for Reviewer 2 (tests, concurrency, UI/UX, error handling):
HARNESS_REVIEWER_2_FOCUS="Focus aggressively on hollow tests that pass without asserting real behavior, unhandled async rejections, race conditions, and resource cleanup."
