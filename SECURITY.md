# Security Documentation

## Vulnerability Remediation (January 2026)

The following security vulnerabilities were identified and patched as part of a comprehensive security audit.

### 1. Broken Access Control in Server Actions

**Severity:** Critical
**Fix:** Implemented database-backed token validation in `src/actions/links.ts`. The system now verifies that the Bearer token corresponds to an active, non-expired session in the `AdminSessions` table before allowing any CRUD operations on links.

### 2. Stored Cross-Site Scripting (XSS) in Admin CRM

**Severity:** Critical
**Fix:** Added client-side HTML sanitization in `src/pages/admin/crm.astro`. User-supplied data (names, messages) is now escaped using a custom `escapeHtml` function before being injected into the DOM, preventing the execution of malicious scripts.

### 3. HTML Injection in Email Notifications

**Severity:** High
**Fix:** Implemented server-side HTML escaping in `src/pages/api/sendEmail.json.ts`. User inputs are sanitized before being interpolated into the email body, preventing attackers from injecting arbitrary HTML or scripts into administrator notifications.

---

## Modern Hardening (February 2026)

### 🚀 Astro Actions

- **Built-in Security**: Replaced legacy API routes with Astro Actions, which provide automatic CSRF protection and type-safe schema validation (Zod).
- **Reduced Surface Area**: Eliminated several public JSON endpoints in favor of internal actions.

### 🛡️ Middleware Architecture

- **Centralized Guarding**: `middleware.ts` now acts as a global security layer, enforcing HSTS, CSP, and authentication BEFORE any page rendering begins.
- **Hardened Headers**:
  - `Content-Security-Policy`: Strict script and style source control. `frame-src` allows only `'self'` (Partytown sandbox) and `https://vercel.live`.
  - `Strict-Transport-Security`: Enforced HTTPS.

---

## Client Portal Authentication (September 2026)

A separate, per-client file portal (`/client/*`, `/clients/[slug]/*`) exists alongside the admin panel, with its own auth stack:

### 🔑 Password Storage

- **PBKDF2**: 100,000 iterations, SHA-256, 256-bit derived key, 16-byte random salt per password (`src/lib/clientAuth.ts` `hashPassword`)
- **Constant-time comparison** on verify (`verifyPassword`) to prevent timing attacks

### ✉️ Onboarding & Password Reset

- Single-use setup/reset tokens: 32 bytes of `crypto.getRandomValues` entropy, URL-safe base64 (`generateSetupToken`)
- Only the **SHA-256 hash** of the token is stored on the `Clients` row (`setupTokenHash`, `setupTokenExpiresAt`); the raw token only ever appears in the emailed link
- 7-day expiry (`SETUP_TOKEN_TTL_DAYS`, `src/lib/clientOnboarding.ts`)
- Initial invite, admin "resend invite," and client-initiated "forgot password" all issue tokens through the same `issueSetupLink` helper and redeem through one single-use `/client/set-password` endpoint

### 🍪 Sessions

- DB-backed (`ClientSessions` table), **2-hour expiry**, same duration constant `CLIENT_SESSION_DURATION_MS` used for cookie `maxAge` (`src/lib/clientSession.ts`)
- Cookies: `httpOnly`, `secure` in production, `sameSite: 'strict'` — strict SameSite gives CSRF protection without a separate token
- **Device fingerprinting**: hash of User-Agent + IP; a session used from a different fingerprint is deleted and the request rejected (`requireClientSession`)
- **Per-client page isolation**: `requireClientAccess` additionally checks the session's `clientSlug` matches the `[slug]` in the URL, so client A cannot reach client B's pages even with a valid session
- Expired sessions are swept by `cleanExpiredClientSessions`

### 📎 Private File Delivery

- Client files live in **Vercel Blob** as private objects; the app only ever hands out short-lived **signed download URLs**, never a public blob URL

### 🔍 Search Engines

- The sitemap leaves out `/admin`, `/client` and `/clients` (`isPublicPage` in `src/lib/seo.ts`), so client names in page URLs are not published. Before v4.6.9 the filter never matched, and the sitemap listed those pages.
- Every page in those sections, including the login pages, sends `noindex` (`Head.astro`), so a search engine that finds one through a link does not index it.

**Rate limiting:** login on `/api/client/auth.json` allows 5 failed attempts per 15 minutes (`src/lib/rateLimit.ts`). **Known gap:** none yet on `/api/client/forgot-password.json` — see item 1b in [`docs/SECURITY-HARDENING-PLAN.md`](./docs/SECURITY-HARDENING-PLAN.md).

---

## CI Secrets

- `VERCEL_AUTOMATION_BYPASS_SECRET` lets the Lighthouse workflow reach protected previews. `config/lighthouse-auth.cjs` sends it only to the preview origin, with a request for a static asset, in exchange for a cookie. It blocks any redirect to another origin and refuses plain HTTP. `config/lighthouserc.cjs` accepts only `https://*.vercel.app` preview URLs. Never pass the secret in an audited URL or in Lighthouse `extraHeaders`. Rotate it in Vercel (Deployment Protection) and update the GitHub secret.
- The Lighthouse workflow runs on `repository_dispatch`, so GitHub takes the workflow and its files from the default branch. Do not switch it to `deployment_status` or check out the deployed commit: either lets that commit read the secret. Anyone with write access to the repository can still read repository secrets from a workflow of their own.
- Third-party actions in `.github/workflows/lighthouse.yml` are pinned to commit SHAs.

---

## Coding Agent Permissions

`.claude/settings.json` denies force pushes, `--no-verify`, and pushes that overwrite or delete remote branches (`+ref`, `-uf`, `--mirror`, `--prune`, `--delete`, `-d`, `:branch`). `gh pr merge` is in `ask`. `tools/pr-automerge.sh` (`npm run pr:automerge -- <number>`, allowed by `npm run *`) accepts only a PR number and runs `gh pr merge <number> --auto --squash`, so it cannot pass `--admin` or merge before the checks pass. There is no `allow` rule for `git push`: other pushes run without a prompt in auto mode, and ask in the default mode. Bundles that put `-f` or `-d` after at most two of the short flags `u`, `v`, `q`, `n`, `4` and `6`, in any order and with repeats (`-vf`, `-qud`, `-vvf`), are denied too. The rules match command text, so another spelling such as `git -C <dir> push`, a quoted `'+ref'`, or a longer bundle (`-vuqf`) is not matched. The server-side protection is the `master` ruleset, which does not cover other branches.

---

## Adversarial Review Isolation

`tools/adv-review.sh` runs reviewers in detached worktrees that take agent instructions from the base commit and load no hooks. The shell code it runs on the host (`scripts/setup-worktree.sh`, `.agents/review-config.sh`) also comes from the base commit, so a reviewed branch cannot run its own code, even when it is checked out. The review only loads Node: it never runs `npm ci` or `npm install` on the host. When the base commit's `setup-worktree.sh` predates `--node-only`, the review loads Node with the copy next to the running `adv-review.sh`, never with the reviewed branch's copy. Each worktree gets a disposable copy of `local.db`, and shell `TURSO_*` variables are unset. `.agents/review-config.sh` runs verification against an in-memory database. This is not a hard boundary: reviewers run `agy` with `--dangerously-skip-permissions`, and the rule against reading other env files is an instruction. Audit only your own branches.

---

## Dependency Security

- **Install screening:** the global Socket.dev npm wrapper checks packages on interactive installs; `ignore-scripts=true` in `~/.npmrc` blocks lifecycle scripts. Both are per-machine setup (see `CLAUDE.md`).
- **Astro 7.5.0 (v4.6.10):** brings the 7.4.14 hardening. Action names must use the percent-encoding of Astro's client, so middleware sees the Action that runs, and template expressions escape non-string values that stringify to text. `socket npm` failed on this upgrade (its `/v0/batch` API returned 404), so the three direct packages and their trees were checked with `socket package score` instead: no high or critical alerts.
- **Pinned transitive packages (v4.6.11):** `overrides` in `package.json` force `cross-spawn` ^7.1.2 and `tar` ^8.0.2. `@mapbox/node-pre-gyp` asks for `tar` ^7.4.0; it only reaches `tar` in its install, package and testpackage commands, which `@vercel/nft` does not call. Remove both overrides once the upstream packages ship patched ranges. Do not run `npm audit fix`: it downgrades `textlint` into a vulnerable range. 23 moderate advisories remain (dev tooling and major-version fixes).
- **Open advisory (`domutils`, v4.6.13):** `npm audit` and Socket report high severity denial-of-service advisories on deeply nested documents (for example [GHSA-f3vc-4w2g-4762](https://github.com/advisories/GHSA-f3vc-4w2g-4762)) in `domutils` 3.2.2 and 4.0.2. This replaces the "no high" state of v4.6.11. Not fixed here.
- **Open advisory:** [GHSA-wx4j-mvgx-mqwp](https://github.com/advisories/GHSA-wx4j-mvgx-mqwp) (medium, SVG escaping) in `satori`, through `@vercel/og` 0.8.6. `/api/og.png` takes `title` and `desc` from the query string but returns PNG, not SVG. The upgrade is blocked: see ISSUE-34 in [`docs/ISSUES.md`](./docs/ISSUES.md).

---

## Enhanced Admin Authentication System

This portfolio implements a robust, multi-layered authentication system for admin functionality with the following security features:

### 🔐 Database-Backed Session Management

- **Persistent Sessions**: Sessions are stored in the database instead of memory, preventing loss on server restarts
- **Session Expiration**: Sessions automatically expire after 2 hours instead of 24 hours
- **Automatic Cleanup**: Expired sessions are automatically removed from the database

### 🖥️ Device Fingerprinting

- **Device Tracking**: Each session is tied to a unique device fingerprint based on User-Agent and IP address
- **Session Hijacking Prevention**: If a token is used from a different device, the session is invalidated
- **Multi-Device Limitation**: Maximum of 2 active sessions per device fingerprint

### 🕒 Enhanced Session Validation

- **Server-Side Verification**: All admin actions verify the session on the server
- **Real-Time Validation**: Sessions are validated every 2 minutes on the client-side
- **Activity Tracking**: Last activity is updated on each authenticated request

### 🚪 Secure Logout

- **Server-Side Invalidation**: Logout removes the session from the database
- **Cross-Tab Sync**: Logout in one tab affects all tabs
- **Complete Cleanup**: All authentication data is cleared from localStorage

## Security Improvements Over Previous System

### Before (Vulnerable)

- ❌ In-memory session storage (lost on restart)
- ❌ 24-hour session duration
- ❌ Client-side only validation
- ❌ No device verification
- ❌ No session invalidation across devices

### After (Secure)

- ✅ Database-backed session persistence
- ✅ 2-hour session duration with automatic renewal
- ✅ Server-side session validation
- ✅ Device fingerprinting for additional security
- ✅ Automatic session cleanup and invalidation

## API Endpoints

### POST /api/auth.json

**Login:**

```json
{
	"secretKey": "your-secret-key"
}
```

**Logout:**

```json
{
	"action": "logout"
}
```

### GET /api/auth.json

**Session Validation:**
Returns current authentication status and updates session activity.

## Database Schema

### AdminSessions Table

- `id`: Session identifier (Primary Key)
- `token`: Bearer token for API authentication
- `deviceFingerprint`: Unique device identifier
- `userAgent`: Client User-Agent string
- `ip`: Client IP address
- `createdAt`: Session creation timestamp
- `expiresAt`: Session expiration timestamp
- `lastActivity`: Last activity timestamp

## Client-Side Security Features

### Automatic Session Validation

- Validates session on page load
- Periodic validation every 2 minutes
- Redirects to login on validation failure

### Enhanced Error Handling

- Graceful handling of expired sessions
- Clear error messages for authentication failures
- Automatic cleanup of invalid localStorage data

### Device Tracking

- Stores device fingerprint in localStorage
- Validates device fingerprint on each session check
- Invalidates session if device doesn't match

## Security Best Practices

1. **Secret Key**: Use a strong, unique API_SECRET_KEY environment variable
2. **HTTPS**: Always use HTTPS in production for secure cookie transmission
3. **Regular Cleanup**: Expired sessions are automatically cleaned up
4. **Session Monitoring**: Monitor AdminSessions table for suspicious activity
5. **Rate Limiting**: Admin and client logins are throttled; `forgot-password` is not yet — see [`docs/SECURITY-HARDENING-PLAN.md`](./docs/SECURITY-HARDENING-PLAN.md) item 1b

## Environment Variables

```env
API_SECRET_KEY=your-strong-secret-key-here
NODE_ENV=production  # Ensures secure cookies in production
```

## Troubleshooting

### Session Issues

- Clear localStorage if experiencing authentication issues
- Check browser console for detailed error messages
- Verify API_SECRET_KEY is set correctly

### Database Issues

- Ensure AdminSessions table exists in database
- Check database connectivity for session operations
- Monitor database for session cleanup operations

This enhanced security system provides enterprise-level authentication suitable for production deployment while maintaining usability across devices.
