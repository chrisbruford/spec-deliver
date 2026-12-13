// Runs a workflow script with fake runtime hooks, so its control flow can be tested without a model.
import { loadWorkflow } from '../scripts/workflow-runtime.mjs'

export function load(path) {
  const script = loadWorkflow(path)

  return async (args, respond, { spent = () => 0 } = {}) => {
    const calls = []
    const agent = async (prompt, opts = {}) => {
      calls.push({ prompt, ...opts })
      return respond({ prompt, ...opts }, calls)
    }
    const parallel = async thunks => Promise.all(thunks.map(t => t().catch(() => null)))
    const budget = { total: null, spent, remaining: () => Infinity }
    const result = await script(agent, parallel, null, () => {}, () => {}, args, budget)
    return { result, calls }
  }
}
