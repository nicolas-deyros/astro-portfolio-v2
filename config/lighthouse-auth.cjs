/**
 * Lighthouse CI puppeteer script: gets Vercel's protection-bypass cookie for a
 * preview deployment. Do not use Lighthouse `extraHeaders` instead: it would
 * send the secret to every third-party host the page loads.
 */
module.exports = async (browser, { url }) => {
	const secret = process.env.VERCEL_AUTOMATION_BYPASS_SECRET?.trim()
	if (!secret) throw new Error('VERCEL_AUTOMATION_BYPASS_SECRET is not set')

	const asset = new URL('/favicon.ico', url)
	if (asset.protocol !== 'https:') {
		throw new Error(
			`Refusing to send the bypass secret over ${asset.protocol} to ${asset.host}`,
		)
	}

	const page = await browser.newPage()
	try {
		// LHCI reuses the browser: a cached favicon would answer 304 for the next URL.
		await page.setCacheEnabled(false)
		// Extra headers would follow a redirect to another host, so add them per
		// request and stop anything that leaves the preview.
		await page.setRequestInterception(true)
		let blocked
		// Nothing awaits this listener; a failed request makes goto fail instead.
		const ignore = () => {}
		page.on('request', request => {
			const target = new URL(request.url())
			if (target.origin !== asset.origin) {
				blocked = target
				return request.abort().catch(ignore)
			}
			const headers = {
				...request.headers(),
				'x-vercel-protection-bypass': secret,
				'x-vercel-set-bypass-cookie': 'true',
			}
			return request.continue({ headers }).catch(ignore)
		})

		const response = await page.goto(asset.href).catch(error => {
			if (!blocked) throw error
		})
		// A rejected secret redirects to the Vercel login page.
		if (blocked || !response?.ok()) {
			let reason = 'got no response'
			if (response) reason = `got status ${response.status()}`
			if (blocked) reason = `redirected to ${blocked.origin}${blocked.pathname}`
			throw new Error(
				`Vercel protection bypass failed for ${asset.origin}: ${reason}`,
			)
		}
	} finally {
		await page.close()
	}
}
