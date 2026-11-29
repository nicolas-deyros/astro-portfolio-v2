import { readFileSync } from 'fs'
import { describe, expect, it } from 'vitest'

const { deny, ask } = JSON.parse(readFileSync('.claude/settings.json', 'utf8'))
	.permissions as { deny: string[]; ask: string[] }

// Claude Code's documented Bash matching: `*` is any text, and a lone trailing
// ` *` also matches the bare command.
function matches(rule: string, command: string) {
	const pattern = /^Bash\((.*)\)$/.exec(rule)?.[1]
	if (!pattern) return false
	let source = pattern
		.split('*')
		.map(part => part.replace(/[.+?^${}()|[\]\\]/g, '\\$&'))
		.join('.*')
	if (pattern.indexOf('*') === pattern.length - 1) {
		source = source.replace(/ \.\*$/, '( .*)?')
	}
	return new RegExp(`^${source}$`).test(command)
}

describe('Claude Code push rules', () => {
	it.each([
		'git push --force origin feat',
		'git push origin feat -f',
		'git push origin +HEAD:feat',
		'git push -uf origin HEAD:feat',
		'git push origin -uf HEAD:feat',
		'git push --mirror origin',
		'git push origin --mirror',
		'git push --prune origin refs/heads/*:refs/heads/*',
		'git push origin --prune refs/heads/*:refs/heads/*',
		'git push --delete origin feat',
		'git push origin --delete feat',
		'git push -d origin feat',
		'git push origin -d feat',
		'git push origin feat -d',
		'git push origin :feat',
	])('denies %s', command => {
		expect(deny.some(rule => matches(rule, command))).toBe(true)
	})

	it.each([
		'git push',
		'git push origin HEAD',
		'git push -u origin chore/some-branch',
		'git push origin HEAD:feat',
		'git push --dry-run origin HEAD:feat',
		'git push origin fix/add-d-flag',
	])('neither denies nor asks for %s', command => {
		expect([...deny, ...ask].filter(rule => matches(rule, command))).toEqual([])
	})

	it('has the same git push rules for PowerShell', () => {
		const pushRules = (tool: string) =>
			deny
				.filter(rule => rule.startsWith(`${tool}(git push`))
				.map(rule => rule.slice(tool.length))

		expect(pushRules('PowerShell')).toEqual(pushRules('Bash'))
	})
})
