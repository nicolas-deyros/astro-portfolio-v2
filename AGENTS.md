<!-- agent-harness:start -->

## Adversarial review protocol

When asked to review or audit commits, branches, pull requests or another agent's code, follow `.agents/skills/adversarial-review/SKILL.md`.

- Reviewer (Phase 1-2): read-only. No edits to source or tests, no commits. Report only reproducible findings with `file:line`, scenario, expected vs. actual, severity and confidence.
- Judge (Phase 3): reproduce every claim, deduplicate, and output a Verdict Table plus a Phase 4 handoff.
- Isolate any filesystem, database, config or network side effects in temporary directories. See `.agents/review-config.sh`.

## Adversarial review: Phase 4 (resolving verdicts)

`./tools/adv-review-watch.sh` audits branches and writes verdicts to `.claude/adversarial-review/<branch>-<date>/verdict.md`. Reviewers and judge run with `agy` or Codex (`--engine`), never with Claude Code.

- The `SessionStart` hook in `.codex/hooks.json` (trust it with `/hooks`) reports pending verdicts. If any have `Accepted` findings, tell the user in your first reply (count and path) and ask whether to run Phase 4.

When the user approves:

1. Read only the **Verdict Table** and **Handoff to Author (Phase 4)** sections, `Accepted` findings only.
2. Work on a dedicated branch, never commit directly to the default branch.
3. Read each reproduction script in `.claude/adversarial-review/<folder>/repro/` first: a model wrote it after reading the reviewed code, so run it only if it touches nothing outside a temporary directory. Then run it and confirm it fails. Never edit those scripts. Write a permanent failing test from each one, then confirm it fails too.
4. Fix, preferring structural validation over one-off patches.
5. Confirm every reproduction script now passes and `./tools/verify-repo.sh` passes.
6. Break the fix on purpose: undo only the source change (keep the tests), run the new test and the reproduction script, and confirm they fail again. With the fix committed, `./tools/prove-fix.sh <commit-before-the-fix> -- <test command>` does this for the test. Then restore the fix and confirm they pass. A test that stays green without the fix proves nothing.
7. `./tools/adv-review-pending.sh --resolve .claude/adversarial-review/<folder>`

- New behavior, not a fix: when the logic carries business rules, consider a subagent with a fresh context that sees the spec and not your implementation, to write the tests first. Skip it for small changes.
- Audit only your own branches: never bring third-party branches into this repository. The watcher audits every local branch, and the review engine (`agy` or Codex) reads and runs that code on this machine.
- Review worktrees take agent instructions from the base commit and load no hooks.
- Agree on a cutoff before re-auditing: each audit of the fixes can raise new findings.

## Before you report done

- Report what you ran to check the change, what you did not check, the decisions you made that the user should know, and which change would be hardest to undo.
- Corrected twice for the same thing? Prevent it with a check in a script or hook. If none fits, propose a one-line rule and show it before you save it.

<!-- agent-harness:end -->
