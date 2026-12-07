import { describe, expect, test } from 'vitest'

const BASE = 'http://localhost:4321'

async function headOf(path: string) {
	const response = await fetch(BASE + path, { redirect: 'manual' })
	expect(response.status).toBe(200)
	return response.text()
}

const attr = (html: string, pattern: RegExp) => html.match(pattern)?.[1]

describe('page head', () => {
	test('og:url is the canonical URL', async () => {
		const html = await headOf('/contact?utm=1')
		const canonical = attr(html, /<link rel="canonical" href="([^"]+)"/)
		expect(canonical).toMatch(/\/contact\/$/)
		expect(attr(html, /<meta property="og:url" content="([^"]+)"/)).toBe(
			canonical,
		)
	})

	test.each(['/admin/login', '/client/login', '/client/forgot-password'])(
		'%s is kept out of search engines',
		async path => {
			expect(await headOf(path)).toMatch(/<meta name="robots" content="noindex/)
		},
	)

	test('public pages can be indexed', async () => {
		expect(await headOf('/contact')).not.toMatch(
			/name="robots" content="noindex/,
		)
	})
})
