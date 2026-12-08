import { spawnSync } from 'child_process'
import {
	copyFileSync,
	existsSync,
	mkdirSync,
	mkdtempSync,
	rmSync,
	writeFileSync,
} from 'fs'
import { tmpdir } from 'os'
import { join, resolve } from 'path'
import { afterEach, describe, expect, it } from 'vitest'

const ROOT = resolve('.')
const FENCE = '`'.repeat(3)
const temps: string[] = []

function bash(script: string, cwd: string, input = '') {
	const result = spawnSync('bash', ['-c', script], {
		cwd,
		input,
		encoding: 'utf8',
		env: { ...process.env, ADV_REVIEW_HEADLESS: '' },
	})
	return { code: result.status, out: result.stdout + result.stderr }
}

// A throwaway git repo holding copies of the harness scripts
function repo(files: string[]) {
	const dir = mkdtempSync(join(tmpdir(), 'harness-'))
	temps.push(dir)
	bash(
		'git init -q -b master . && git config user.email t@e && git config user.name t && git config core.hooksPath /dev/null',
		dir,
	)
	for (const file of files) {
		mkdirSync(join(dir, file, '..'), { recursive: true })
		copyFileSync(join(ROOT, file), join(dir, file))
	}
	return dir
}

function write(dir: string, file: string, content: string) {
	mkdirSync(join(dir, file, '..'), { recursive: true })
	writeFileSync(join(dir, file), content)
}

afterEach(() => {
	for (const dir of temps.splice(0))
		rmSync(dir, { recursive: true, force: true })
})

describe('adv-review-pending.sh', () => {
	const TABLE = '| ID | Finding | Status |\n| - | - | - |\n'

	function pending(verdict: string) {
		const dir = repo(['tools/adv-review-pending.sh'])
		write(dir, '.claude/adversarial-review/run-1/verdict.md', verdict)
		return bash('./tools/adv-review-pending.sh', dir).out
	}

	it.each([
		[
			'an inline code span at line start',
			`${FENCE}foo${FENCE} is inline.\n\n${TABLE}| 1 | bug | Accepted |\n`,
		],
		[
			'an escaped backslash before the last pipe',
			'| ID | Status | Finding |\n| - | - | - |\n| 1 | Accepted | path C:\\\\|\n',
		],
		['an escaped pipe inside a cell', TABLE + '| 1 | a \\| b | Accepted |\n'],
	])('counts an Accepted row after %s', (_, verdict) => {
		expect(pending(verdict)).toContain('run-1: 1 Accepted')
	})

	// GitHub renders C:\\| as cell text, so this row has no Status cell
	it('reads a pipe after an escaped backslash as cell text, like GitHub', () => {
		expect(pending(TABLE + '| 1 | path C:\\\\| Accepted |\n')).toContain(
			'No pending adversarial review verdicts.',
		)
	})

	it('ignores tables inside a fenced code block', () => {
		expect(
			pending(`${FENCE}md\n${TABLE}| 1 | bug | Accepted |\n${FENCE}\n`),
		).toContain('No pending adversarial review verdicts.')
	})

	it('ignores tables inside a fenced code block in a list item', () => {
		const fence = '     ' + '`'.repeat(4)
		expect(
			pending(
				`1. Repro:\n${fence}markdown\n     ${TABLE.replaceAll('\n', '\n     ')}| 1 | bug | Accepted |\n${fence}\n`,
			),
		).toContain('No pending adversarial review verdicts.')
	})

	it('resolves a run directory even when a local directory has the same name', () => {
		const dir = repo(['tools/adv-review-pending.sh'])
		write(dir, '.claude/adversarial-review/run-1/verdict.md', 'x')
		write(dir, 'run-1/verdict.md', 'x')
		const { code } = bash('./tools/adv-review-pending.sh --resolve run-1', dir)
		expect(code).toBe(0)
		expect(
			existsSync(join(dir, '.claude/adversarial-review/run-1/.resolved')),
		).toBe(true)
		expect(existsSync(join(dir, 'run-1/.resolved'))).toBe(false)
	})
})

describe('verify-repo.sh --hook-stop', () => {
	function stop(transcript: string, transcriptPath: string) {
		const dir = repo(['tools/verify-repo.sh'])
		write(dir, '.agents/review-config.sh', 'HARNESS_TEST_CMD="true"\n')
		bash('git add -A && git commit -qm init && echo dirty > dirty.txt', dir)
		write(dir, transcriptPath, transcript + '\n')
		const payload = JSON.stringify({
			terminationReason: 'NO_TOOL_CALL',
			transcriptPath,
		})
		return JSON.parse(
			bash('./tools/verify-repo.sh --hook-stop', dir, payload).out,
		)
	}

	it('does not take the pending-verdict notice as proof of a run', () => {
		const notice = JSON.stringify({
			msg: '[Adversarial Review] Hay 1 veredicto(s) pendiente(s). Fase 4 (test rojo -> fix -> ./tools/verify-repo.sh verde)',
		})
		expect(stop(notice, 'transcript.jsonl').decision).toBe('continue')
	})

	it('reads a relative transcript path that contains =', () => {
		const run = JSON.stringify({ msg: 'ran ./tools/verify-repo.sh' })
		expect(stop(run, 'run=1.jsonl').decision).toBe('allow')
	})
})

describe('adv-review.sh', () => {
	it('loads Node when the base commit predates --node-only', () => {
		const dir = repo(['tools/adv-review.sh'])
		write(dir, 'package.json', '{"name":"x"}\n')
		// A setup script from before --node-only existed
		write(
			dir,
			'scripts/setup-worktree.sh',
			'for a in "$@"; do case "$a" in --quiet) ;; *) echo "Error: Unknown option $a" >&2; return 1;; esac; done\n',
		)
		write(dir, 'bin/agy', '#!/bin/sh\necho ok\n')
		bash(
			'chmod +x bin/agy && git add -A && git commit -qm base && git checkout -qb feat && echo y > y.txt && git add y.txt && git commit -qm feat',
			dir,
		)
		copyFileSync(
			join(ROOT, 'scripts/setup-worktree.sh'),
			join(dir, 'scripts/setup-worktree.sh'),
		)
		const { code, out } = bash(
			'PATH="$PWD/bin:$PATH" ./tools/adv-review.sh feat master',
			dir,
		)
		expect(out).not.toContain('Unknown option')
		expect(code).toBe(0)
	}, 60_000)
})

describe('pr-automerge.sh', () => {
	// A fake gh on PATH that records its arguments
	function automerge(args: string) {
		const dir = repo(['tools/pr-automerge.sh'])
		write(dir, 'bin/gh', '#!/usr/bin/env bash\necho "gh $*"\n')
		bash('chmod +x bin/gh', dir)
		return bash(`PATH="$PWD/bin:$PATH" bash tools/pr-automerge.sh ${args}`, dir)
	}

	it('enables squash auto-merge on the given PR', () => {
		expect(automerge('128')).toEqual({
			code: 0,
			out: 'gh pr merge 128 --auto --squash\n',
		})
	})

	it.each(['', '128 --admin', '--admin', '128abc', '0', '1 2', "'128;id'"])(
		'refuses %j and never calls gh',
		args => {
			const { code, out } = automerge(args)
			expect(code).toBe(2)
			expect(out).not.toContain('gh pr merge')
		},
	)
})
