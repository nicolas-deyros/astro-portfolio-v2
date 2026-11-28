import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'

const send = vi.hoisted(() => vi.fn())

vi.mock('resend', () => ({
	Resend: class {
		emails = { send }
	},
}))

import { sendContactEmails } from '@/lib/email'

describe('contact email', () => {
	beforeEach(() => {
		send.mockResolvedValue({ data: { id: 'email-1' }, error: null })
		vi.stubEnv('RESEND_API_KEY', 'test-key')
		vi.stubEnv('ADMIN_EMAIL', 'admin@example.com')
	})
	afterEach(() => {
		send.mockReset()
		vi.unstubAllEnvs()
	})

	it('sends the visitor the React template rendered as a full HTML document', async () => {
		await sendContactEmails({
			name: 'Ada',
			email: 'ada@example.com',
			message: 'I would like to talk',
		})

		const [{ to, html }] = send.mock.calls[0]
		expect(to).toBe('ada@example.com')
		expect(html).toMatch(/^<!DOCTYPE html/)
		expect(html).toContain('Ada')
		expect(html).toContain('I would like to talk')
	})

	it('escapes markup typed by the visitor', async () => {
		await sendContactEmails({
			name: 'Ada',
			email: 'ada@example.com',
			message: '<img src=x onerror=alert(1)>',
		})

		const [{ html }] = send.mock.calls[0]
		expect(html).not.toContain('<img')
		expect(html).toContain('&lt;img src=x onerror=alert(1)&gt;')
	})

	it('falls back to a placeholder when there is no message', async () => {
		await sendContactEmails({ name: 'Ada', email: 'ada@example.com' })

		expect(send.mock.calls[0][0].html).toContain('No message provided')
	})
})
