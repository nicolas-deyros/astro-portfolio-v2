// Lighthouse CI, run against Vercel previews by .github/workflows/lighthouse.yml
// The default aggregation is the best run, which hides a mostly slow page.
const minimum = ['warn', { minScore: 0.9, aggregationMethod: 'median' }]

// The auth script sends the bypass secret to this host, so check it first.
const preview = process.env.PREVIEW_URL ?? ''
const parsed = URL.canParse(preview) ? new URL(preview) : undefined
if (
	parsed?.protocol !== 'https:' ||
	parsed.port ||
	parsed.username ||
	parsed.password ||
	// RFC 1123: labels up to 63 characters, hostnames up to 253
	parsed.hostname.length > 253 ||
	!/^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+vercel\.app$/.test(parsed.hostname)
) {
	throw new Error(
		`PREVIEW_URL must be an https://*.vercel.app deployment, got ${JSON.stringify(preview)}`,
	)
}
const pages = [
	'/',
	'/blog',
	'/blog/vibe-coding-productivity',
	'/contact',
	'/links',
]

module.exports = {
	ci: {
		collect: {
			url: pages.map(path => new URL(path, parsed.origin).href),
			numberOfRuns: 3,
			puppeteerScript: './config/lighthouse-auth.cjs',
			// Chrome preinstalled on GitHub's Ubuntu runners.
			chromePath: process.env.CHROME_PATH || '/usr/bin/google-chrome',
			puppeteerLaunchOptions: { args: ['--no-sandbox'] },
			settings: {
				// Vercel previews always send `x-robots-tag: noindex`.
				skipAudits: ['is-crawlable'],
				// The preview toolbar does not ship to production.
				blockedUrlPatterns: ['*://vercel.live/*'],
			},
		},
		assert: {
			assertions: {
				'categories:performance': minimum,
				'categories:accessibility': minimum,
				'categories:best-practices': minimum,
				'categories:seo': minimum,
			},
		},
	},
}
