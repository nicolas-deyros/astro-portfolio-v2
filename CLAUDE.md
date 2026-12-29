# Project Context

## Project Overview

**Nicolás Deyros Portfolio** — modern, high-performance portfolio built with **Astro 7.x**. Hybrid rendering (SSR + Static), comprehensive testing, SEO optimization, and enterprise-level admin panel. Uses **Astro Islands** architecture for optimal client-side hydration. Performance target: Lighthouse 90+.

## Tech Stack

- **Framework:** Astro 7.x (with Astro Actions)
- **Language:** TypeScript (strict mode)
- **Styling:** Tailwind CSS 4.3.x (via Vite plugin)
- **UI:** React 19 (islands)
- **Database:** Drizzle ORM + Turso (LibSQL) — 7 tables: `FormSubmissions`, `Links`, `AdminSessions`, `Clients`, `ClientSessions`, `ClientNodes`, `LoginAttempts`
- **File Storage:** Vercel Blob — private client files with signed download URLs
- **Content:** MDX with Content Collections + Zod validation
- **Testing:** Vitest, Puppeteer/Playwright
- **Email:** React Email + Resend
- **Analytics:** Google Analytics via Partytown (web worker, production only)
- **Deployment:** Vercel (SSR adapter) with CDN edge caching
- **AI Skills:** `.agents/skills/` — 18 skills including Astro, Playwright, Browser-Use, Interface-Design, Brainstorming, SEO-Audit, Clean-Code

## Architecture — Astro Specifics

### Islands & Hydration Strategy

Only interactive components get client directives. Static content ships zero JS.

- `client:idle` — Contact form (not critical path)
- `client:load` — Skill badges (immediate interaction needed)
- `client:visible` — Audio player (lazy hydration)
- `client:only="react"` — Client-only rendering when SSR not needed
- No directive — Everything else (static HTML)

### Hybrid Rendering (`output: 'server'`)

| Route                                          | Prerender        | Why             |
| ---------------------------------------------- | ---------------- | --------------- |
| Blog (`[slug]`, `[...page]`, tags, categories) | `true`           | Static content  |
| `robot.txt.ts`                                 | `true`           | Static          |
| API (`auth.json.ts`, `sendEmail.json.ts`)      | `false`          | Dynamic         |
| Admin pages                                    | Default (server) | Auth required   |
| Home, Contact                                  | Default (server) | Dynamic content |

### Content Collections

Single `blog` collection in `src/content/config.ts` with Zod schema:

- `title` (max 60 chars for SEO), `description` (max 160 chars)
- `draft`, `category`, `tags`, `date`, `image`, `author`

### Astro Actions

- `sendEmail` — Contact form → Resend email → DB insert
- Link management CRUD actions (spread from `./links.ts`)
- All use `defineAction` with Zod input validation

### View Transitions

`ClientRouter` from `astro:transitions` in Layout. Theme persistence via `astro:after-swap` event.

### Middleware

Centralized in `src/middleware.ts`:

- Admin auth: Protects `/admin/*` (except `/admin/login`)
- Client portal auth: Protects `/client/*` (except `/client/login`) — validates `client_session` + `client_token` cookies
- Client page isolation: Protects `/clients/[slug]/*` — verifies the session's client slug matches the URL slug
- Security headers: HSTS, CSP, X-Frame-Options, X-XSS-Protection, Referrer-Policy, Permissions-Policy

### Integrations

`mdx`, `partytown`, `sitemap` (excludes /admin, /client, /clients), `astro-icon`, `react`

## Key Directories

- `src/actions/` — Type-safe server actions (form processing, data mutations)
- `src/pages/` — File-based routing (SSR & Static endpoints)
- `src/components/` — Reusable UI components (Islands, Atomic Design)
- `src/content/` — Type-safe MDX blog collection
- `src/layouts/` — Single layout wrapper (with ClientRouter)
- `src/lib/` — Business logic: `email.ts`, `session.ts`, `clientSession.ts`, `clientAuth.ts`, `blogPostUtils.ts`, `audioPlayer.ts`, `browserDetection.ts`
- `src/utils/` — Shared utilities
- `src/db/` — Drizzle schema (`schema.ts`, 7 tables)
- `db/` — Legacy seed data
- `test/` — Comprehensive test suites
- `docs/` — Technical documentation
- `config/` — ESLint, Prettier, Vitest, CSpell, textlint configs
- `.agents/` — Skill definitions
- `tools/` — Custom CLI scripts (git-start, session-init, docs-sync, git-flow, adv-review, verify-repo)
- `scripts/` — `setup-worktree.sh`: loads Node and links or installs `node_modules` in a worktree

## Commands

### Development

```bash
npm run dev              # Start dev server (localhost:4321, opens browser)
npm run dev:clean        # Start dev server without opening browser
npm run build            # Build for production
npm run preview          # Preview production build
npm run db:push          # Push Drizzle schema to a NEW Turso DB (never run against production)
npm run db:generate      # Generate SQL migration files (review before applying)
npm run db:migrate       # Apply migration files to the connected Turso DB (review SQL first)
```

### Testing

```bash
npm test                 # Run all tests (Vitest)
npm run test:run         # Run all tests once (no watch)
npm run test:watch       # Tests in watch mode
npm run test:coverage    # Tests with coverage report
npm run test:critical    # Critical tests only (grammar, mdx, seo)
npm run test:integration # Integration + E2E tests
npm run test:admin       # Admin interface tests
```

### Code Quality

```bash
npm run lint             # ESLint (auto-fix)
npm run lint:all         # ESLint + textlint + cspell
npm run format           # Prettier formatting
npm run spell            # Spell check (CSpell)
npm run type-check       # Astro type checking
npm run check            # Quick check (lint:all + critical tests)
npm run check:full       # Full check (lint:all + all tests)
```

### Dependency Management

```bash
npm run deps:check           # Check for outdated packages
npm run deps:upgrade         # Upgrade Astro + all packages
npm run deps:scan            # Full Socket.dev supply chain scan (see the Socket note below)
npm run deps:audit           # Quick Socket.dev audit of current dependencies
```

> **Socket.dev is a global tool, not a project dependency.**
> It must be installed globally and the npm wrapper must be active on any machine working on this project:
>
> ```bash
> npm install -g socket    # one-time global install
> socket wrapper on        # intercepts every npm install system-wide
> ```
>
> Verify the wrapper is active: `alias npm` must show `socket npm` (open a new terminal first).
>
> Scans need an API token with the `full-scans:create` scope (`socket login --api-token`); browser sign-in is read-only.
> With the wrapper on, run `socket scan create --report` directly: `npm run deps:scan` exits with an error. Never commit the token.
>
> The `~/.npmrc` setting `ignore-scripts=true` blocks lifecycle scripts globally — keep it.

```bash
npm run session:init                     # Pull master + report outdated deps (no upgrade)
npm run session:init -- --upgrade        # Same, plus deps:upgrade (dedicated deps branch only)
npm run git:start <branch-name> "<desc>" # Create feature branch + Draft PR
npm run review:adv -- <branch> [base]    # Run parallel adversarial review in detached worktrees (--wip, --judge)
npm run review:adv:watch -- --once       # Scan local branches for new commits and auto-run adversarial review
./tools/verify-repo.sh                   # Harness check (command in .agents/review-config.sh)
./tools/adv-review-pending.sh            # List pending review verdicts
npm run docs:sync                        # Sync documentation and changelog
npm run git:ship                         # Full check + ship (PR ready + auto-merge)
npm run pr:automerge -- <number>         # Enable squash auto-merge on one PR (no permission prompt)
```

### Codebase Intelligence (Fallow)

Static analysis for unused code, duplication, and complexity. Free layer, no install needed (npx). Config: `.fallowrc.json`.

```bash
npm run fallow            # Run all analyses (dead code + duplication + health)
npm run fallow:dead       # Unused files, exports, deps, types, circular deps
npm run fallow:dupes      # Duplicated code blocks across the codebase
npm run fallow:health     # Complexity hotspots and refactor targets
npm run fallow:audit      # Changed-files-only audit (scoped to origin/master diff)
npm run fallow:fix        # Preview automatic dead-code removal (dry-run)
```

> All rules are set to `warn` (never blocks CI). Flip to `"error"` in `.fallowrc.json` once the backlog is clean.
> CI runs automatically on every PR via `.github/workflows/fallow.yml` — posts a summary comment and inline annotations.

### Lighthouse CI

`.github/workflows/lighthouse.yml` audits each successful Vercel preview (warns below 90). It runs from the default branch, so changes to it apply after merge. Needs the `VERCEL_AUTOMATION_BYPASS_SECRET` repository secret. See `docs/PERFORMANCE_TESTING.md`.

## Development Conventions

- **Type Safety:** Strict TypeScript everywhere. All new code must be typed.
- **Styling:** Tailwind CSS utility classes. Scoped `<style>` blocks in Astro files or CSS Modules for component-specific styles.
- **Testing:** New features MUST include tests (unit, integration, and/or end-to-end as appropriate).
- **Commits:** Conventional commits enforced by commitlint. Pre-commit hooks (lint-staged) auto-lint and format. Pre-push hooks run critical tests. Hooks live in `.husky/` and are wired by the `prepare` script (`git config core.hooksPath .husky`) — no husky package.
- **Documentation:** Maintain `docs/` for significant architectural changes.
- **Astro Components:** Use typed `Props` interface. Prefer static over hydrated. Choose the least-eager client directive that works.
- **Content:** All blog content in MDX. Schema validated by Zod. SEO limits enforced in schema.

## Workflow — STRICTLY ENFORCED

### 1. Session Init

Before any work:

```bash
npm run session:init
```

It only reports outdated dependencies. Dependency upgrades go in their own branch (`npm run session:init -- --upgrade`), never mixed into feature or content work.

### 2. Branching

**Direct commits to `master` (or `main`) are FORBIDDEN** — the `.husky/pre-commit` hook rejects them. Always use feature branches, without asking first:

1. Create branch + Draft PR: `npm run git:start <branch-name> "<description>"`
2. Develop using TDD: Write tests → Implement → Refactor
3. Verify before pushing: `npm run check`

### 3. Delivery

Every change, however small, includes these steps. Do them without being asked and list them in any plan or summary:

1. Docs: run `npm run docs:sync`, then update whatever the change made stale — `docs/`, `README.md`, and this file
2. Security: state whether `SECURITY.md` is affected; update it if so
3. Version: bump `package.json` (SemVer) and add a `CHANGELOG.md` entry
4. Full verification: `npm run check:full`
5. PR lifecycle: Mark Ready for Review (`gh pr ready`) → Enable Auto-Merge (`npm run pr:automerge -- <number>`)

Claude Code permissions shared by the team live in `.claude/settings.json` (allow/ask/deny rules). Force pushes and remote-branch deletion are denied. `gh pr merge` always asks; `npm run pr:automerge -- <number>` runs only `gh pr merge <number> --auto --squash`, so the delivery step does not. Personal overrides go in the gitignored `.claude/settings.local.json`.

## Engineering Preferences

Follow these strictly when making recommendations or writing code:

- **DRY** — Flag repetition aggressively
- **Well-tested** — More tests > fewer tests. Non-negotiable.
- **Engineered enough** — Not under-engineered (fragile, hacky). Not overengineered (premature abstraction, unnecessary complexity).
- **Edge cases** — Handle more, not fewer. Thoughtfulness > speed.
- **Explicit over clever** — Always.

## Review Protocol

For every code change, evaluate:

1. **Architecture** — System design, component boundaries, dependency graph, data flow, security
2. **Code Quality** — Organization, DRY violations, error handling, edge cases, tech debt
3. **Tests** — Coverage gaps, assertion quality, missing edge cases, untested failure modes
4. **Performance** — N+1 queries, memory, caching opportunities, slow code paths

For each issue found:

- Describe concretely with file/line references
- Present 2-3 options (including "do nothing" when reasonable)
- For each option: effort, risk, impact, maintenance burden
- Give opinionated recommendation mapped to my preferences above
- Ask for confirmation before proceeding

### Before Starting Any Change

Default to **SMALL CHANGE** without asking. Use BIG CHANGE only when the user says so, or propose it when the change spans several subsystems.

1. **BIG CHANGE** — Interactive, one section at a time (Architecture → Code Quality → Tests → Performance), max 4 issues per section
2. **SMALL CHANGE** — One question per review section

Number issues, letter options, recommended option first.

## Technical Debt & Known Issues

See `docs/ISSUES.md` for full details and implementation plan.

> Run `npm run fallow:dead` to surface unused exports/files across the DRY violations below.
> Run `npm run fallow:health` to prioritise SRP god-files by complexity score.

- **DRY Violations (Critical) — RESOLVED**
- ~~**Duplicate email logic**~~ — Fixed
- ~~**Triplicate auth**~~ — Fixed
- ~~**Duplicate Zod schemas**~~ — Fixed
- ~~**`@astrojs/db` removed in Astro 7**~~ — Migrated to Drizzle ORM + Turso (PR #67)

### SRP Violations

- ~~**`src/lib/audioPlayer.ts`** (892 lines)~~ — Largely addressed: now ~403 lines, with parsing/visualization/progress/chunking extracted into `contentFilter.ts`, `audioVisualization.ts`, `progressTracker.ts`, `textChunker.ts`.
- ~~**`src/pages/admin/links.astro`** (1325 lines)~~ — Fixed: now ~149 lines; CRUD UI extracted into the `AdminLinksManager.tsx` React island.

### Boy Scout (Cleanup)

- ~~Debug `console.log` in `api/links.json.ts` and `admin/links.astro`~~ — Fixed (ISSUE-07); the three in `admin/crm.astro` were removed in v4.4.9.
- ~~Unnecessary comments in `session.ts` and `auth.json.ts`~~ — Fixed (ISSUE-08)
- Magic numbers: session duration, byte lengths, Chrome AI version threshold
- ~~`prerender = true` in `TopPosts.astro`~~ — Fixed (ISSUE-09)
- ~~`z.string().transform()` for dates~~ — Fixed: `z.coerce.date()` in `src/content.config.ts` (ISSUE-10)

### Error Handling Patterns

- ~~**No custom error hierarchy**~~ — Addressed: `src/lib/errors.ts` provides an `ApplicationError` hierarchy (`UnauthorizedError`, `ValidationError`) with `code`/`statusCode`, plus `toApplicationError` and standardized JSON response helpers, used by the API endpoints (ISSUE-14).
- ~~**Stack traces destroyed**~~ — Moot: `actions/links.ts` was removed; `errors.ts` preserves the original via the ECMAScript 2022 `cause` option (ISSUE-15).
- **Errors swallowed** — `actions/index.ts` catches and returns `{success: false}` hiding error type from callers.
- **Middleware unprotected** — `middleware.ts` has zero try-catch. DB failure crashes with unhandled exception.
- **Inconsistent API error formats** — 3 different error response shapes across endpoints.
- ~~**No auth rate limiting**~~ — Addressed: `src/lib/rateLimit.ts` (DB-backed `LoginAttempts` table, 5 attempts/15 min) gates both `auth.json.ts` and `client/auth.json.ts` login cases (ISSUE-21).

### API Design Violations

- **Verb-based URL** — `POST /api/sendEmail.json` uses verb instead of resource noun.
- **RPC-in-REST** — `auth.json.ts` routes 3 operations (login/logout/validate) via single POST with `action` body field.
- **Wrong HTTP status codes** — Endpoints return `200 OK` for errors with `{success: false}` body instead of proper 4xx/5xx codes.
- ~~**Dual API surface**~~ — Resolved: the unused link Astro actions were removed (PR #65); links are served only via REST, email only via the `sendEmail` Action.
- **Missing Content-Type validation** — `auth.json.ts` and `links.json.ts` don't validate JSON content type.

### SEO Issues

- ~~**No canonical tags**~~ — Fixed: `Head.astro` sets one canonical per page, always with a trailing slash like the sitemap (`src/lib/seo.ts`).
- **No structured data** — Zero JSON-LD markup. Missing Person, BlogPosting, BreadcrumbList, site schemas.
- **OG image is favicon.svg** — Social shares show tiny icon. Need proper 1200×630 PNG OG image, ideally per-page.
- ~~**404 page**~~ — Fixed: `h1 → h2` outline and meta description are in place (verified in `docs/UI_AUDIT.md`).

### UI / Design

- `PRODUCT.md` — product truth for design work (audiences, success, WCAG 2.2 AA).
- `DESIGN.md` + `.impeccable/design.json` — the current visual system; refine against it, do not redesign.
- `docs/UI_AUDIT.md` — ranked UI findings (P1–P3) for the public site, admin, and client portal.

## MCP Servers

No `.mcp.json` is checked in. Useful servers to configure locally:

- **astro-mcp** — Astro framework operations (`npx -y @astrojs/mcp-server`)
- **GitHub** — GitHub integration for repos, issues, and PRs (`npx -y @modelcontextprotocol/server-github`)

<!-- agent-harness:start -->

## Adversarial review: Phase 4 (resolving verdicts)

`./tools/adv-review-watch.sh` audits branches and writes verdicts to `.claude/adversarial-review/<branch>-<date>/verdict.md`. Reviewers and judge run with `agy` or Codex (`--engine`), never with Claude Code.

- The `SessionStart` hook in `.claude/settings.json` reports pending verdicts. If any have `Accepted` findings, tell the user in your first reply (count and path) and ask whether to run Phase 4.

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
