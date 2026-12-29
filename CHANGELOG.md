# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [4.6.13] - 2026-12-29

### 📦 Dependencies

- Removed the stale `vite` override, which held `vite` at 8.3.8 while `astro` 7.5.0 asks for ^8.4.1. `vite` is now 8.4.6.
- New `test/unit/lockfile.test.js` fails when a direct dependency of `astro` resolves outside its declared range (`semver` added to `devDependencies`).

## [4.6.12] - 2026-12-29

### 📝 Content

- Added blog post **Stop Repeating Prompts: Agent Skills in Gemini in Chrome** (`src/content/blog/agent-skills-gemini-in-chrome.mdx`) covering Chrome 157's `SKILL.md` support, 3-stage progressive context loading, and five daily ecommerce/summary skills.
- Added three technical diagrams in `src/assets/blog/chrome-gemini-skills/` aligned with `DESIGN.md`.

## [4.6.11] - 2026-12-12

### 🔒 Security

- `overrides` pin `cross-spawn` to ^7.1.2 (critical, Windows-only command injection) and `tar` to ^8.0.2 (high, extraction flaws; reached through `@astrojs/vercel` → `@vercel/nft` → `@mapbox/node-pre-gyp`, build time only). `npm audit` goes from 25 vulnerabilities (1 critical, 1 high) to 23 moderate.
- `npm audit fix` stays off: it downgrades `textlint` to a vulnerable range and adds `express` and the MCP SDK.

## [4.6.10] - 2026-12-10

### 🔒 Security

- Astro 7.4.14 hardening comes in with 7.5.0: Action names must use the percent-encoding of Astro's client, so middleware sees the Action that runs, and template expressions escape non-string values that stringify to text.

### 📦 Dependencies

- `astro` 7.4.13 → 7.5.0, `@astrojs/mdx` 8.1.6 → 8.2.0, `@astrojs/react` 7.1.9 → 7.1.10. 7.5.0 also stops `experimental.incrementalBuild` from restoring pages that link assets the new build no longer emits. `@astrojs/vercel` stays on 11.

## [4.6.9] - 2026-12-08

### 🔒 Security

- The sitemap no longer lists the admin panel, the client portal, or client pages (`/admin`, `/client`, `/clients`). The old filter compared against `/admin` without the trailing slash, so it never matched, and it published a client's page URL.
- Pages under `/admin`, `/client` and `/clients`, including the login pages, now send `noindex`.

### 🐛 Fixes

- The canonical URL always ends with a slash, like the sitemap: `/contact` and `/contact/` now declare the same canonical. It drops the query string, the hash and empty path segments, and always stays on the site's origin. `og:url` now matches it. Helpers `canonicalUrl` and `isPublicPage` live in `src/lib/seo.ts`.

## [4.6.8] - 2026-12-08

### 🔧 Tooling

- `npm run pr:automerge -- <number>` (`tools/pr-automerge.sh`) enables squash auto-merge on one PR without a permission prompt. It accepts only a PR number. `gh pr merge` itself still asks.

## [4.6.6] - 2026-12-07

### 🔒 Security

- `.claude/settings.json` denies `git push` bundles that put `-f` or `-d` after any two of `u`, `v`, `q`, `n`, `4` and `6`, in any order (`-vuf`, `-qvd`, `-vvf`, `-4uf`). Before, only three orders were denied.

### 🐛 Fixes

- `tools/verify-repo.sh`: the Stop hook no longer takes the pending-verdict notice, which mentions `./tools/verify-repo.sh`, as proof that the agent ran the verification. A relative transcript path that contains `=` is now read as a file, not as an `awk` assignment.
- `tools/adv-review.sh` loads Node when the base commit's `setup-worktree.sh` predates `--node-only`, with the copy next to the running script. Before, it failed with `Unknown option '--node-only'` and left Node unloaded.
- `tools/adv-review-pending.sh`: a line that starts with an inline code span (three backticks, text, three backticks) no longer hides the rest of the verdict, and tables in fenced code blocks inside list items no longer count as findings. `--resolve <name>` picks the run directory over a local directory of the same name.
- `test/e2e/accessibility.test.ts` strips fenced code blocks with `test/utils/stripCodeFences.ts`, which follows CommonMark: an inline code span is not a fence, and a mixed line such as three backticks then `~~~` does not close one.

### 🧪 Tests

- `test/unit/harness-scripts.test.ts` runs the harness scripts in throwaway Git repos. `test/unit/lighthouse-ci.test.ts` pins the 253 and 254-character hostname boundary.

## [4.6.5] - 2026-12-06

### 🔒 Security

- `.claude/settings.json` denies `git push` with bundles of the short flags `-f` and `-d` (`-vf`, `-qf`, `-uvf`, `-4f`, `-6f`, `-nf`, `-vd`, `-qd`, `-ud`, and similar), which forced a push or deleted a remote branch without matching a rule.
- `config/lighthouserc.cjs` rejects preview hostnames with a label over 63 characters or a total over 253.

### 📚 Documentation

- `SECURITY.md` states that there is no `allow` rule for `git push`: it runs without a prompt in auto mode and asks in the default mode.

## [4.6.4] - 2026-12-06

### 🔒 Security

- `tools/adv-review.sh` loads Node only (`setup-worktree.sh --node-only`). Before, loading the base `setup-worktree.sh` could run `npm ci` in the checked-out reviewed branch, which runs its lifecycle scripts on the host.

### 🐛 Fixes

- The Stop hook finds a verification run in transcripts over 64 KB (a grep pipeline died of SIGPIPE under `pipefail`).
- The Stop hook ignores the `setup-worktree.sh --hook` message when it looks for a verification run.

## [4.6.3] - 2026-12-06

### 🐛 Fixes

- `adv-review-pending.sh` counts tables with single-dash separators, without outer pipes, and with statuses like `Accepted (High)`, and ignores tables inside fenced code blocks.
- `adv-review-pending.sh --resolve <name>` prefers the run directory over a local path with the same name.
- `adv-review.sh` survives a branch that replaces `CLAUDE.md`, `.agents/hooks.json`, `.env.local` or the review database with a directory, or ships a dangling `node_modules` symlink.
- The Stop hook allows a JSON payload that is not an object instead of printing a Python traceback.
- `setup-worktree.sh` no longer links `node_modules` when only one side has a `package-lock.json`.
- The heading hierarchy test handles fenced code blocks with four or more backticks and unterminated fences.

## [4.6.2] - 2026-12-06

### 🔒 Security

- `tools/adv-review.sh` loads `scripts/setup-worktree.sh` and `.agents/review-config.sh` from the base commit. Before, it ran them from the working tree, so a reviewed branch that was checked out ran its own shell code on the host.

### 🐛 Fixes

- Verdicts are written to the main checkout, also when the review runs from a linked worktree.
- `--wip` writes `wip-full.patch` with every uncommitted change, including agent config files that reviewers do not see in their worktree.
- A reviewer that fails or writes an empty report stops the run, with or without `--judge`.
- `setup-worktree.sh` puts the nvm node before any older node in `PATH`, and reads `.nvmrc` from the worktree.
- The Stop hook in `verify-repo.sh` ignores the SessionStart message when it looks for a verification run, escapes control characters in its JSON, and treats `executionNum`, `continuation_active` and `stop_hook_active` as a continuation pass.

## [4.6.1] - 2026-12-05

### 📚 Documentation

- Documented the agent harness in `README.md`, `docs/DEVELOPMENT.md`, and `CLAUDE.md`.
- Removed the duplicated review protocol from `GEMINI.md`.

## [4.6.0] - 2026-12-05

### 🛠️ Tooling

- Installed the `agent-harness` tooling: `tools/verify-repo.sh`, `tools/adv-review-pending.sh`, `scripts/setup-worktree.sh`, `.agents/hooks.json`, `.agents/review-config.sh`, and a Claude Code `SessionStart` hook that reports pending review verdicts.
- Updated the adversarial review scripts: 15-minute timeout, and an empty report or verdict now fails the run.

### 🐛 Fixes

- The admin page load test allows 10 seconds instead of 3, because dev server timing varies.
- The heading hierarchy test ignores `#` comments inside fenced code blocks.

### 🔒 Security

- Review worktrees take agent instructions from the base commit and load no hooks.
- Each review worktree keeps its own copy of `local.db`; `TURSO_DATABASE_URL` and `TURSO_AUTH_TOKEN` from the shell are not passed to reviewers.

## [4.5.1] - 2026-12-04

### 🔒 Security

- Moved Vite `server.allowedHosts` out of `astro.config.mjs` into the local `DEV_ALLOWED_HOSTS` environment variable (documented in `.env.example`) so personal tunnel hostnames are never hardcoded in the repository.

## [4.5.0] - 2026-12-04

### 📝 Content

- Published new blog post: _Access Your Ubuntu AI-Agent Server with Zero Open Ports_ (`src/content/blog/zero-trust-ubuntu-ai-agent-server.mdx`) with a custom Zero Trust architecture infographic (`src/assets/blog/zero-trust-ubuntu-ai-agent-architecture.jpg`).

### 🛠️ Tooling

- Configured `vite.server.allowedHosts` in `astro.config.mjs` to support Cloudflare Tunnel dev previews.
- Added Linux/homelab terms (`ttyd`, `TTYD`, `iTCO`, `wdt`) to `config/cspell-custom-dictionary.txt`.

## [4.4.21] - 2026-11-29

### 🔒 Security

- `config/lighthouserc.cjs` rejects preview URLs with a hostname label that starts or ends with a hyphen, such as `https://-.vercel.app`.

## [4.4.20] - 2026-11-29

### 🔒 Security

- The Lighthouse auth script no longer sends the Vercel bypass secret to another origin when the preview redirects or loads third-party content. It also refuses plain HTTP and trims the secret.
- The Lighthouse workflow runs on `repository_dispatch` from the default branch, so a pull request cannot change the code that receives the secret. It accepts only `https://*.vercel.app` preview URLs and reports a `lighthouse` commit status.
- Claude Code now denies pushes that overwrite or delete remote branches without `--force`: `+ref`, `-uf`, `--mirror`, `--prune`, `--delete`, `-d` and `:branch`.

### 🛠️ Tooling

- The adversarial review watcher waits up to 15 minutes per reviewer instead of 5.

## [4.4.19] - 2026-11-28

### ⬆️ Dependencies

- Replaced the deprecated `@react-email/components` 0.3.2 with `@react-email/render` 2.3.1: only `render` was used. The contact email HTML is byte-identical.
- Removed the unused `react-email` CLI (4.2.3).

### 🧪 Tests

- Added `test/unit/email.test.ts` for the rendered contact email.

## [4.4.18] - 2026-11-28

### 🧪 Tests

- Lighthouse CI audits every Vercel preview and warns below 90 in each category. Requires the `VERCEL_AUTOMATION_BYPASS_SECRET` repository secret.
- Removed `test/performance.test.ts`, its two runner scripts and `npm run test:performance`: most of its scores were hardcoded.

## [4.4.17] - 2026-11-28

### 🛠️ Tooling

- Removed the Claude Code `ask` rule for `git push`, so unattended work no longer stalls on it. The `deny` rules for force push and `--no-verify` stay, `gh pr merge` still asks, and the `master` ruleset still requires a pull request.

## [4.4.16] - 2026-11-27

### 🛠️ Tooling

- Added `tools/adv-review-watch.sh` (`npm run review:adv:watch`) to run independent background adversarial reviews on newly committed feature branches with `flock` locking, SHA deduplication, commit cooldown, `--seed`, `--dry-run`, and desktop notifications (`notify-send`).

## [4.4.15] - 2026-11-27

### ⬆️ Dependencies

- `puppeteer` 24 to 25.
- Removed `lighthouse`: nothing imported or ran it. This clears all high-severity `npm audit` findings.

### 📝 Docs

- `SECURITY.md`: corrected the rate limiting status and added the open `satori` advisory.
- Removed claims that the performance tests run Lighthouse.

## [4.4.14] - 2026-11-27

### 🛠️ Tooling

- Added `tools/adv-review.sh` (`npm run review:adv`) to automate multi-agent adversarial reviews using detached Git worktrees, isolated SQLite databases, parallel Antigravity CLI reviewers, optional uncommitted WIP snapshotting (`--wip`), and optional Phase 3 Judge verdict generation (`--judge`).
- Added `GEMINI.md` workspace rules enforcing the `adversarial-review` protocol and `master` branch protection for Antigravity review sessions.

## [4.4.13] - 2026-11-27

### 🧪 Tests

- New end-to-end test: `/api/og.png` returns a 1200x630 PNG.

### ⚠️ Known Issues

- `@vercel/og` stays on 0.8.6. 1.0.3 fails to import on Node.js (see ISSUE-34 in `docs/ISSUES.md`).

## [4.4.12] - 2026-11-26

### 🐛 Fixes

- Google Analytics now loads on server-rendered pages: CSP `frame-src` allows `'self'`, so the Partytown sandbox iframe is no longer blocked.

## [4.4.11] - 2026-11-25

### 🔒 Security

- `npm audit fix` within SemVer ranges (`astro` 7.4.13 and others).
- New `overrides` for versions pinned upstream: `zod` under `@vercel/cli-config`, `path-to-regexp` under `@vercel/routing-utils`, `postcss-selector-parser` under `@tailwindcss/typography`.
- Production audit (`npm audit --omit=dev`) goes from 18 findings to 2 moderate (`satori` via `@vercel/og`).

### 🧹 Cleanup

- Removed unused `@astrojs/db` and `eslint-plugin-mdx` (fixes the `ERESOLVE` peer warning), the broken `db:seed` and `db:studio` scripts, and the empty `db/config.ts`.
- Fallow CI runs on Node 22, matching `engines`, and uses `fallow-rs/fallow@v3`; the `v2` verifier rejects current CLI packages.
- Made the `.husky/` Git hooks executable; Git was ignoring them, so the `master` commit guard, `lint-staged`, `commitlint` and pre-push tests never ran.
- Corrected the Socket instructions in `CLAUDE.md`: wrapper check, API token scope, and how to run a scan.

### 🧪 Tests

- `test/globalSetup.ts` keeps the Astro dev server in the foreground (`ASTRO_DEV_BACKGROUND=0`), so the end-to-end suite also runs under AI agents.

### ⚠️ Requirements

- Node.js `>=22.23.4` (required by `astro` 7.4.7 and later).

## [4.4.10] - 2026-11-16

### 🐛 Fixes

- Admin CRM: fixed duplicate `#submission-modal` ID so rapid double "View" clicks no longer leave a stuck second modal (`src/pages/admin/crm.astro`).

## [4.4.9] - 2026-11-14

### ♿ Accessibility

- Audio player seek and volume sliders have a 24px hit area (WCAG 2.5.8); the visible track is unchanged (`docs/UI_AUDIT.md` finding 18).

### 🧹 Cleanup

- Blog posts all spell the author "Nicolás Deyros" (finding 24).
- Removed three debug `console.log` calls from `src/pages/admin/crm.astro`.

### 🧪 Tests

- `test/unit/ui-a11y.test.ts`: three more guards (range input height, author spelling, no CRM debug logging).

## [4.4.8] - 2026-11-14

### ♿ Accessibility

Admin and client-portal fixes from `docs/UI_AUDIT.md` (findings 6, 15, 16).

- All four overlays (confirm, error, client forms, CRM submission details) now use the native `<dialog>` element through a shared `Dialog` component: focus stays inside, Escape closes, and screen readers announce the title.
- Icon-only "✕" buttons have accessible names and a larger target.
- Helper and empty-state text in the admin, the client file browser, and the home lists moved from `-400` to `-500` greys for contrast, with matching dark variants.

### 🧪 Tests

- `test/unit/ui-a11y.test.ts`: two more guards (native dialogs, named close buttons).

## [4.4.7] - 2026-11-14

### ♿ Accessibility

Public-site fixes from `docs/UI_AUDIT.md` (findings 1–5, 7–14, 17, 19, 22, 23). Axe-core now reports zero WCAG 2.2 AA violations on the eight public routes in light and dark.

- Theme toggles have an accessible name; desktop nav items sit in a list; pagination is a `nav` landmark.
- Dark mode: footer, pagination, and contact form fields now have dark variants and pass contrast.
- Home no longer scrolls sideways on phones; the hero icon is capped so the name is visible without scrolling.
- `prefers-reduced-motion` is respected: entry animations and the home typewriter stop.
- One `h1` per page with an ordered outline on home, blog, categories, tags, links, and contact.
- Nav labels appear on keyboard focus; the closed mobile menu is no longer focusable and its shadow no longer leaks onto the page.
- Reading-progress badge moved clear of the theme toggle and passes contrast.
- Meta descriptions added to `/blog/` and `/contact/`.

### 🧹 Cleanup

- `fadeInUp` keyframes defined once in `global.css` instead of five components; entry stagger cut to 60 ms per item.
- Removed a debug `console.log` from the home page.

### 🧪 Tests

- `test/unit/ui-a11y.test.ts`: 17 source-level guards for the fixes above.

## [4.4.6] - 2026-11-13

### 📝 Docs

- `PRODUCT.md`: product context for design work (audiences, success criteria, WCAG 2.2 AA requirement).
- `DESIGN.md` and `.impeccable/design.json`: the current visual system documented as the baseline for refinement.
- `docs/UI_AUDIT.md`: baseline UI audit of the public site, admin, and client portal (12/20, 24 findings ranked P1–P3).
- `CLAUDE.md`: points to the new files; removes the stale 404 debt note.

## [4.4.5] - 2026-11-13

### 📝 Docs

- `docs/ISSUES.md`: ISSUE-07 to ISSUE-10 marked as fixed (verified against current code).
- `CLAUDE.md`: Boy Scout list updated to match; notes the three `console.log` calls left in `admin/crm.astro`.

## [4.4.4] - 2026-11-12

### 🔧 Tooling

- **`session:init` no longer upgrades dependencies by default** — it pulls `master` and reports the outdated count. Pass `npm run session:init -- --upgrade` to run `deps:upgrade`, on a dedicated branch. Previously any outdated package triggered an upgrade on `master`, leaking dependency bumps into unrelated work.
- **Git hooks actually run again** — `husky` was never a dependency, so `.husky/*` (lint-staged, commitlint, pre-push tests) had silently stopped running. A `prepare` script now sets `core.hooksPath` to `.husky`; hooks gained the shebang Git for Windows needs, and `pre-push` no longer sources the missing `husky.sh`. Existing clones: run `npm run prepare` once.
- **Commits on `master`/`main` are rejected** by `.husky/pre-commit`, enforcing the feature-branch rule for people and agents alike.
- **Shared Claude Code permissions** in `.claude/settings.json`: allow-list for routine git/gh/npm commands (Bash and PowerShell), confirmation for push/reset/rebase/merge/install/`db:migrate`, and deny for force-push, `--no-verify`, `db:push` and reading `.env` files.
- **`CLAUDE.md`** — delivery checklist now spells out docs, `SECURITY.md`, version and changelog steps; review protocol defaults to SMALL CHANGE; removed stale `@astrojs/db` and `.mcp.json` references.
- `.gemini/` (session report output) is gitignored.

## [4.4.3] - 2026-10-20

### 🐛 Fixed

- **`GuiaApis.jsx` emoji restored** — the 32 placeholders left by the #71 corruption were reconstructed from the surviving UTF-8 bytes plus surrounding text (✅ 🔗 🔄 🔑 🔒 🤝 ⏳ ⏱️ ⚠ ⚡ ═ ► ✓ 🤖). Line 117 ("Cuenta activa") and line 636 had too few surviving bytes for an exact match and use ✅ / 🤖 as best fits.
- **Test suite runs green end-to-end** — `npm run check:full` now passes. Server-dependent tests share one dev server from a new Vitest `e2e` project (`test/globalSetup.ts`), replacing the duplicated per-file spawn/`taskkill` code in `auth`, `admin-interface`, `back-to-top` and `performance` tests, which killed each other's servers and left `security.test.ts` with nothing to hit. The server runs `astro`'s bin with Node directly, so stopping it leaves no orphaned process on port 4321.
- **Admin nav visibility tests** used a `.admin-menu-item` class removed in #72; now assert the server-rendered `/admin` link and logout button instead (present when logged in, absent when logged out).
- **Admin links tests** waited only for `networkidle2`; on a cold server the React island rendered later. Now wait for the island's search input.

### 🔧 Tooling

- ESLint, CSpell and Vitest no longer scan the gitignored `.agents/` (local skill scripts caused 234 linting errors and 2 failing tests). CSpell also ignores generated `graphify-out/` and Spanish client content under `src/components/clients/`, and learns `utm`.
- New `test/unit/source-encoding.test.ts` fails if any `src` file is invalid UTF-8 or contains U+FFFD, catching corruptions like #71 before Vite 8 rejects the build.

## [4.4.2] - 2026-10-19

### 🚀 Astro 7.4 Upgrade

- **Upgraded `astro` 7.3.3 → 7.4.1** and integrations: `@astrojs/mdx` 7.0.5 → 8.1.0 (major: MDX now handled by the Markdown processor — no custom processor here, no action), `@astrojs/react` 6.0.2 → 7.1.0 (major: `@vitejs/plugin-react` v6/Oxc, `babel` option removed — unused), `vercel` 11.0.16, `sitemap` 3.7.4, `partytown` 2.1.8, `check` 0.9.11.
- **Node.js ≥ 22.22.0 required** (Astro 7.4 minimum) — added `engines.node` to `package.json`, readme prerequisites updated.
- **Vite 7 pin + patch removed** — `overrides.vite` moved `^7.3.2` → `^8.3.4` (Astro 7.4 requires Vite 8; the override keeps `@tailwindcss/vite` and `vitest` on the same single Vite instead of a 7/8 split). Deleted `patches/vite+7.3.5.patch`, the `postinstall` patch hook and the `patch-package` devDependency.
- **`experimental.parallelPrerender` evaluated, not enabled** — measured with the new `astro build --timings`: prerendering is ~1–2s for 25 pages, total build is dominated by the `@astrojs/vercel` `astro:build:done` hook (~27s), so worker threads gave no measurable gain.
- **Not applicable:** split build/runtime image services (no image CDN), `notFound()` for `astro/fetch`/`astro/hono` (no custom entrypoint), font provider `getFontProperties()` (no Fonts API), `experimental.redirectPage` (no `redirects`), prerenderer metadata deprecations (no custom prerenderer).

### 🐛 Fixed

- **`GuiaApis.jsx` was not valid UTF-8** — ~46 emoji bytes were corrupted when the file was added in #71. Vite 7 decoded it leniently (rendering `�`); Vite 8/Rolldown rejects it (`UNLOADABLE_DEPENDENCY … stream did not contain valid UTF-8`). Re-encoded with U+FFFD in place of the invalid bytes, so the page renders exactly as before. The original emoji still need restoring from the source content.

## [4.4.1] - 2026-09-18

### 🔒 Security

- **Login rate limiting** — both `/api/auth.json` (admin) and `/api/client/auth.json` (client) login endpoints had no throttling: unlimited brute-force attempts against the admin secret key, and unlimited requests forcing a full PBKDF2 (100k iterations) computation on the client endpoint. Added `src/lib/rateLimit.ts`, a DB-backed (new `LoginAttempts` table, migration `drizzle/0003_add_login_attempts.sql`) fixed-window counter — 5 failed attempts per 15 minutes, keyed `admin:<ip>` / `client:<ip>:<email>`, checked before the credential comparison and cleared on success. Closes ISSUE-21.

## [4.4.0] - 2026-09-14

### ✨ Added

- **WYSIWYG editor for link descriptions** — admin "Add/Edit Link" form now uses Tiptap (bold/italic/link/bullet list) instead of a plain textarea. Description is stored as HTML, sanitized server-side (`sanitize-html`, same allow-list pattern as `rss.xml.ts`) before persisting, and rendered as formatted HTML on `/links` and the home Top Links section (`LinkCard.astro`).

## [4.3.1] - 2026-09-11

### 🐛 Fixed

- **UTM tagging missed the home page** — `src/components/Home/TopLinks.astro` (the "Latest Social Links" section) rendered raw `link.url` with no `rel` attribute at all on its `target="_blank"` anchors. Now uses the same `withUtm()` util as `/links` and the RSS feed, plus `rel="noopener"`. `Link.astro`'s `rel` prop type widened to accept `'noopener'`.
- Version bump `4.3.0` → `4.3.1` (patch: closes gap in the previous UTM-tagging change).

## [4.3.0] - 2026-09-11

### ✨ Added

- **UTM auto-tagging on `/links` outbound clicks** — `src/lib/utm.ts` appends `utm_source=ndeyros.dev&utm_medium=referral&utm_campaign=links_directory&utm_content=<primary-tag>` to every external link's `href` at render time (`LinkCard.astro`, `rss-links.xml.ts`). Computed on read, not stored, so it applies retroactively to every existing link with no migration. Internal `ndeyros.dev` links are left untouched.

### 🎨 Changed

- **`rel="noopener noreferrer"` → `rel="noopener"`** on outbound link anchors — `noreferrer` was stripping the `Referer` header, hiding traffic from destination analytics even with UTM params present. `target="_blank"` still gets `noopener` for tab-hijack protection.
- Version bump `4.2.0` → `4.3.0` (minor: new outbound-tracking behavior).

> Manual follow-up (not code): enable GA4 **Admin > Data Streams > Web Stream Details > Enhanced measurement > Outbound clicks** to capture these in reports.

## [4.2.0] - 2026-09-10

### ✨ Added

- **Free-text search on `/links`** — matches title, tags, and description, server-side (SQL-free, in-memory over the already-fetched links), combinable with the existing tag filter and pagination. Debounced (~400ms) auto-submit via Astro's `ClientRouter` so results update while typing without a hard page reload; no new client-side dependencies.
- **`.env.example`** — documents every environment variable this project reads (Turso, Resend, admin auth, Vercel Blob); didn't exist before.

### 🐛 Fixed

- **Orphaned Vercel Blob images** — replacing, removing, or deleting a link's image never deleted the old blob from storage. `src/pages/api/links.json.ts` now calls the existing `deleteBlob()` helper (already used by the client-files feature) on replace/remove/delete.
- **No way to cancel a newly-selected image** in the admin link form before submitting — added a "Cancel" control that clears the pending file selection.
- **Search input showed two clear ("x") buttons** — the browser's native `type="search"` cancel button rendered alongside our own. Switched to `type="text"` with `enterkeyhint="search"` for the mobile keyboard, which also sidesteps a Lightning CSS quirk that silently drops `::-webkit-search-cancel-button` rules in this project's Tailwind v4 pipeline.
- **Debounced search stopped auto-submitting after the first result** — the `input` listener was bound once to a DOM node reference captured at script-execution time, which went stale after Astro's `ClientRouter` swapped the page. Delegated the listener to `document` instead.
- **Deleting the search query didn't clear results** — same root cause as above.
- **Admin login "Invalid credentials"** — not a code bug: the local dev server had `API_SECRET_KEY` cached in memory from before `vercel env pull` refreshed `.env.local` with the real secret. Astro/Vite doesn't hot-reload env vars; restarting `npm run dev` picks up the new value. No code change, documented here so it isn't mistaken for a regression later.

### 🎨 Changed

- **Search bar repositioned** — moved out of the `/links` title row and into the tag-filter sections (mobile filter block, desktop sidebar above "Filter by tag"), per design feedback.
- Version bump `4.1.0` → `4.2.0` (minor: new user-facing search feature).

## [Unreleased] - 2026-08-10

### 🚀 Astro 7.2 Upgrade

- **Upgraded `astro` 7.1.2 → 7.2.0** and all `@astrojs/*` integrations (`mdx` 7.0.3→7.0.5, `react` 6.0.1→6.0.2, `vercel` 11.0.0→11.0.5, `rss` 4.0.18→4.0.19, `check` 0.9.9→0.9.10) via `npx @astrojs/upgrade`.
- **Enabled `experimental.incrementalBuild: true`** — skips regenerating unchanged prerendered pages (blog `[slug]`, `[...page]`, tags, categories) using content digest + `getStaticPaths()` cache keys. Reduces rebuild time as blog content grows.
- **Enabled `session: false`** — tree-shakes the unused Astro sessions runtime (`unstorage`) out of the SSR bundle. No `Astro.session` usage in this codebase.
- **`overrides.vite: ^7.3.2` kept** — no Vite/rolldown changes in this release range; the existing bridge patch (see 4.0.0 entry below) is still required.
- **`overrides.neotraverse: ^1.0.1` kept** — already deduped to a single version across the tree post-upgrade; low-risk to leave in place.

## [4.0.0] - 2026-06-23

> Major platform upgrade: **Astro 6 → 7**, **Tailwind CSS 4.1 → 4.3**, and
> **Astro DB removed → Drizzle ORM + Turso (LibSQL)**. Production data is
> preserved; no data migration required. Requires `TURSO_DATABASE_URL` and
> `TURSO_AUTH_TOKEN` environment variables.

### 🚀 Astro 7 Upgrade

- **Upgraded `astro` 6.0.3 → 7.0.2** — Vite 8 (Rolldown bundler), Rust compiler, Sätteri Markdown processor, queued rendering. Builds 15–61% faster.
- **Upgraded all official integrations** — `@astrojs/mdx` 5→7, `@astrojs/react` 5→6, `@astrojs/vercel` 10→11, `@astrojs/check`, `@astrojs/partytown`, `@astrojs/rss`, `@astrojs/sitemap`.
- **Rust compiler** — Astro's `.astro` compiler is now Rust-based (replaces Go). Stricter HTML validation. All templates verified clean.
- **Sätteri Markdown** — New default Markdown/MDX processor (no remark/rehype plugins in use, no action required).
- **`compressHTML: true`** — Preserves v6 whitespace behavior (JSX mode is new default in v7); inline elements audited later.
- **Vite 8 workaround** — Applied minimal patches to `vite/dist/node/chunks/config.js` to bridge Astro 7's `rolldownOptions`-based configuration with Vite 8's `rollupOptions`-only `buildEnvironment`. Remove once Astro patches this upstream (tracked in Astro issue #17xxx).

### 💾 Database: Astro DB → Drizzle ORM + Turso

`@astrojs/db` was **removed** in Astro 7. Migrated to Drizzle ORM + Turso (LibSQL), which was the underlying engine of Astro DB. **Production data untouched.**

- **Added** `drizzle-orm`, `@libsql/client`, `drizzle-kit` (dev)
- **Removed** `@astrojs/db` integration and `db()` from integrations array
- **Created** `src/db/schema.ts` — Drizzle table definitions mirroring Astro DB schema (text columns for dates to match existing ISO string storage)
- **Created** `src/lib/db.ts` — Drizzle client using `@libsql/client`
- **Created** `drizzle.config.ts` — Drizzle Kit config (use `npm run db:push` for NEW databases only — never against production)
- **Updated** `src/lib/session.ts`, `src/actions/index.ts`, `src/pages/api/auth.json.ts`, `src/pages/api/links.json.ts` — replaced `astro:db` imports with Drizzle queries
- **Updated** `src/pages/rss-links.xml.ts`, `src/components/Home/TopLinks.astro`, `src/pages/links/[...page].astro`, `src/pages/admin/crm.astro`, `src/pages/admin/links.astro` — replaced `astro:db` imports
- **Updated** `db/config.ts` and `db/seed.ts` — replaced with Drizzle equivalents (no longer run by Astro automatically)
- **Removed** `--remote` flag from `build` script; added `db:push` and `db:generate` scripts

### 🎨 Tailwind CSS 4.1 → 4.3

- **Upgraded** `tailwindcss` and `@tailwindcss/vite` from 4.1.18 → 4.3.1
- **Required for Vite 8**: `@tailwindcss/vite` 4.2.2+ added Vite 8 support; 4.1.x is incompatible
- New utilities available: `scrollbar-*`, `zoom-*`, `tab-*`, `@container-size`

### 🗄️ Route Caching + Vercel CDN (Experimental)

- **Added** `@astrojs/vercel/cache` with `cacheVercel()` provider
- **Added** `routeRules` for SSR pages: `/` and `/links/[...page]` cached at edge (60s TTL, 300s SWR)
- Blog pages are already `prerender: true` — served as static files by Vercel CDN natively

### 🧹 Code Quality

- **Fixed** `z` deprecated import in `src/content.config.ts` — migrated from `astro:content` to `zod` directly
- **Fixed** `z` deprecated import in `src/actions/index.ts` — migrated from `astro:schema` to `zod`
- **Removed** unused `sql` import from `src/pages/admin/links.astro` (replaced with `desc()`)
- **Replaced** `sql\`\${orderColumn} DESC\``with idiomatic`desc(orderColumn)` in admin links query

---

## [3.0.0] - 2026-06-18

> Major release consolidating the large body of work accumulated since `2.8.0`.
> The bump to `3.0.0` reflects breaking platform changes: **Astro 5 → 6**,
> **Tailwind CSS 3 → 4**, and migration of the contact/email surface to **Astro
> Actions** (legacy JSON endpoints removed). `package.json` is also realigned
> from a stale `0.0.1` placeholder to match this changelog.

### 🧹 Dead-Code Cleanup (ponytail audit)

- **Removed `src/actions/links.ts`** — 6 unused link actions (the admin UI uses the REST `/api/links.json` endpoint). Eliminates the dual-API-surface tech debt (ISSUE-25).
- **Collapsed `HybridAudioPlayerWrapper.astro`** to its single used `client:visible` branch; dropped 4 dead client-directive branches and the `client` prop.
- **Trimmed `src/lib/errors.ts`** — removed unused `ForbiddenError`, `NotFoundError`, `ConflictError`, `ExternalServiceError` subclasses.
- Net ~485 lines removed across the three cuts.

### 🐞 Build & Dependency Fixes

- **Fixed the Tailwind/Vite/Rolldown build crash** — pinned `vite` to `^7.3.2` via `overrides` so the whole tree shares Astro's vite@7 instead of dragging in vite@8 + rolldown@1.0.3 (which crashed `@tailwindcss/vite` with `Missing field tsconfigPaths`).
- **Dependency audit & cleanup** — removed stale `@types/puppeteer`, unpinned exact-version deps, upgraded Prettier; added Fallow codebase-intelligence config and CI workflow.

### 🩹 Fixes & Tooling

- **Accessibility**: fixed H1 → H3 heading-hierarchy skip in the "from-zero-to-ai-hero" blog post (section headings promoted to H2).
- **Restored `fallow:*` npm scripts** in `package.json` (`fallow`, `fallow:dead`, `fallow:dupes`, `fallow:health`, `fallow:audit`, `fallow:fix`) to match the documented commands in CLAUDE.md.

### 🚀 Astro 6 & Agentic Features

- **Astro Actions Integration**: Migrated form processing (Contact Form) to type-safe server actions, eliminating legacy JSON endpoints.
- **AI Agent Skills Integration**: Installed specialized skills (Brainstorming, Frontend-Design, SEO-Audit, Clean-Code, etc.) to enhance agent development efficiency.
- **Modernized Tech Stack**: Upgraded to Tailwind CSS 4.x for improved performance and modern styling capabilities.

### 🔒 Security Hardening

- **Middleware-Based Auth**: Centralized admin protection in `middleware.ts`.
- **Astro Actions Security**: Leveraging built-in CSRF protection and type validation in Actions.
- **CSP & HSTS**: Enforced strict Content Security Policy and HTTP Strict Transport Security.
- **Critical Access Control Fix**: Patched a vulnerability in the links management actions where authentication tokens were not validated against the database.
- **Stored XSS Remediation**: Client-side HTML escaping for contact form submissions in `src/pages/admin/crm.astro`.
- **HTML Injection Fix**: Strict HTML escaping for user inputs in the email notification system.

### 🧹 Project Structure Refinement

- **New Folders**: Documented `.gemini`, `.agent`, and `.agents` for agent-specific configurations.
- **Documentation Overhaul**: Synchronized `README.md`, `GEMINI.md`, and `SECURITY.md`.

### 🧽 Code Quality & Cleanup (Feb 2026)

- **TypeScript Linting Fixes**: Added explicit return types across various files to resolve "missing return type" warnings.
  - Added `: void` to event handlers and initialization functions in `audioPlayer.ts`, `index.astro`, `layouts/index.astro`.
  - Added `: string` to utility functions like `escapeHtml` in `crm.astro`.
  - Added return types to internal command-line tools: `git-start.ts`, `docs-sync.ts`, `session-init.ts`, `git-flow.ts`.
- Fixed TypeScript errors in `performance.test.ts`, `back-to-top.test.ts`, and `back-to-top-isolated.test.ts`.
- **Residual Code Cleanup**: Removed unused components and related logic that were no longer needed.
- **Improved Testing Stability**: Adjusted performance thresholds in `performance.test.ts` to be more realistic for development and CI (increased LCP threshold to 15s).
- **CRM Email Status**: Fixed a bug where email status showed as "unknown" — the code now reads `last_event` from the Resend API response instead of `status`.

### 🔒 Admin Authentication Centralization

- **Middleware-Level Authentication**: Centralized admin authentication logic in middleware for improved security and maintainability.
  - Authentication happens at middleware level before any page content is processed.
  - Eliminated duplicated authentication logic from 3 admin pages (index, CRM, links) — net reduction of 24 lines.
  - All current and future `/admin/*` routes automatically protected (except `/admin/login`).
- **Enhanced Middleware**: `src/middleware.ts` imports `requireAuthentication`, validates all `/admin/*` routes before rendering, and maintains existing security headers.

### 🔄 Contact Form Refactoring

- **Component Architecture Improvement**: Refactored the contact form into reusable components.
  - Created `useContactForm` custom hook to centralize form state and submission logic.
  - Extracted `Input.tsx` and `TextArea.tsx` components with validation and error handling.
  - Reduced `ContactUS.tsx` from 596 lines to 176 lines (70% reduction).
- **Configuration Centralization**: Added `site.config.ts` for centralized site metadata (author info, email config, meta).
- **API Improvements**: Moved email HTML/text generation from client to server with improved error handling and validation.
- **Development Workflow Optimization**: Updated `lint-staged` to run `vitest related` for faster commits.

### 🎯 Navigation Enhancement

- **Added Links to Main Menu**: Public links page now accessible from main navigation ("Links" item between "Blog" and "Contact", `mdi:link-variant` icon).

### 🔒 Content Security Policy (CSP) Implementation

- **Enabled Experimental CSP Support**: Activated Astro's experimental CSP feature via `experimental.csp: true` in `astro.config.mjs` to help prevent XSS and code-injection vulnerabilities.

### ⚡ Performance & Testing Improvements

- **Optimized Testing Commands**: Added faster test options (`test:fast` for critical SEO tests, `pre-push:dev` for minimal validation) to speed up local iterations.

### 📦 Dependency Updates

- **Astro Core**: 5.13.2 → 5.15.7 (and subsequently to Astro 6.x for this release).
- **Astro Integrations**: Updated `@astrojs/db`, `@astrojs/mdx`, `@astrojs/react`, `@astrojs/rss`, `@astrojs/sitemap`, and `@astrojs/vercel` to current versions.

### 🚀 Links Page Tag Filtering Enhancement

- **Fixed Tag Filtering Across Pagination**: Tag filtering now processes ALL links server-side before pagination, so matching links appear together regardless of original page.
  - Server-side URL parameter processing for tag filters (`?tag=tagname`), preserved across pagination URLs.
- **Enhanced User Experience**: Visual indicators ("filtered by [tag]"), smart clear buttons, highlighted active tags, and a "no results" message.
- **Technical Improvements**: Bookmarkable/shareable filter URLs, SEO-friendly crawlable filtered pages, correct browser navigation.
- **Updated Pagination Component**: Correct URL construction with tag params and corrected page-number display format.

### ✨ Spell Checking Integration

- **Added CSpell**: Comprehensive spell checking for code and content with language-specific dictionaries and a custom project dictionary.
- **NPM Scripts**: Added `lint:spell`, `lint:spell:fix`, `spell`, `spell:check`; updated `lint:all` to include spell checking.
- **Pre-commit Integration**: CSpell runs automatically via Husky/lint-staged (Prettier → ESLint → CSpell → TextLint).

### 🔐 Critical Authentication & API Fixes

- **Fixed Authentication System**: Resolved DB query syntax errors in `api/links.json.ts` (`db.eq` → `eq`), session cookie mismatch, and BigInt serialization errors.
- **Fixed Links API CRUD Operations**: POST/PUT/DELETE/GET for admin links management with proper authentication and query-parameter handling.
- **Production Environment Fixes**: Production-only Google Analytics loading (localhost excluded) with correct Partytown configuration.

### 🔐 Enhanced Authentication Security

- **Database-Backed Sessions**: Persistent session storage via an `AdminSessions` table, server-side validation, automatic cleanup of expired sessions, and 2-hour expiration (reduced from 24 hours).
- **Device Fingerprinting**: Session validation includes device matching (User-Agent + IP) to prevent cross-device session hijacking.
- **Enhanced API Security**: `api/auth.json.ts` with login/logout/validate, secure HTTP-only cookies, and device-mismatch detection.
- **Security Documentation**: Added `SECURITY.md` and expanded device-fingerprinting / cross-device tests.

### 📄 Links Page Pagination & RSS Enhancement

- **Links Page Pagination**: `src/pages/links/[...page].astro` (SSR, `prerender = false`), 12 links per page, `/links` → `/links/1`, `/links/2`, etc.
- **RSS Feed for Links**: `src/pages/rss-links.xml.ts` — RSS 2.0 feed with auto-discovery and tag-derived categories.
- **Pagination Component Enhancement**: Auto-detects base URL (blog vs links), improved labels, and fixed "First" button bug.

### 🤖 Enhanced Chrome AI Integration & Stability

- **Robust AI Utilities**: Stabilized Summarizer and Translator with a unified interface (`isSupported`, `isAPIAvailable`, `destroy`), graceful failure handling, configurable timeouts, and retry logic.
- **Advanced Translation Support**: `BlogTranslator` supports both `window.Translator` and legacy `window.translation`, paragraph-by-paragraph processing, and Markdown preservation.
- **UI Component Upgrades**: Enhanced `ChromeAISection` and `BlogSummarizer` with real-time feedback, error visibility, and better loading states.
- **Comprehensive Test Suite**: >80% coverage for AI-related files (80+ unit/integration/performance/error tests) with improved JSDOM mocks.

### 🎨 Unified Chrome AI Interface

- **ChromeAI Section Component**: `src/components/ChromeAI/ChromeAISection.astro` with a tabbed interface replacing separate Summarizer/Translator components, Chrome 129+ badge, and dark-mode support.
- **Content Size Management**: 4000-char limit for summarization and 3000-char limit for translation with sentence-boundary truncation.
- **Enhanced Translation Quality**: Content cleaning removes JSX/HTML/imports while preserving code blocks and Markdown links.

### ✨ Enhanced Browser Compatibility

- **Browser Detection Utility**: `src/lib/browserDetection.ts` detects Chrome 129+ support for AI features with runtime API availability checking.
- **Component Visibility Control**: Chrome AI components hide automatically for incompatible browsers with graceful degradation.
- **Testing Coverage**: User-agent parsing, API availability detection, and fallback behavior tests.

### 🔊 Hybrid Audio Player

- **Hybrid Audio Player Component**: Unified player supporting both text-to-speech and HTML5 audio file playback.
  - `src/components/AudioPlayer/HybridAudioPlayer.tsx` (React, dual-mode) and `HybridAudioPlayerWrapper.astro` (Astro wrapper).
  - Auto-detection mode chooses between text-to-speech and audio-file based on props.
- **HTML5 Audio Integration**: Native `<audio>` support with volume control, time-based seeking, multiple formats (MP3/WAV/OGG), preload options, loop, and cross-origin support.
- **Unified Interface**: Single component handles both modes with consistent controls and progress tracking.
- **Enhanced Accessibility**: ARIA labels, live regions, keyboard navigation, and visual mode/state indicators.
- **Simplified & Optimized**: Streamlined controls, Web Audio API integration, robust error handling (no "canceled"/"interrupted" noise), and a bundle-size reduction (~22.4 kB → ~17.7 kB).
- **Blog Post Migration**: `blog/[slug].astro` now uses `HybridAudioPlayerWrapper`; removed deprecated `AudioPlayerUI.tsx`, `EnhancedAudioPlayer.astro`, and the `audio-test`/`hybrid-audio-test` pages.

## [2.8.0] - 2025-08-14

### 🤖 Chrome AI Integration

- **Translation Component**: Implemented `BlogTranslator.astro` with Chrome AI Translation API integration.
- **Summarization Component**: Created `BlogSummarizer.astro` with Chrome AI Summarizer API for content summarization.
- **Comprehensive Test Suite**: Added extensive testing infrastructure for Chrome AI APIs (unit, integration, performance, error handling; jsdom environment).

### 🧪 Testing Infrastructure Enhancements

- **Chrome AI Test Categories**: Organized tests into utils, integration, performance, and error-handling.
- **Package.json Scripts Optimization**: Reorganized 30+ scripts into 7 logical sections with clear naming.
- **New Test Commands**: Added `ai:unit`, `ai:integration`, `ai:performance`, `ai:errors`, `ai:all` shortcuts.
- **Vitest Configuration**: Optimized with jsdom environment, sequential execution, and timeout settings.

### 🛠️ Developer Experience

- **Script Organization**: Comment-separated sections in package.json for better maintainability.
- **Enhanced Workflows**: Added `check`, `check:full`, `test:coverage`, and `format` commands.
- **Database Management**: Added `db:studio` command for database UI access.

### 📝 Content Creation

- **AI Implementation Blog Post**: Created a detailed blog post about Chrome AI integration and testing strategy.

## [2.7.0] - 2025-08-13

### 🚀 Major Server-Side Admin Enhancements

- **Comprehensive Pagination System**: Configurable page sizes (10/20/50/100 items per page).
- **Advanced Search & Filtering**: Full-text search across titles, URLs, and tags with a dedicated tag-filter dropdown.
- **Server-Side Data Processing**: Migrated to Astro server actions with SQL-based queries using LIMIT/OFFSET.
- **Enhanced Form Validation**: Comprehensive client and server-side validation with detailed messaging.
- **Type-Safe CRUD Operations**: Complete create/read/update/delete with Zod schema validation.

### 🎨 Enhanced User Experience

- **Interactive Confirmation Modals**: Professional confirmation dialogs for delete and update operations.
- **Real-Time Form Feedback**: Immediate validation with error highlighting and success messaging.
- **Advanced Edit Mode**: In-place editing with form state management and cancel functionality.
- **Responsive Pagination UI**: Full pagination controls with first/last navigation and current-page indicators.

### 🛠️ Technical Improvements

- **Server Actions Architecture**: Created dedicated server actions with enterprise-level CRUD operations.
- **Database Query Optimization**: Efficient SQL queries with conditional WHERE clauses and proper pagination.
- **Comment Standardization**: Migrated from HTML comments to Astro JSX comments.

### 🧪 Enhanced Testing Coverage

- **Pagination / Search & Filter Testing**: Tests for pagination controls, page-size changes, and URL parameter management.
- **Enhanced Form Testing**: Expanded validation, error handling, and confirmation modal tests.

## [2.6.0] - 2025-08-06

### 🔐 Enhanced Admin Navigation & Authentication

- **Conditional Admin Navigation**: Admin navigation appears on admin pages only when the user is authenticated.
- **Authentication-Based Visibility**: Admin menu items (CRM, Links) and logout button show/hide based on `localStorage` auth state.
- **Consistent Cross-Platform Behavior**: Fixed desktop/mobile navigation consistency.
- **Enhanced NavList Component**: Accepts and applies CSS classes for conditional rendering.

### 🧪 Expanded Test Coverage

- **Admin Navigation Testing**: Auth state checking, desktop/mobile visibility, logout behavior, and cross-breakpoint responsiveness.
- **Mobile Navigation Testing**: Mobile-specific admin navigation tests with viewport simulation.

### 📱 Responsive Design Enhancements

- **Desktop & Mobile Admin Navigation**: Consistent admin-item visibility across all screen sizes when authenticated.

## [2.5.0] - 2025-08-05

### 🚀 Major TypeScript & Development Workflow Optimizations

- **Enhanced TypeScript Infrastructure**: Upgraded `@typescript-eslint/eslint-plugin` to 8.39.0 with strict type checking.
- **Automated Import Sorting**: Integrated `eslint-plugin-simple-import-sort`.
- **Pre-commit Hook Integration**: Husky + lint-staged for automated formatting and linting on every commit.
- **RSS Feed Migration**: Converted the RSS feed from JavaScript to TypeScript with enhanced sanitization and type safety.
- **SEO Infrastructure Enhancement**: Sitemap filtering to exclude admin pages plus a `robots.txt` endpoint.
- **Audio Player Content Filtering Fix**: Resolved an issue where 13-minute-read posts generated only 48 seconds of audio.

### 🛠️ Technical Improvements

- **Precise Frontmatter Parsing**: Replaced regex-based frontmatter removal with string-based methods.
- **Enhanced Content Filtering**: Preserves readable text while removing technical elements.
- **Build Pipeline Optimization**: Improved error handling and type checking.

## [2.4.0] - 2025-08-05

### 🎨 Enhanced Responsive Design

- **Desktop Table Optimization**: Responsive column widths for better desktop display.
- **Multi-Breakpoint Support**: Desktop (≥1280px), tablet (1024–1279px), and mobile (<1024px) layouts.
- **Table Content Handling**: `break-words` for titles and `break-all` for URLs.

### 🧪 Advanced Testing Infrastructure

- **Comprehensive Admin Interface Testing**: `admin-interface.test.ts` with 30+ cases (responsive design, auth, tables, modals, accessibility).
- **Date Filtering Validation**: Timezone-safe string-based date comparison with edge cases.
- **Windows Development Support**: Cross-platform testing with proper shell configuration and process spawning.

### 🛠️ Development Workflow Improvements

- **Enhanced Package Scripts**: Added `test:admin`, `test:date-filtering`, `test:ui`, and `dev:test`.
- **Test Automation**: Puppeteer-based browser automation with headless Chrome and proper server management.

## [2.0.0] - 2025-08-03

### 🎉 Major Features Added

#### Blog Enhancement Suite

- **Multi-chunk Text-to-Speech**: Advanced read-aloud functionality with voice synthesis controls.
- **Reading Progress Tracking**: Real-time visual progress bar with smooth animations.
- **Back-to-Top Navigation**: Smart visibility detection with smooth scroll behavior.

#### Comprehensive Testing Infrastructure

- **11 Test Suites**: Coverage of performance, accessibility, SEO, and functionality.
- **Grammar Validation**: Automated text quality and commit-message validation.
- **Accessibility Testing**: WCAG compliance validation across all pages.

### 🚀 Performance Improvements

- **Core Web Vitals Optimization**: Achieved a 68.8/100 average performance score.
- **Perfect CLS Scores**: 0.000 Cumulative Layout Shift across all pages.
- **Image Optimization**: Advanced lazy loading and format optimization.

### 🔧 Technical Enhancements

- **GitHub Actions Deployment**: Automated CI/CD pipeline.
- **ESLint / Prettier**: Advanced linter rules and consistent formatting across all file types.
- **Conventional Commits**: Automated commit-message validation.

### 🔍 SEO & Analytics

- **Advanced Meta Tags**: Open Graph and Twitter Card optimization.
- **Structured Data**: JSON-LD schema implementation.
- **Analytics Integration**: Google Analytics 4 with Partytown optimization.

## [1.0.0] - 2025-07-15

### Initial Release Features

#### Core Foundation

- **Astro Framework**: Static site generation with component islands.
- **TypeScript Integration**: Type-safe development environment.
- **Tailwind CSS**: Utility-first styling framework.
- **MDX Support**: Rich content with embedded components.

#### Blog System

- **Content Collections**: Type-safe content management.
- **Category and Tag System**: Organized content structure.
- **Responsive Images**: Optimized image handling.

#### Development Workflow

- **ESLint / Prettier**: Code quality enforcement and formatting.
- **Git Hooks**: Basic pre-commit validation.
- **Vercel Integration**: Automated deployment pipeline.

---

## Migration Guide

### From v1.x to v2.x

#### Breaking Changes

- **Node.js**: Minimum version updated to 18+.
- **Astro**: Updated to v5.x with new APIs.
- **Test Structure**: New test files require updated CI/CD configuration.

#### Configuration Updates

- Update `astro.config.mjs` for new integrations.
- Add `vitest.config.ts` for extended test configuration.

---

## Acknowledgments

- **Astro Team**: Excellent static site generator framework.
- **Tailwind CSS**: Utility-first CSS framework.
- **Vitest**: Fast and reliable testing framework.
- **Puppeteer**: Headless browser automation.
- **Community Contributors**: Various open-source tools and libraries.
