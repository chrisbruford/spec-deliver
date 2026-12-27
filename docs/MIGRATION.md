# Migrating to 4.6.2

4.6.2 ends the wait for a long gate when the gate ends. Before, Claude Code's `[exited with code N]` line hid the result, and the wait ran until the shell limit of 10 minutes. In-flight deliveries resume without changes.

# Migrating to 4.6.1

4.6.1 lets a gate run for longer than the 10 minute shell limit in Claude Code. In-flight deliveries resume without changes.

| Before | After |
| --- | --- |
| The gate runner returned "still running in background" when a gate passed the limit, and delivery stopped with `baseline-failed` although no test had failed | The gate runner waits for the `GATE` line, however long the gate takes |

# Migrating to 4.6.0

Spec Deliver now ships entry points for Claude Code and Codex in the same marketplace. Update the plugin to pick up the manifest-selected entry points. The command names, project verify file, and delivery state format carry over from 4.5.2. To add Codex to an existing Claude Code project, follow the [installation instructions](../README.md#once-per-repo).

## 4.5.2

4.5.2 makes two reviewer agents fit for use outside the workflow. Nothing changes for deliveries.

| Before | After |
| --- | --- |
| `qa-code-reviewer`'s description asked to be invoked proactively as code is written, with four worked examples, and loaded in every session | A short description: review a finished change, or when asked; not for trivial edits |
| `adversarial-reviewer` assumed a diff in every step | It also reviews plans, designs, ADRs and decision questions. The threat-model, diff-walk and final re-read steps apply to diffs only |
| | `qa-code-reviewer` checks a frontend change in a browser when the `agent-browser` command is installed |

# Migrating to 4.5.1

4.5.1 fixes a collision with squash merges. In-flight deliveries resume without changes.

| Before | After |
| --- | --- |
| The gate found `Red-For`, `Green-For`, `Test-Fix-For`, `No-Test` and `Spec-Amended` by searching all commit text since approval. On a repo that squash-merges, GitHub copies each branch commit's message into the squash body. After the change branch merged the base branch, the gate read another change's markers as its own: `status` failed `green-not-recorded` or reported the wrong `base`, and `final` failed `green-not-recorded`, `red-without-green` or `red-not-checked` on groups the change never had. The workaround was a local `git replace --graft` | The gate reads only each commit's trailer block, and only commits on the branch's own first-parent line. Merging the base branch is supported: the merge commit adds no trailers, and the commits it brings in do not count |
| | A trailer line that is not in the last paragraph of the message does not count. The skill and the deliver workflow already write trailers with `git commit --trailer`, which puts them there |

# Migrating to 4.5

4.5 lets a human-approved correction to the spec, proposal or design land when it is found, not at archive. In-flight deliveries resume without changes.

| Before | After |
| --- | --- |
| Any edit to the change's `specs/`, `proposal.md` or `design.md` after approval failed `protected-path`, and a second `Spec-Approved` commit failed `nothing-delivered`. Corrections waited for the archive commit | The skill shows the edit, asks the user, and commits it with a `Spec-Amended: <change>` trailer. `gate amend --approved <sha>` checks it at once. Delivery goes on against the first approval |
| | A `Spec-Amended` commit may change only the change's `specs/`, `proposal.md`, `design.md` and `tasks.md`. Any other file in it fails `protected-path ... amendment=<sha>` |
| Protected paths were checked on the net diff only | The change's own spec files must match the newest amendment, and each amendment must start from the spec as last approved. An edit cannot hide in a later code commit or a merge, and an amendment cannot approve an edit the user did not see |
| `gate final` read groups from the approved `tasks.md` only | It reads the approved `tasks.md` and each amendment's. An amendment can add a group but not drop one. `Gate:` lines come from the latest amendment |
| The change's `specs/` files counted as test files | They are the spec, so an amendment between red and green is not a test edit |
| Agents read the spec at HEAD, but were not told amendments are approved | Every agent prompt says that `Spec-Amended` commits are part of the approved change, and that agents must never write that trailer |

**In-flight changes**: corrections you already recorded in the evidence pack, to be made at archive, can now be made as amendments. If a spec edit was already committed without the trailer, `git revert` it, then make it again as an amendment.

# Migrating to 4.4

4.4 changes the PR body to describe the end state of the code, with diagrams. In-flight deliveries resume without changes.

| Before | After |
| --- | --- |
| The PR body was built from the evidence pack: gate result, scenario table, review verdict | The body describes the end state: Summary, How it fits together, Known limits, Action items, and a link to the evidence. The gate, scenarios and review stay in `evidence.md` |
| | `## How it fits together` holds Mermaid `flowchart`, `erDiagram` and `sequenceDiagram` blocks for the data flow, entities and multi-step paths the change adds, drawn from the code at HEAD |
| `--quick` and local mode put the evidence pack in the PR body | They post it as a PR comment. Add `Bash(gh pr comment:*)` to the `ask` list in `.claude/settings.local.json` |

# Migrating to 4.3

4.3 adds a check of the whole delivery against the whole change. In-flight deliveries resume without changes, and the conformance review runs when delivery ends.

| Before | After |
| --- | --- |
| Each check saw one slice: the group reviewer one group, the gate the process, the lenses the diff without the spec | The deliver workflow ends with a conformance review of `approved..HEAD` against the proposal, design, specs and constraints |
| Phase 6 matched scenarios to tests by name | The conformance review gives each scenario a verdict with evidence, and the evidence pack records it |
| The group reviewer saw only its own diff | It also checks the work so far against `design.md`, the constraints and earlier groups |
| `parallel-review --change` only set where the report goes | It also gives the qa and adversarial lenses the change's spec |
| | Testable conformance findings are fixed test-first in a `conf-<sha>` group. Findings no test can prove stop as `conformance-escalate` |

# Migrating to 4.2

4.2 fixes groups whose tests cannot fail first, found in a mutation-testing field run. In-flight deliveries resume without changes.

| Before | After |
| --- | --- |
| The implementer prompt banned test edits in `no-test` groups, which the gate never checked | `no-test` groups may add and edit tests. Test-file rules now depend on the kind, and the prompt claims only what the gate checks |
| A test-defect stop in a `no-test` or `refactor` group had no way through `gate test-fix` | Commit the agreed fix with no trailer, and deliver the group again as `no-test` |
| A `no-test` group's proof, such as a mutation score, was only the implementer's claim | A `Gate: <command>` line under the group heading, which `gate task` runs and `gate final` checks |
| The approval commit subject was `spec: approve <change>`, which Conventional Commits rejects | `chore(spec): approve <change>`. The gate still finds the approval by its trailer |

# Migrating to 4.1

4.1 changes the gate and the delivery workflow after the first field runs. In-flight deliveries resume without changes.

| Before | After |
| --- | --- |
| `gate task`, then the group review, then `gate accept` | The group review, then `gate task`, which ticks the group and commits `Green-For`. Auto mode blocked `accept` as self-approval |
| A wrong test after red needed a history rewrite | `Test-Fix-For` commit plus `gate test-fix`, forward only, after a human agrees |
| Editing a protected path meant replacing all of `protect:` | `allow: <regex>` exempts only those paths |
| Lock files in test projects counted as test edits | Generated lock files never count as tests |
| Any `Green-For` trailer marked a group green | `status` and `final` check that `task` wrote it |
| `--high-risk` meant sign-off per group and every review lens | `--signoff` asks for sign-off per group. Lens selection runs for every tier |
| The ponytail lens ran whenever the plugin was installed | The selector adds it when the diff warrants it |
| `init` wrote permissions to `.claude/settings.json` | `.claude/settings.local.json`, which is personal. Move the spec-deliver rules out of the shared file |
| Tooling had to be committed | `init` offers local mode |

Scripts that called `spec-deliver-gate accept` should call `task` with `--change`, and pass the no-test reason to `task --no-test <reason>`.

## Migrating to 4.0

4.0 removes the Ralph loop and Tracey, and replaces the forked OpenSpec schema with the stock one.

## What changed

| Before | After |
| --- | --- |
| `ralph-loop` plugin stops on a promise the model asserts | `spec-deliver:deliver` workflow, stopped by `spec-deliver-gate` |
| `/spec-deliver:ralph-deliver` | Removed. Rerun `/spec-deliver:spec-deliver <change>` |
| `/spec-deliver:tracey-health` | Removed |
| `--max-iterations` | Removed. The workflow has its own retry and agent limits |
| Forked `spec-driven-tracey` schema | Stock `spec-driven`, plus rules in `openspec/config.yaml` |
| `r[...]` requirement markers | Scenario-to-test table in `evidence.md` |
| `.claude/spec-deliver.local.md` | `.config/spec-deliver/state.local.md`, because `.claude/` is protected from unattended writes. Delete the old file |
| Experimental agent teams | Not needed. `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS` can go |

## Per repo

Work through repos one at a time, leaving the one with the most in-flight work until last.

1. Update the plugin to 4.0 and run `/spec-deliver:init`. It adds the verify file, permissions and a `.config/spec-deliver/*.local.*` ignore rule, and points `openspec/config.yaml` at the stock schema.
2. Commit the result, and open the repo interactively once to accept the trust dialog.
3. Finish in-flight changes. New changes use the stock schema. A change created earlier keeps its own schema setting.
4. **Keep `openspec/schemas/spec-driven-tracey/` until no change uses it.** OpenSpec throws on an unknown schema, so deleting it early breaks those changes. To check:

   ```bash
   grep -rl 'spec-driven-tracey' openspec/changes --include=.openspec.yaml --exclude-dir=archive
   ```

   When that prints nothing, delete the directory.

5. Remove Tracey: delete `.config/tracey/` and the Tracey steps in `.github/workflows/spec-validation.yaml`.
6. Existing `r[...]` markers in specs and code are harmless. Remove them when you next touch those files.

## In-flight changes

A change delivered under 3.x can finish under 4.0. Its `tasks.md` needs numbered `## <n>.` group headings, and any tasks that only write tests can stay. Approve it again so there is a `Spec-Approved` commit for the gate.

## Traceability

If a repo needs requirement-to-code links for audit, the `evidence.md` scenario table is weaker than Tracey: a reviewer checks it, rather than a tool. Tracey annotations can stay in that repo, but spec-deliver no longer maintains or checks them.
