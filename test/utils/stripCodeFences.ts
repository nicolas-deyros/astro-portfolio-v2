const OPENING = /^ {0,3}(`{3,}|~{3,})(.*)$/
const CLOSING = /^ {0,3}(`{3,}|~{3,})[ \t]*$/

// Removes fenced code blocks (CommonMark 4.5), so `# comment` lines in them are not read as headings
export function stripCodeFences(content: string): string {
	let fence: string | null = null
	return content
		.split('\n')
		.filter(line => {
			if (fence === null) {
				const open = OPENING.exec(line)
				// A backtick fence's info string cannot hold a backtick: that line is an inline code span
				if (!open || (open[1][0] === '`' && open[2].includes('`'))) return true
				fence = open[1]
				return false
			}
			const close = CLOSING.exec(line)
			if (
				close &&
				close[1][0] === fence[0] &&
				close[1].length >= fence.length
			) {
				fence = null
			}
			return false
		})
		.join('\n')
}
