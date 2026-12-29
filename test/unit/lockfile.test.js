import { readFileSync } from 'fs'
import semver from 'semver'
import { describe, expect, it } from 'vitest'

const { packages } = JSON.parse(readFileSync('package-lock.json', 'utf8'))

// An `overrides` entry can hold a package below what Astro asks for, and npm
// installs it without complaint.
describe('lockfile', () => {
	it.each(Object.entries(packages['node_modules/astro'].dependencies))(
		'resolves %s inside the range astro declares (%s)',
		(name, range) => {
			const resolved =
				packages[`node_modules/astro/node_modules/${name}`] ??
				packages[`node_modules/${name}`]
			// "npm:" aliases carry the range after the last @
			const wanted = range.startsWith('npm:') ? range.split('@').pop() : range
			expect(semver.satisfies(resolved.version, wanted)).toBe(true)
		},
	)
})
