import assert from 'node:assert/strict'
import { existsSync, readFileSync, readdirSync } from 'node:fs'
import { test } from 'node:test'

const root = new URL('../', import.meta.url)
const read = path => readFileSync(path, 'utf8')
const names = ['help', 'init', 'parallel-review', 'spec-deliver']
const procedure = name => new URL(`procedures/${name}.md`, root)
const links = (body, from) => [...body.matchAll(/\]\(([^\s)]+\.md)\)/g)]
  .map(([, path]) => new URL(path, from))
const manifests = Object.fromEntries(['claude', 'codex'].map(host => [
  host, JSON.parse(read(new URL(`.${host}-plugin/plugin.json`, root))),
]))

test('the two plugin manifests ship the same version', () => {
  assert.equal(manifests.claude.version, manifests.codex.version)
})

for (const host of ['claude', 'codex']) {
  test(`${host} selects exactly its own four entries with a shared procedure for each`, () => {
    const manifest = manifests[host]
    assert.equal(manifest.name, 'spec-deliver')
    assert.equal(manifest.skills, `./hosts/${host}/skills/`)
    assert.equal(existsSync(new URL('skills/', root)), false, 'avoid scanning a second default skills directory')

    const entries = new URL(manifest.skills, root)
    const binding = new URL(`hosts/${host}/runtime.md`, root)
    assert.deepEqual(readdirSync(entries).sort(), names)
    for (const name of names) {
      const entry = new URL(`${name}/SKILL.md`, entries)
      const body = read(entry)
      assert.match(body, new RegExp(`^name: ${name}$`, 'm'))
      assert.deepEqual(links(body, entry).map(link => link.href), [binding.href, procedure(name).href])
      assert(existsSync(binding))
      assert(existsSync(procedure(name)))
    }
  })
}

test('shared procedures link to resources without loading an entry from another runtime', () => {
  const directory = new URL('procedures/', root)
  for (const file of readdirSync(directory)) {
    const path = new URL(file, directory)
    const body = read(path)
    assert.doesNotMatch(body, /\$ARGUMENTS|\$\{CLAUDE_PLUGIN_ROOT\}|AskUserQuestion|call the Workflow tool/)
    for (const link of links(body, path)) {
      assert(!link.href.startsWith(new URL('hosts/', root).href), `${file} links to a host entry or binding`)
      assert(existsSync(link), `${file} has a broken link to ${link.pathname}`)
    }
  }
})
