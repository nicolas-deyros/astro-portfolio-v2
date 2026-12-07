// Logged-in areas: their URLs and client names stay out of search engines
const PRIVATE_SECTIONS = ['/admin', '/client', '/clients']

// The sitemap lists every page with a trailing slash, so the canonical URL has one too
export function canonicalUrl(pathname: string, site: URL | string): string {
	return new URL(pathname.endsWith('/') ? pathname : `${pathname}/`, site).href
}

export function isPublicPage(url: string): boolean {
	const { pathname } = new URL(url)
	return !PRIVATE_SECTIONS.some(
		section => pathname === section || pathname.startsWith(`${section}/`),
	)
}
