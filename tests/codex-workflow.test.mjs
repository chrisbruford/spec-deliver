import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import { test } from 'node:test'

const script = fileURLToPath(new URL('../scripts/codex-workflow.mjs', import.meta.url))
const run = state => spawnSync(process.execPath, [script], { input: JSON.stringify(state), encoding: 'utf8' })
const advance = state => {
  const runResult = run(state)
  assert.equal(runResult.status, 0, runResult.stderr)
  return JSON.parse(runResult.stdout)
}

test('Codex can advance a delivery through the same test-first gate and conformance review', () => {
  const state = {
    workflow: 'deliver',
    args: { approvedSha: 'abc1234', brief: 'An acceptance criterion', groups: [{ id: '1', title: 'Change', kind: 'code' }] },
    responses: {},
  }
  const gatePass = (mode, extra = '') => ({ exit: 0, resultLine: `GATE ${mode} PASS head=def5678${extra}`, tail: '' })
  const work = { head: 'def5678', blocked: '' }
  const conformance = [{ scenario: 'An acceptance criterion', verdict: 'met', evidence: 'A test' }]
  const steps = [
    ['gate status 1', gatePass('status', ' state=none base=abc1234')],
    ['gate baseline', gatePass('baseline')],
    ['test-writer 1', work],
    ['gate red 1', gatePass('red')],
    ['implement 1', work],
    ['review 1', { blocking: [], notes: [] }],
    ['gate task 1', gatePass('task')],
    ['conformance', { scenarios: conformance, blocking: [], escalate: [], notes: [] }],
  ]
  for (const [label, response] of steps) {
    const { requests } = advance(state)
    assert.deepEqual(requests.map(request => request.label), [label])
    if (label === 'gate task 1') assert.deepEqual(requests[0].gateArgs, ['task', '--approved', 'abc1234', '--group', '1', '--head', 'def5678'])
    state.responses[requests[0].id] = response
  }
  const { result } = advance(state)
  assert.equal(result.status, 'complete')
  assert.deepEqual(result.delivered, ['1'])
  assert.deepEqual(result.conformance, conformance)
})

test('Codex can submit review lenses in any order and verify findings through the shared workflow', () => {
  const state = { workflow: 'review', args: { base: 'main', branch: 'feature', files: ['app.js'] }, responses: {} }
  const [selector] = advance(state).requests
  state.responses[selector.id] = { lenses: [], skipped: [] }
  const { requests } = advance(state)
  assert.deepEqual(requests.map(request => request.label), ['lens qa', 'lens adversarial', 'lens security', 'lens tests'])
  const [qa, ...otherLenses] = requests
  assert.equal(qa.role, 'agents/qa-code-reviewer.md')
  const report = { findings: [], filesReviewed: ['app.js'], positives: [] }
  for (const lens of otherLenses) state.responses[lens.id] = { ...report, testSuite: 'pass' }
  assert.deepEqual(advance(state).requests, [qa])
  state.responses[qa.id] = { ...report, findings: [{
    file: 'app.js', line: 10, severity: 'High', title: 'Possible bug', evidence: 'Code',
    scenario: 'Example', impact: 'Wrong result', suggestion: 'Check the guard',
  }] }
  const [verifier] = advance(state).requests
  assert.equal(verifier.role, 'agents/finding-verifier.md')
  state.responses[verifier.id] = { verdicts: [{ index: 0, real: false, reason: 'The guard covers it', duplicateOf: null }] }
  assert.equal(advance(state).result.refuted, 1)
  assert.equal(advance(state).result.verdict, 'CLEAN')
})

test('Codex rejects malformed and stale replies instead of taking them as successful work', () => {
  const state = { workflow: 'review', args: { base: 'main', branch: 'feature', files: ['app.js'] }, responses: {} }
  const [selector] = advance(state).requests
  state.responses[selector.id] = { lenses: [], skipped: [{ lens: 'ops' }] }
  assert.match(run(state).stderr, /skipped\[0\]\.reason/)
  state.responses[selector.id] = { lenses: [], skipped: [] }
  state.args.branch = 'other'
  assert.match(run(state).stderr, /does not match/)
})

test('Codex reports that the Claude workflow token cap is unsupported before dispatch', () => {
  const { result } = advance({ workflow: 'deliver', args: { maxOutputTokens: 100 } })
  assert.equal(result.status, 'refused')
  assert.match(result.reason, /--max-output-tokens/)
})
