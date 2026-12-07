import { describe, expect, it } from 'vitest'

import { stripCodeFences } from '../utils/stripCodeFences'

const T = '`'.repeat(3)
const T4 = '`'.repeat(4)

describe('stripCodeFences', () => {
	it.each([
		[
			'a backtick fence',
			T + 'sh\n# comment\n' + T + '\n## Real\n',
			'## Real\n',
		],
		['a tilde fence', '~~~\n# comment\n~~~\n## Real\n', '## Real\n'],
		[
			'a longer closing fence',
			T + '\n# comment\n' + T4 + '\n## Real\n',
			'## Real\n',
		],
		['an unclosed fence', '## Real\n' + T + '\n# comment\n', '## Real'],
		[
			'a tilde line inside a backtick fence',
			T + 'md\n~~~\n# comment\n' + T + '\n## Real\n',
			'## Real\n',
		],
	])('removes %s', (_, input, expected) => {
		expect(stripCodeFences(input)).toBe(expected)
	})

	it('keeps headings after an inline code span at line start', () => {
		const input = T + 'inline' + T + ' code span.\n\n## Section\n#### Skipped\n'
		expect(stripCodeFences(input)).toBe(input)
	})

	it('does not close a backtick fence with a mixed line', () => {
		const input =
			T + 'markdown\n' + T + '~~~\n#### Inside code block\n' + T + '\n'
		expect(stripCodeFences(input)).toBe('')
	})
})
