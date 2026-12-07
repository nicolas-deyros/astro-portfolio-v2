import { execFileSync } from 'child_process'
import { readFileSync } from 'fs'
import { createRequire } from 'module'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'

const require = createRequire(import.meta.url)
const authenticate = require('../../config/lighthouse-auth.cjs')

const PREVIEW = 'https://preview.example.vercel.app'
const FAVICON = `${PREVIEW}/favicon.ico`
const BYPASS_HEADERS = {
	'x-vercel-protection-bypass': 'test-token',
	'x-vercel-set-bypass-cookie': 'true',
}

function loadConfig(previewUrl: string) {
	vi.stubEnv('PREVIEW_URL', previewUrl)
	// The config validates PREVIEW_URL when it loads, so load it afresh.
	Reflect.deleteProperty(
		require.cache,
		require.resolve('../../config/lighthouserc.cjs'),
	)
	return require('../../config/lighthouserc.cjs').ci
}

function fakeRequest(url: string) {
	return {
		url: () => url,
		headers: () => ({ accept: '*/*' }),
		continue: vi.fn().mockResolvedValue(undefined),
		abort: vi.fn().mockResolvedValue(undefined),
	}
}

// `hops` are the requests Chrome makes for one goto: the first URL and each redirect.
function fakeBrowser(hops: string[] = [FAVICON], status: number | null = 200) {
	const requests: ReturnType<typeof fakeRequest>[] = []
	let intercept: (request: ReturnType<typeof fakeRequest>) => unknown
	const page = {
		setCacheEnabled: vi.fn(),
		setRequestInterception: vi.fn(),
		on: vi.fn((_, handler) => {
			intercept = handler
		}),
		goto: vi.fn(async () => {
			for (const url of hops) {
				const request = fakeRequest(url)
				requests.push(request)
				await intercept(request)
				if (request.abort.mock.calls.length) {
					throw new Error(`net::ERR_FAILED at ${FAVICON}`)
				}
			}
			if (status === null) return null
			return { ok: () => status < 300, status: () => status }
		}),
		close: vi.fn(),
	}
	const browser = { newPage: vi.fn().mockResolvedValue(page) }
	return { page, browser, requests }
}

describe('Lighthouse CI preview authentication', () => {
	beforeEach(() => vi.stubEnv('VERCEL_AUTOMATION_BYPASS_SECRET', 'test-token'))
	afterEach(() => vi.unstubAllEnvs())

	it('requests the cookie from a static asset, keeping the secret out of URLs', async () => {
		const { page, browser, requests } = fakeBrowser()

		await authenticate(browser, { url: `${PREVIEW}/blog` })

		// A cached favicon from an earlier URL would answer 304, which is not "ok".
		expect(page.setCacheEnabled).toHaveBeenCalledWith(false)
		expect(page.setRequestInterception).toHaveBeenCalledWith(true)
		expect(page.goto).toHaveBeenCalledWith(FAVICON)
		expect(requests[0].continue).toHaveBeenCalledWith({
			headers: { accept: '*/*', ...BYPASS_HEADERS },
		})
		expect(page.close).toHaveBeenCalled()
	})

	it('follows the same-origin redirect that sets the cookie', async () => {
		const { browser, requests } = fakeBrowser([FAVICON, FAVICON])

		await authenticate(browser, { url: PREVIEW })

		expect(requests[1].continue).toHaveBeenCalledWith({
			headers: { accept: '*/*', ...BYPASS_HEADERS },
		})
	})

	it('never sends a request, or the secret, to another origin', async () => {
		const { page, browser, requests } = fakeBrowser([
			FAVICON,
			'https://vercel.com/login?nonce=abc',
		])

		await expect(authenticate(browser, { url: PREVIEW })).rejects.toThrow(
			/Vercel protection bypass failed.*redirected to https:\/\/vercel\.com\/login$/,
		)
		expect(requests[1].abort).toHaveBeenCalled()
		expect(requests[1].continue).not.toHaveBeenCalled()
		expect(page.close).toHaveBeenCalled()
	})

	it('trims the secret', async () => {
		vi.stubEnv('VERCEL_AUTOMATION_BYPASS_SECRET', ' test-token\n')
		const { browser, requests } = fakeBrowser()

		await authenticate(browser, { url: PREVIEW })

		expect(requests[0].continue).toHaveBeenCalledWith({
			headers: { accept: '*/*', ...BYPASS_HEADERS },
		})
	})

	it.each(['', '  \n'])('fails when the secret is %j', async secret => {
		vi.stubEnv('VERCEL_AUTOMATION_BYPASS_SECRET', secret)
		const { browser } = fakeBrowser()

		await expect(authenticate(browser, { url: PREVIEW })).rejects.toThrow(
			'VERCEL_AUTOMATION_BYPASS_SECRET is not set',
		)
		expect(browser.newPage).not.toHaveBeenCalled()
	})

	it('refuses to send the secret over plain HTTP', async () => {
		const { browser } = fakeBrowser()

		await expect(
			authenticate(browser, { url: 'http://preview.example.vercel.app' }),
		).rejects.toThrow('Refusing to send the bypass secret over http:')
		expect(browser.newPage).not.toHaveBeenCalled()
	})

	it.each([
		[401, 'got status 401'],
		[null, 'got no response'],
	])('fails and closes the page on status %s', async (status, reason) => {
		const { page, browser } = fakeBrowser([FAVICON], status)

		await expect(authenticate(browser, { url: PREVIEW })).rejects.toThrow(
			`Vercel protection bypass failed for ${PREVIEW}: ${reason}`,
		)
		expect(page.close).toHaveBeenCalled()
	})
})

describe('Lighthouse CI request interception', () => {
	beforeEach(() => vi.stubEnv('VERCEL_AUTOMATION_BYPASS_SECRET', 'test-token'))
	afterEach(() => vi.unstubAllEnvs())

	// Puppeteer ignores the listener's result, so a rejection would crash Node.
	it.each([
		['continue', FAVICON],
		['abort', 'https://vercel.com/login'],
	] as const)('swallows a failed %s', async (method, url) => {
		const { page, browser } = fakeBrowser()
		await authenticate(browser, { url: PREVIEW })
		const listener = page.on.mock.calls[0][1]
		const request = fakeRequest(url)
		request[method].mockRejectedValue(new Error('Target closed'))

		await expect(Promise.resolve(listener(request))).resolves.toBeUndefined()
		expect(request[method]).toHaveBeenCalled()
	})
})

describe('Lighthouse CI configuration', () => {
	afterEach(() => vi.unstubAllEnvs())

	// LHCI defaults to the best run, which hides a page that is slow in most runs.
	it('warns when the median score is below 90 in any category', () => {
		const ci = loadConfig(PREVIEW)

		for (const category of [
			'performance',
			'accessibility',
			'best-practices',
			'seo',
		]) {
			expect(ci.assert.assertions[`categories:${category}`]).toEqual([
				'warn',
				{ minScore: 0.9, aggregationMethod: 'median' },
			])
		}
	})

	it('never sends extra headers with audited pages', () => {
		expect(loadConfig(PREVIEW).collect.settings.extraHeaders).toBeUndefined()
	})

	it.each([
		'https://a.vercel.app',
		'https://portfolio-git-fix-branch--team.vercel.app',
		`https://${'a'.repeat(63)}.vercel.app`,
		// 253 characters, the longest hostname DNS allows
		`https://${('a'.repeat(63) + '.').repeat(3)}${'a'.repeat(50)}.vercel.app`,
	])('accepts the preview URL %j', url => {
		expect(loadConfig(url).collect.url[0]).toBe(`${url}/`)
	})

	it.each([PREVIEW, `${PREVIEW}/`])('builds the audited URLs from %s', url => {
		expect(loadConfig(url).collect.url).toEqual([
			`${PREVIEW}/`,
			`${PREVIEW}/blog`,
			`${PREVIEW}/blog/vibe-coding-productivity`,
			`${PREVIEW}/contact`,
			`${PREVIEW}/links`,
		])
	})

	it.each([
		'',
		'http://preview.example.vercel.app',
		'https://vercel.com/team/project/abc',
		'https://preview.vercel.app.example.com',
		'https://.vercel.app',
		'https://..vercel.app',
		'https://-.vercel.app',
		'https://-preview.vercel.app',
		'https://preview-.vercel.app',
		'https://preview.-team.vercel.app',
		'https://preview.vercel.app:8443',
		'https://user:pass@preview.vercel.app',
		`https://${'a'.repeat(64)}.vercel.app`,
		`https://${('a'.repeat(63) + '.').repeat(4)}vercel.app`,
		// 254 characters
		`https://${('a'.repeat(63) + '.').repeat(3)}${'a'.repeat(51)}.vercel.app`,
	])('rejects the preview URL %j', url => {
		expect(() => loadConfig(url)).toThrow('PREVIEW_URL must be')
	})
})

describe('Lighthouse CI workflow', () => {
	const workflow = readFileSync('.github/workflows/lighthouse.yml', 'utf8')

	// `deployment_status` loads the workflow and its config from the deployed
	// commit, which would hand that commit the bypass secret.
	it('runs only from the default branch', () => {
		expect(workflow).toMatch(
			/^on:\r?\n {2}repository_dispatch:\r?\n {4}types: \[vercel\.deployment\.success\]/m,
		)
		expect(workflow).not.toMatch(
			/^\s*deployment_status:|^on: deployment_status/m,
		)
		expect(workflow).not.toMatch(/^\s*ref:/m)
	})

	it('audits previews only and reports on the deployed commit', () => {
		expect(workflow).toContain(
			"github.event.client_payload.environment == 'preview'",
		)
		expect(workflow).toContain('statuses: write')
		expect(workflow).toContain('/statuses/$SHA')
		expect(workflow).toContain('if: ${{ !cancelled() }}')
		expect(workflow).not.toContain('always()')
	})

	it.each([
		['a'.repeat(40), true],
		['', false],
		['../../dispatches', false],
	])('reports a status for the SHA %j: %s', (sha, reported) => {
		// The status script is the last block in the workflow.
		const script = workflow.split(/run: \|\r?\n/)[1].replace(/^ {10}/gm, '')

		const output = execFileSync(
			'bash',
			['-c', `gh() { echo called; }\n${script}`],
			{
				env: { PATH: process.env.PATH, SHA: sha },
				encoding: 'utf8',
			},
		)

		expect(output.includes('called')).toBe(reported)
	})
})
