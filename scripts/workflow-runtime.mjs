import { readFileSync } from 'node:fs'

const AsyncFunction = (async () => {}).constructor

// Claude supplies these bindings itself. Local callers execute the same bundled workflow body.
export function loadWorkflow(path) {
  const source = readFileSync(new URL(`../${path}`, import.meta.url), 'utf8')
  if (!source.startsWith('export const meta = {')) throw new Error('meta must be the first statement')
  const body = source.replace('export const meta =', 'const meta =')
  return new AsyncFunction('agent', 'parallel', 'pipeline', 'phase', 'log', 'args', 'budget', body)
}
