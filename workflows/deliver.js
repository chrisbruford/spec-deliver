export const meta = {
  name: 'deliver',
  description: 'Deliver an approved change group by group: failing tests, implementation, gate, review, then a conformance review of the whole delivery',
  whenToUse: 'Started by /spec-deliver:spec-deliver after human approval. Refuses to run without an approved commit.',
  phases: [
    { title: 'Preflight', detail: 'check gate state and a green baseline' },
    { title: 'Deliver', detail: 'per group: red, green, review, gate' },
    { title: 'Conformance', detail: 'the whole delivery against the whole change, fixed test-first' },
  ],
}

const SAFE_ID = /^[A-Za-z0-9_-]+$/
const SAFE_CHANGE = /^[A-Za-z0-9._-]+$/
const SAFE_SHA = /^[0-9a-f]{7,40}$/
const KINDS = ['code', 'no-test', 'refactor']
const MAX_RETRIES = 2

const input = args || {}
const groups = input.groups

const refusal = (() => {
  if (!SAFE_SHA.test(input.approvedSha || '')) return 'missing or invalid approvedSha'
  const hasChange = input.change !== undefined && input.change !== null
  if (hasChange && !SAFE_CHANGE.test(input.change)) return 'invalid change name'
  if (!hasChange && !input.brief) return 'needs a change or a brief'
  if (!Array.isArray(groups) || groups.length === 0) return 'no groups to deliver'
  for (const group of groups) {
    if (!SAFE_ID.test(group.id || '')) return `invalid group id: ${group.id}`
    if (!KINDS.includes(group.kind)) return `invalid group kind: ${group.kind}`
    if (group.qa && group.kind !== 'code') return `qa group ${group.id} must be kind code`
    if (group.detail !== undefined && typeof group.detail !== 'string') return `invalid detail for group ${group.id}`
  }
  return null
})()

if (refusal) {
  return { status: 'refused', reason: `${refusal}. Start delivery through /spec-deliver:spec-deliver.` }
}

const approved = input.approvedSha
const change = input.change
// Each conformance fix round is one more group, plus the review itself.
const maxAgents = input.maxAgents ?? (groups.length + MAX_RETRIES) * 15 + MAX_RETRIES + 6
const maxOutputTokens = input.maxOutputTokens ?? null

const GATE_SCHEMA = {
  type: 'object',
  required: ['exit', 'resultLine', 'tail'],
  properties: {
    exit: { type: 'number' },
    resultLine: { type: 'string' },
    tail: { type: 'string' },
  },
}
const WORK_SCHEMA = {
  type: 'object',
  required: ['head', 'blocked'],
  properties: {
    head: { type: 'string' },
    blocked: { type: 'string' },
  },
}
const REVIEW_SCHEMA = {
  type: 'object',
  required: ['blocking', 'notes'],
  properties: {
    blocking: { type: 'array', items: { type: 'string' } },
    notes: { type: 'array', items: { type: 'string' } },
  },
}

const CONFORMANCE_SCHEMA = {
  type: 'object',
  required: ['scenarios', 'blocking', 'escalate', 'notes'],
  properties: {
    scenarios: {
      type: 'array',
      items: {
        type: 'object',
        required: ['scenario', 'verdict', 'evidence'],
        properties: {
          scenario: { type: 'string' },
          verdict: { type: 'string', enum: ['met', 'partial', 'not-met'] },
          evidence: { type: 'string' },
        },
      },
    },
    blocking: { type: 'array', items: { type: 'string' } },
    escalate: { type: 'array', items: { type: 'string' } },
    notes: { type: 'array', items: { type: 'string' } },
  },
}

const stop = (reason, group, detail = '') => ({ stopped: true, reason, group, detail })

let spawned = 0
let lastHead = ''

async function run(prompt, opts) {
  if (spawned >= maxAgents) throw stop('agent-cap', null, `reached ${maxAgents} agents`)
  if (maxOutputTokens !== null && budget.spent() >= maxOutputTokens) {
    throw stop('token-cap', null, `reached ${maxOutputTokens} output tokens`)
  }
  spawned += 1
  const result = await agent(prompt, opts)
  if (result === null || result === undefined) throw stop(`agent-failed:${opts.label}`, null)
  return result
}

async function gate(mode, group, extra = '') {
  const parts = ['spec-deliver-gate', mode, '--approved', approved]
  if (group) parts.push('--group', group.id)
  const command = `${parts.join(' ')}${extra}`
  const report = await run(`Run this one command and report the result:\n\n${command}`, {
    label: `gate ${mode} ${group ? group.id : ''}`.trim(),
    agentType: 'spec-deliver:gate-runner',
    schema: GATE_SCHEMA,
    phase: group ? 'Deliver' : 'Preflight',
  })
  const line = report.resultLine || ''
  const ok = report.exit === 0 && line.startsWith(`GATE ${mode} PASS`)
  lastHead = /head=(\S+)/.exec(line)?.[1] ?? lastHead
  return { ok, line, tail: report.tail || '' }
}

const baseOf = line => /base=(\S+)/.exec(line)?.[1] ?? ''

const groundRules = `Working rules:
- Use the Write and Edit tools for files.
- Run one command per Bash call, with no && chaining, pipes or redirects. Allow rules match single commands.
- Commit your work. The gate checks HEAD and fails on uncommitted changes.
- Never write Red-For, Green-For, Test-Fix-For, No-Test or Spec-Amended trailers, and never tick tasks.md. The gate and the main session write those.
- Stay in scope. Small fixes in your path are welcome. Cross-cutting refactors are not.`

// A human may amend the spec during delivery, so every agent reads it at HEAD, never at the approved commit.
const source = change
  ? `Read the approved change in openspec/changes/${change}/: proposal.md, design.md, tasks.md and specs/, each as it is at HEAD.
Commits with a "Spec-Amended: ${change}" trailer are corrections a human approved after ${approved}. They are part of the approved change, not a departure from it. Judge the code against the spec as amended.`
  : `The approved brief:\n\n${input.brief}`

const constraints = input.constraints ? `\n\nConstraints from the proposal and design:\n${input.constraints}` : ''

// Claim only what the gate checks: it freezes tests after red, and for the whole of a refactor group.
const TEST_RULES = {
  code: 'Never edit test files. The test writer owns them, and the gate fails on any test edit after red.',
  refactor: 'Never edit test files. The gate fails on any test edit in this group.',
  'no-test': 'You may add and edit tests. The gate does not check test edits in this group.',
}

const groupBrief = group => `${source}

You are working on group ${group.id}: ${group.title}.${group.detail ? `\n\n${group.detail}` : ''}${constraints}`

async function writeTests(group) {
  let feedback = ''
  for (let attempt = 0; attempt <= MAX_RETRIES; attempt += 1) {
    const work = await run(
      `${groupBrief(group)}

Write the failing tests for this group, and nothing else. Each spec scenario in the group needs a test that proves it.
Do not write production logic. On compiled stacks, commit minimal signature stubs so the tests compile and fail on an assertion rather than a missing symbol.
If repo pre-commit hooks reject failing tests, --no-verify is allowed on this commit only.

Make exactly one commit, with this trailer:
git commit --no-verify -m "test: <summary>" --trailer "Red-For: ${group.id}"

${groundRules}${feedback}

Return the short HEAD sha. Set blocked to a reason if you cannot proceed, otherwise an empty string.`,
      { label: `test-writer ${group.id}`, schema: WORK_SCHEMA, phase: 'Deliver' },
    )
    if (work.blocked) throw stop('blocked', group.id, work.blocked)

    const red = await gate('red', group)
    if (red.ok) return
    if (red.line.includes('passes-at-red')) {
      throw stop('passes-at-red', group.id, 'The new tests already pass, so this group may be done or the tests prove nothing.')
    }
    feedback = `\n\nThe previous attempt failed the red gate:\n${red.line}\n${red.tail}`
  }
  throw stop('red-failed', group.id, feedback)
}

function taskFlags(group, startHead) {
  // A QA group is not in the approved tasks.md, so there is nothing to tick.
  const change_ = change && !group.qa ? ` --change ${change}` : ''
  if (group.kind === 'code') return change_
  if (group.kind === 'refactor') return `${change_} --no-test refactor-group --since ${startHead}`
  return `${change_} --no-test no-test-group`
}

// Review comes before the gate, because a passing task gate commits Green-For.
async function implement(group, startHead) {
  const goal = group.kind === 'code'
    ? 'Make the failing tests for this group pass with the minimum real code. No placeholders or stubs.'
    : group.kind === 'refactor'
      ? 'Do this refactor without changing behaviour. Test files must not change.'
      : 'Do this work. It has no red step, and the repo verify commands must still pass.'
  // Work with no tests of its own is mostly wiring and docs, which does not need the strongest model.
  const model = group.kind === 'code' ? {} : { model: 'sonnet' }
  let feedback = ''

  for (let attempt = 0; attempt <= MAX_RETRIES; attempt += 1) {
    const work = await run(
      `${groupBrief(group)}

${goal}
Search before you write: do not assume code does not exist.
${TEST_RULES[group.kind]}
Never edit specs, proposal.md, design.md or .config/spec-deliver/verify. The gate fails on these, and on any other path the verify file protects.
Do not skip, delete or weaken a test, or change CI or test runner config, unless a task in this group says to.${change ? '\nIf a Gate: line follows the group heading in tasks.md, the gate runs that command too. Run it before you finish.' : ''}
If an existing test is wrong and no task in this group says to change it, do not change it. Set blocked to "test-defect: " followed by the file and line, why the test is wrong, and the exact change you propose. A human decides.
Fix forward with new commits. Never rewrite history: no reset, rebase or amend.
Run the test command before you finish.

${groundRules}${feedback}

Return the short HEAD sha. Set blocked to a reason if you cannot proceed, otherwise an empty string.`,
      { label: `implement ${group.id}`, schema: WORK_SCHEMA, phase: 'Deliver', ...model },
    )
    if (work.blocked) throw stop(/^test-defect/i.test(work.blocked) ? 'test-defect' : 'blocked', group.id, work.blocked)
    // The sha reaches a gate command, so it must be a plain sha.
    if (!SAFE_SHA.test(work.head || '')) {
      feedback = '\n\nThe previous attempt did not return a commit sha. Commit your work and return the short HEAD sha.'
      continue
    }

    const review = await run(
      `${groupBrief(group)}

Review the diff ${startHead}..HEAD for this group. This is one independent check before the group is accepted, not the full review.
Run git rev-parse --absolute-git-dir, then read spec-deliver/${group.id}.red.log under that directory if it exists, and confirm the tests failed for the right reason.
Then run git diff ${approved}..HEAD to see this group in the context of the whole delivery so far.
Report as blocking only what must change before acceptance: a spec scenario with no real test, a test that proves less than its scenario, a vacuous or hardcoded test, code built only to satisfy a test, wrong behaviour, a weakened test command in a manifest such as package.json, a departure from design.md or a constraint, behaviour an earlier group delivered that this group breaks, or work outside the change's scope that no task asks for.
Do not report style.
Read files with the Read tool. Run one command per Bash call, with no pipes or chaining, because allow rules match single commands.`,
      { label: `review ${group.id}`, agentType: 'spec-deliver:qa-code-reviewer', schema: REVIEW_SCHEMA, phase: 'Deliver' },
    )
    if (review.blocking.length > 0) {
      feedback = `\n\nThe reviewer blocked acceptance:\n- ${review.blocking.join('\n- ')}`
      continue
    }

    const task = await gate('task', group, `${taskFlags(group, startHead)} --head ${work.head}`)
    if (task.ok) return review.notes
    feedback = task.line.includes('head-moved')
      ? `\n\nThe gate found that HEAD is not ${work.head}, the commit you reported. Commit all work and report the real HEAD.`
      : `\n\nThe previous attempt failed the gate:\n${task.line}\n${task.tail}`
  }
  throw stop('retries-exhausted', group.id, feedback)
}

const delivered = []
const skipped = []
const notes = []
let baselineChecked = false
let fixGroup = null

async function deliverGroup(group) {
  phase('Preflight')
  const status = await gate('status', group)
  const state = /state=(\S+)/.exec(status.line)?.[1]
  if (!status.ok || !state) throw stop('status-failed', group.id, status.line)
  if (state === 'green') {
    skipped.push(group.id)
    return
  }

  // A resumed group is red on purpose, so only a fresh start can demand a green baseline.
  if (!SAFE_SHA.test(baseOf(status.line))) throw stop('status-failed', group.id, status.line)
  if (state === 'none' && !baselineChecked) {
    const baseline = await gate('baseline')
    if (!baseline.ok) throw stop('baseline-failed', group.id, `${baseline.line}\n${baseline.tail}`)
  }
  baselineChecked = true

  phase('Deliver')
  // The gate works this out from commits, so a resumed group keeps its real starting point.
  const startHead = baseOf(status.line)
  if (group.kind === 'code') {
    if (state === 'none') {
      await writeTests(group)
    } else if (state === 'red-unchecked') {
      const red = await gate('red', group)
      if (!red.ok) throw stop('red-failed', group.id, `${red.line}\n${red.tail}`)
    }
  }

  const reviewNotes = await implement(group, startHead)
  notes.push(...reviewNotes.map(note => `group ${group.id}: ${note}`))
  delivered.push(group.id)
  log(`Group ${group.id} accepted`)
}

// Each group was checked on its own. This is the one check of the whole delivery against the whole change.
async function conformance() {
  phase('Conformance')
  return run(
    `${source}${constraints}

Review the whole delivery against the whole approved change. Run git diff ${approved}..HEAD, and read the tests and the code it touches.
- For every scenario in specs/ (or every acceptance criterion in the brief), give a verdict: met, partial or not-met. Evidence names the code and the test that prove it, and says whether the test proves the whole scenario.
- Check that the code follows design.md and the constraints, and that the delivery achieves the goal in proposal.md, not only the tasks. Check that groups work together.
- Report out-of-scope changes and requirements that no test covers.

Put each finding that must change in exactly one list:
- blocking: wrong or missing behaviour that a new failing test can prove. Say what the test must prove.
- escalate: anything a test cannot prove, such as a departure from design.md, a requirement no test can express, or a spec that is ambiguous or contradicts itself. A human decides these.
Do not report style.
Read files with the Read tool. Run one command per Bash call, with no pipes or chaining, because allow rules match single commands.`,
    { label: 'conformance', agentType: 'spec-deliver:qa-code-reviewer', schema: CONFORMANCE_SCHEMA, phase: 'Conformance' },
  )
}

let scenarios = []

try {
  for (const group of groups) await deliverGroup(group)

  for (let round = 0; input.conformance !== false; round += 1) {
    const review = await conformance()
    scenarios = review.scenarios
    notes.push(...review.notes.map(note => `conformance: ${note}`))
    if (review.escalate.length > 0) throw stop('conformance-escalate', null, `- ${review.escalate.join('\n- ')}`)
    if (review.blocking.length === 0) break
    if (round === MAX_RETRIES) throw stop('conformance-failed', null, `- ${review.blocking.join('\n- ')}`)

    // The id comes from HEAD, so a rerun never mistakes a new fix for a delivered one.
    if (!SAFE_SHA.test(lastHead)) throw stop('status-failed', null, 'no commit sha for the conformance fix group')
    fixGroup = {
      id: `conf-${lastHead}`,
      title: 'Conformance fixes',
      kind: 'code',
      qa: true,
      detail: `Conformance findings:\n- ${review.blocking.join('\n- ')}`,
    }
    await deliverGroup(fixGroup)
  }
} catch (failure) {
  if (!failure || !failure.stopped) throw failure
  const resume = fixGroup && failure.group === fixGroup.id ? { fixGroup } : {}
  return { status: 'stopped', reason: failure.reason, group: failure.group, detail: failure.detail, delivered, skipped, notes, agents: spawned, ...resume }
}

return { status: 'complete', delivered, skipped, notes, conformance: scenarios, agents: spawned }
