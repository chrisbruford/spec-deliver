import { createHash } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { setImmediate } from 'node:timers/promises'
import { loadWorkflow } from './workflow-runtime.mjs'

function checkReply(value, schema, path) {
  const type = value === null ? 'null' : Array.isArray(value) ? 'array' : typeof value
  if (![schema.type].flat().includes(type) || (schema.enum && !schema.enum.includes(value))) {
    throw new Error(`Invalid response at ${path}: expected ${schema.enum?.join(' | ') ?? schema.type}`)
  }
  if (type === 'array') {
    value.forEach((item, index) => checkReply(item, schema.items, `${path}[${index}]`))
  }
  if (type === 'object') {
    for (const [key, property] of Object.entries(schema.properties)) {
      if (Object.hasOwn(value, key) || schema.required.includes(key)) {
        checkReply(value[key], property, `${path}.${key}`)
      }
    }
  }
}

function requestDetails(prompt, agentType) {
  if (agentType === 'spec-deliver:gate-runner') {
    const match = /\n\nspec-deliver-gate ([A-Za-z0-9._-]+(?: [A-Za-z0-9._-]+)*)$/.exec(prompt)
    if (!match) throw new Error('Invalid gate command from delivery workflow')
    return { gateArgs: match[1].split(' ') }
  }
  const role = /^spec-deliver:([a-z-]+)$/.exec(agentType)?.[1]
  return role ? { role: `agents/${role}.md` } : {}
}

async function advance({ workflow, args, responses = {} }) {
  if (!['deliver', 'review'].includes(workflow)) throw new Error('Expected workflow "deliver" or "review"')
  if (!responses || typeof responses !== 'object' || Array.isArray(responses)) {
    throw new Error('Expected responses to be an object keyed by request ID')
  }
  if (workflow === 'deliver' && args?.maxOutputTokens != null) {
    return { result: { status: 'refused', reason: '--max-output-tokens is available in Claude Code only.' } }
  }

  const script = loadWorkflow(`workflows/${workflow}.js`)
  const context = JSON.stringify([workflow, args])
  const requests = []
  const consumed = new Set()
  let sequence = 0

  function agent(prompt, { label, schema, agentType }) {
    const call = { label, prompt, schema, ...requestDetails(prompt, agentType) }
    const digest = createHash('sha256').update(context).update(JSON.stringify(call)).digest('hex')
    const id = `${++sequence}-${digest.slice(0, 16)}`
    if (Object.hasOwn(responses, id)) {
      consumed.add(id)
      const response = responses[id]
      if (response !== null) checkReply(response, schema, id)
      return response
    }
    requests.push({ id, ...call })
    return new Promise(() => {})
  }

  // Replay only uses saved replies. The workflow either returns or awaits missing replies.
  // It performs no I/O, so by the next turn all requests in the current batch are known.
  const parallel = callbacks => Promise.all(callbacks.map(callback => callback()))
  const noop = () => {}
  const finished = script(agent, parallel, null, noop, noop, args, null).then(result => ({ result }))
  const output = await Promise.race([finished, setImmediate({ requests })])
  const unused = Object.keys(responses).find(id => !consumed.has(id))
  if (unused) throw new Error(`Response ${unused} does not match this workflow run`)
  if (output.requests?.length === 0) throw new Error('Workflow suspended without a request')
  return output
}

try {
  const input = JSON.parse(readFileSync(process.argv[2] ?? 0, 'utf8'))
  console.log(JSON.stringify(await advance(input), null, 2))
} catch (error) {
  console.error(`spec-deliver: ${error.message}`)
  process.exitCode = 1
}
