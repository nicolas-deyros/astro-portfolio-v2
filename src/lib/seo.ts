// Logged-in areas: their URLs and client names stay out of search engines
const PRIVATE_SECTIONS = ['/admin', '/client', '/clients']

// The sitemap lists every page with a trailing slash, so the canonical URL has one too.
// Rebuilt from path segments: no query, hash or empty segments, and never another origin.
export function canonicalUrl(pathname: string, site: URL | string): string {
	const segments = pathname.split(/[?#]/, 1)[0].split(/[/\\]/).filter(Boolean)
	const path = segments.length ? `/${segments.join('/')}/` : '/'
	return new URL(path, site).href
}

export function isPublicPage(url: string): boolean {
	const { pathname } = new URL(url)
	return !PRIVATE_SECTIONS.some(
		section => pathname === section || pathname.startsWith(`${section}/`),
	)
}
