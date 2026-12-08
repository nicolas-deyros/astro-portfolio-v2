import { describe, expect, it } from 'vitest'

import { canonicalUrl, isPublicPage } from '../../src/lib/seo'

const SITE = 'https://www.nicolasdeyros.dev/'

describe('canonicalUrl', () => {
	it.each([
		['/', 'https://www.nicolasdeyros.dev/'],
		['/contact', 'https://www.nicolasdeyros.dev/contact/'],
		['/contact/', 'https://www.nicolasdeyros.dev/contact/'],
		[
			'/blog/vibe-coding-productivity',
			'https://www.nicolasdeyros.dev/blog/vibe-coding-productivity/',
		],
		['/links/1', 'https://www.nicolasdeyros.dev/links/1/'],
	])('gives one URL for %s', (pathname, expected) => {
		expect(canonicalUrl(pathname, SITE)).toBe(expected)
	})

	it.each([
		['/links?utm=x', 'https://www.nicolasdeyros.dev/links/'],
		['/links#top', 'https://www.nicolasdeyros.dev/links/'],
		['/contact//', 'https://www.nicolasdeyros.dev/contact/'],
	])('drops the query, hash and extra slashes of %s', (input, expected) => {
		expect(canonicalUrl(input, SITE)).toBe(expected)
	})

	it.each([
		'//evil.com/contact',
		'/\\evil.com',
		'https://evil.com/x',
		'//:invalid',
	])('stays on the site for %s', input => {
		expect(new URL(canonicalUrl(input, SITE)).origin).toBe(
			'https://www.nicolasdeyros.dev',
		)
	})
})

describe('isPublicPage', () => {
	it.each([
		'https://www.nicolasdeyros.dev/admin',
		'https://www.nicolasdeyros.dev/admin/',
		'https://www.nicolasdeyros.dev/admin/crm/',
		'https://www.nicolasdeyros.dev/client/',
		'https://www.nicolasdeyros.dev/client/login/',
		'https://www.nicolasdeyros.dev/clients/the-content-land/guia-apis/',
	])('keeps %s out of the sitemap', url => {
		expect(isPublicPage(url)).toBe(false)
	})

	it.each([
		'https://www.nicolasdeyros.dev/',
		'https://www.nicolasdeyros.dev/blog/',
		'https://www.nicolasdeyros.dev/contact/',
		'https://www.nicolasdeyros.dev/links/',
		'https://www.nicolasdeyros.dev/blog/tags/clients/',
		'https://www.nicolasdeyros.dev/administrative-tips/',
	])('lists %s', url => {
		expect(isPublicPage(url)).toBe(true)
	})
})
