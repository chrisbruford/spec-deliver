Show the following help text. Replace `<prefix>` with the invocation prefix from the runtime binding. List its client prerequisite and use the installed plugin root for the setup script.

```
# Spec Deliver: Spec-Driven Delivery

Short specs, human approval, test-first delivery checked by a deterministic gate.

## Commands

  <prefix>init                             Set up a project
  <prefix>spec-deliver "<idea>"             Full flow, from idea to PR
  <prefix>spec-deliver "<fix>" --quick      Small change with acceptance criteria
  <prefix>spec-deliver "<idea>" --high-risk  Full design
  <prefix>spec-deliver "<idea>" --signoff    Sign off each group
  <prefix>spec-deliver <change> --skip-explore  Go straight to propose
  <prefix>parallel-review [base]           Multi-lens review, also standalone
  <prefix>help                             This help text

  Init defaults to the current client. Use --tools claude,codex for both.

## Workflow

  1. Explore the idea with you
  2. Write a short spec                ← proposal, spec, design, tasks
  3. You approve it                    ← QUALITY GATE, recorded in a commit
  4. Deliver group by group            ← failing tests, code, review, gate
  5. Specialist review, then triage    ← QA GATE
  6. Final gate and evidence pack      ← spec-deliver-gate final
  7. Archive the spec
  8. Open a PR                         ← a human reviews and merges

## Resume

  If interrupted, run <prefix>spec-deliver again. It picks up from the
  state file and commits.

## Prerequisites

  - <client prerequisite>
  - OpenSpec CLI (installed by setup.sh)

## Device Setup

  First time on a new machine:
  bash "<plugin-root>/scripts/setup.sh"
```
