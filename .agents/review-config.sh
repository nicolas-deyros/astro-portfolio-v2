#!/usr/bin/env bash
# shellcheck disable=SC2034 # sourced by the tools
# Project-specific configuration for adv-review.sh and verify-repo.sh

# Forces an in-memory database so verification never reaches a real one
HARNESS_TEST_CMD="./scripts/setup-worktree.sh -- env -u TURSO_AUTH_TOKEN TURSO_DATABASE_URL=file::memory: sh -c 'npm run type-check && npm run test:critical'"

HARNESS_ISOLATION_RULES="Only use the disposable file database set in this worktree's .env.local, or file::memory:. Never read env files from other directories, never use production credentials or a remote Turso database, and never run db:push, db:migrate or db:seed. Do not run e2e server tests (port 4321 is shared)."

HARNESS_REVIEWER_1_FOCUS="Focus aggressively on auth, sessions, input validation, security headers, database integrity and boundary values."

HARNESS_REVIEWER_2_FOCUS="Focus aggressively on hollow tests, schema mismatches, Astro SSR and client hydration edge cases, error handling gaps and regressions."
