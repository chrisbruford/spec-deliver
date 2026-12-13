# Spec Deliver

Spec-driven delivery for Claude Code and Codex: **idea → short spec → human approval → test-first delivery → review → PR**.

You approve what gets built. Agents build it group by group, and a deterministic gate decides when it is done, not the agent doing the work.

## What It Does

1. **Explores** the idea with you
2. **Writes a short spec** with OpenSpec
3. **Pauses for your approval**, recorded in a commit that freezes the rules
4. **Delivers each task group** in fresh context: failing tests first, then the code, then a review, then the gate. A conformance review then checks the whole delivery against the whole spec, design and goal, and sends testable gaps back through the same loop
5. **Reviews** through specialist lenses, checking each finding against the code
6. **Runs the final gate** and writes an evidence pack
7. **Archives the spec and opens a PR** for a human to review and merge. The PR describes the end state, with diagrams of the data flow, entities and sequences the change adds, and links the evidence

## Prerequisites

- [Claude Code](https://claude.com/claude-code) with dynamic workflows enabled, or [Codex CLI](https://learn.chatgpt.com/docs/codex/cli) with plugin and subagent support
- Node.js 20.19+ and OpenSpec 1.12.0
- Git and GitHub CLI for opening pull requests

## Installation

### Claude Code

```bash
# 1. Add the repo as a plugin marketplace
/plugin marketplace add chrisbruford/spec-deliver

# 2. Install the plugin
/plugin install spec-deliver@spec-deliver --scope user

# 3. Install OpenSpec. Ask Claude to "run the spec-deliver setup script", or run:
bash ~/.claude/plugins/cache/spec-deliver/spec-deliver/<version>/scripts/setup.sh
```

### Codex

Run these in your shell:

```bash
codex plugin marketplace add chrisbruford/spec-deliver
codex plugin add spec-deliver@spec-deliver
```

To try a local checkout, pass its absolute path to `codex plugin marketplace add` in place of the GitHub repo. Open a new Codex session after installation. To install OpenSpec, run `npm install -g @fission-ai/openspec@1.12.0` using your existing npm setup, or run `bash scripts/setup.sh` from the plugin checkout. The setup script sets npm's global prefix to `~/.npm-global` and adds it to your shell profiles, so read it first if you manage Node with a version manager.

### Once per repo

Run `/spec-deliver:init` in Claude Code or `$spec-deliver:init` in Codex. Add `--tools claude,codex` to set up OpenSpec for both clients. In a repo already set up with Spec Deliver on Claude Code, `openspec init --tools codex --profile core` adds the Codex skills while preserving the existing spec configuration and verify file. If the repo uses local mode, use the init skill to add the new tool's generated files to the local excludes.

Init creates `openspec/`, the verify file that defines done, and a CI check. For Claude Code it adds personal permissions to `.claude/settings.local.json`. Open the repo interactively once to accept the trust dialog for those rules. Codex uses the active session sandbox and approval policy.

If your team does not want spec-deliver files in the repo, choose local mode. Init excludes the tooling in `.git/info/exclude`, and each PR is opened from a clean branch that holds only the delivered change.

To enable the Claude Code plugin for contributors, add this to the repo's `.claude/settings.json`:

```json
{
  "enabledPlugins": {
    "spec-deliver@spec-deliver": true
  }
}
```

## Usage

| Claude Code | Codex | Use for |
| --- | --- | --- |
| `/spec-deliver:spec-deliver "add dark mode"` | `$spec-deliver:spec-deliver "add dark mode"` | A feature, from idea to PR |
| `/spec-deliver:spec-deliver "fix rounding bug" --quick` | `$spec-deliver:spec-deliver "fix rounding bug" --quick` | A small change with acceptance tests |
| `/spec-deliver:spec-deliver "move card vault" --high-risk` | `$spec-deliver:spec-deliver "move card vault" --high-risk` | A change that needs a full design |
| `/spec-deliver:spec-deliver "move card vault" --signoff` | `$spec-deliver:spec-deliver "move card vault" --signoff` | Sign off each group |
| `/spec-deliver:spec-deliver add-dark-mode --skip-explore` | `$spec-deliver:spec-deliver add-dark-mode --skip-explore` | Skip straight to the spec |
| `/spec-deliver:parallel-review [base]` | `$spec-deliver:parallel-review [base]` | Review a branch on its own |
| `/spec-deliver:help` | `$spec-deliver:help` | Show help |

If a run is interrupted, invoke the delivery skill again. It resumes from the state file and commits. Claude Code runs delivery and review as background workflows. Codex uses native subagents in the active session. `--max-output-tokens` is a Claude Code option. See the [Claude Code binding](hosts/claude/runtime.md) and [Codex binding](hosts/codex/runtime.md).

## How It Works

Both manifests point to their own four entry points under `hosts/`. The entries bind arguments and runtime tools, then load the [shared procedures](procedures/spec-deliver.md). Both clients use the same JavaScript workflows and deterministic gate. See the [workflow reference](procedures/workflow-reference.md) for gate modes, the verify file and commit trailers.

### The gate

`spec-deliver-gate` is a script, so it cannot be talked round. Its rules come from `.config/spec-deliver/verify` as it stood at the approved commit:

```
test: npm test
lint: npm run lint
```

It checks that new tests fail first, that tests stay untouched between red and green, that protected paths such as specs, CI and test runner config stay untouched, and that the verify commands pass. If the spec, proposal or design turns out to be wrong during delivery, you approve a correction and it is committed with a `Spec-Amended` trailer. The gate accepts that commit, and only for those files, so the reviews judge the code against the corrected spec. A group whose tests cannot fail first, such as mutation-killing tests, can name its own proof with a `Gate:` command. An agent with a shell could still forge the gate's local records, so consumer CI and human review remain the backstop.

### Review

`parallel-review` always runs the qa, adversarial, security and tests lenses. It adds concurrency, observability, contract and ops when the diff warrants them, and reports what it skipped and why. Each Critical, High and Medium finding then goes to a verifier that tries to refute it against the code.

Findings go to at most 6 verifiers, with findings from one file kept together.

If you have the [ponytail](https://github.com/DietrichGebert/ponytail) plugin, the selector can add it as a lens when the diff adds code that may be simpler. Its SubagentStart hook injects its rules into every sub-agent, which can work against the reviewers' exhaustiveness mandate. To keep them out, add this to the `env` block of `~/.claude/settings.json`:

```json
"PONYTAIL_SUBAGENT_MATCHER": "^(?!(spec-deliver:)?(qa-code|adversarial|security|concurrency|observability|contract|ops|tests)-reviewer$)"
```

### Why each stage exists

Every stage covers a model weakness. Re-test this list on each model release, and delete what no longer earns its cost.

| Stage | Weakness it covers | Remove it when |
| --- | --- | --- |
| Human approval | Agents build the wrong thing confidently | Never: this is the accountability point |
| Separate test writer | Agents shape tests around their own code | Implementers stop weakening tests |
| Gate on test edits | Agents edit tests to pass | Reward hacking stops showing up in evals |
| Fresh context per group | Long sessions drift, and compaction can drop specs | Long-session quality matches fresh context in evals |
| Group reviewer | Green tests can still be vacuous | Evals show it finds nothing the final review misses |
| Conformance review | Each check sees one group, so drift from the spec, design or goal goes unseen | Evals show the group reviewer and lenses catch the same gaps |
| Finding verification | Reviewers report plausible false positives | False positive rates fall low enough to skip it |
| Multiple lenses | One reviewer misses whole categories | One strong reviewer matches them in evals |

## Unattended Runs

Before leaving delivery to run:

- **What done means**: review `.config/spec-deliver/verify`. It is frozen at approval.
- **What it may touch**: use the sandbox and approval policy for your client. For Claude Code, see [sandboxing](https://code.claude.com/docs/en/sandboxing).
- **Secrets**: keep credentials out of the environment and out of reach. A sandbox with mounted credentials is still an exfiltration path.
- **What stops it**: the workflow stops after 2 retries per group and caps agents. In Claude Code, `--max-output-tokens` also caps output tokens.
- **Who signs off**: protect the default branch and require human review. Claude Code has an `ask` rule for `git push`. In Codex, the main agent asks for confirmation before external actions.
- **Untrusted input**: treat issue and PR text as data. Don't paste it into a spec unread.
- **Plugins**: pin the versions you install, and read a plugin's hooks and scripts before enabling it. This one ships no hooks.

## Development

```bash
bash tests/skill-lint.sh               # regression checks on skill text
node --test tests/*.test.mjs           # workflow control flow, with fake agents
bash tests/gate.test.sh                # gate behaviour against throwaway repos
claude plugin eval . --ablation none --no-publish --max-cost-usd 5
```

The last command is a local check, not part of CI. It runs real model calls through your Claude Code login, so no API key is needed. Run it before a release.

## License

MIT
