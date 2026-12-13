---
description: "Take a change from idea to pull request: short spec, human approval, test-first delivery checked by a deterministic gate, specialist review, and an evidence pack. Use when the user wants to build a feature or fix through to a PR. Detects when a project has .config/spec-deliver/verify."
argument-hint: "<idea or change-name> [--quick] [--high-risk] [--signoff] [--skip-explore] [--max-output-tokens N]"
---

# Spec Deliver

Take a change from idea to PR, with human checkpoints and automatic resume.

See the [workflow reference](references/workflow.md) for the flow, the gate and the commit trailers.

## Running commands

Run one command per Bash call, with no `;`, `&&` or pipes, because allow rules match single commands. Use Read and Glob rather than `cat`, `ls` or `test`, or `find` when Glob is not available. One denied command does not mean Bash is unavailable: rewrite it as a single command, or use another tool, before deciding you are blocked.

In Codex, read the [Codex workflow instructions](../../docs/codex-workflows.md) before starting. Use the arguments from the user's message, the bundled gate by absolute path, and Codex's shell and user input tools. When an answer is required and no input tool is available, ask in chat and wait for the reply before proceeding. Keep the current phase in the state file so an interrupted run can resume.

## Tiers

| Tier | Use for | Spec | Human checkpoints |
| --- | --- | --- | --- |
| `--quick` | Bug fixes and small changes | Acceptance criteria only, no OpenSpec artifacts | Approve the criteria, review the PR |
| Standard (default) | Features | Proposal, short spec, stub design, tasks | Approve the spec, review the PR |
| `--high-risk` | Auth, payments, data migrations | Proposal, spec, full design, tasks | Approve the spec, review the PR |

If the request touches auth, payments, personal data or migrations and `--high-risk` was not passed, ask the user whether to use it.

`--signoff` works with any tier: the user signs off each group before the next one starts.

**Local mode**: if `git check-ignore -q .config/spec-deliver/verify` succeeds, the repo keeps spec-deliver and OpenSpec files out of git. The branch still commits them, because the gate reads them from commits, so stage them with `git add -f`. Phase 8 then opens the PR from a clean branch.

## Phases

1. **Explore**: refine the idea with the user
2. **Propose**: write the spec artifacts
3. **Approve**: human approval, recorded in a commit
4. **Deliver**: the `spec-deliver:deliver` workflow, group by group
5. **QA**: specialist review, then triage
6. **Verify**: `spec-deliver-gate final` and the evidence pack
7. **Archive**: sync specs and archive the change
8. **PR**: open a pull request for human review

## Steps

### Phase 0: Parse, check and resume

1. **Parse arguments** from `$ARGUMENTS` in Claude Code and the user's invocation in Codex. Extract and remove `--quick`, `--high-risk`, `--signoff`, `--skip-explore` and `--max-output-tokens <n>`. `--quick` and `--high-risk` cannot be combined. The remaining text is a change name (kebab-case, no spaces) or a free-text idea. In Codex, if the user supplied `--max-output-tokens`, explain that it requires Claude Code and let them decide whether to continue without that option before changing any files.

2. **Check prerequisites**:

   - Claude Code needs the Workflow tool. If it is unavailable, ask the user to enable Dynamic workflows in `/config` or check whether their admin set `disableWorkflows`. Codex needs Node.js and native subagents to run the bundled workflow adapter.
   - Run `spec-deliver-gate version`. It prints a `GATE version PASS` line. In Codex, use `<plugin-root>/bin/spec-deliver-gate` as described in the Codex workflow instructions. If the command is unavailable, stop and check that the plugin is installed and enabled.
   - `.config/spec-deliver/verify` must exist. If it is missing, direct the user to `/spec-deliver:init` in Claude Code or `$spec-deliver:init` in Codex.

3. **Check for a state file** at `.config/spec-deliver/state.local.md`, using Glob.

   If it exists and the invocation names a different change, ask the user whether to resume the old change or abandon it. Abandoning deletes the state file and leaves its branch and commits alone. Otherwise, if it exists, go to Phase 0A. If it does not, go to step 7.

### Phase 0A: Resume

4. **Read the state file** at `.config/spec-deliver/state.local.md`. Restore `change`, `branch`, `phase`, `tier`, `signoff` and `approved_sha` from the saved run.

   If `git branch --show-current` differs from `branch`, run `git switch <branch>`. Never resume on another branch, because the next commit would land there.

5. **Reconcile with disk**. Use Glob on `openspec/changes/archive/*-<change>` to see whether the change is archived.

   For standard and high-risk tiers, also count `- [x]` and `- [ ]` in `openspec/changes/<change>/tasks.md`, and run `openspec status --change "<change>" --json`.

   | State file says | Disk shows | Actual phase |
   | --------------- | ---------- | ------------ |
   | exploring | No change dir | exploring |
   | proposing | Partial artifacts | proposing |
   | reviewing | All artifacts present | reviewing (ask for approval again) |
   | delivering | Mix of [x] and [ ] tasks | delivering (restart the workflow, it resumes from commits) |
   | delivering | All tasks [x] | qa (delivery finished) |
   | qa | All tasks [x] | qa |
   | verifying | All tasks [x] | verifying |
   | archiving | Change not archived | archiving |
   | any | Change archived | PR |

   Quick deliveries have no tasks file, so trust the state file's phase. Their acceptance criteria live in the approval commit, so recover them with `git show -s --format=%b <approved_sha>`. If the phase is still `reviewing`, write the criteria again.

   If the phase is `delivering` or later, check the approval with `git merge-base --is-ancestor <approved_sha> HEAD`. If `approved_sha` is empty or not an ancestor of HEAD, tell the user and go back to Phase 3. A state file from 3.x has no approval, and the workflow refuses to run without one.

6. **Show a resume summary** with the change, phase, tier and task progress, then jump to that phase. If the phase is `reviewing`, check the source as in step 13 first.

### Phase 1: Explore

7. **Derive a change name**. If the input is already kebab-case with no spaces, use it. Otherwise derive one (for example "add user authentication" becomes `add-user-auth`).

8. **Create a working branch**. Never deliver on the default branch:

   ```bash
   git symbolic-ref --short refs/remotes/origin/HEAD
   ```

   ```bash
   git branch --show-current
   ```

   The first command prints the default branch as `origin/<name>`. If it fails, assume `main`. If the current branch is the default branch, run `git switch -c spec/<change-name>`. If you are already on another branch, stay on it. If the current branch is empty (detached HEAD), stop and ask the user to check out a branch.

9. **Create the state file** at `.config/spec-deliver/state.local.md`:

   ```markdown
   ---
   change: <change-name>
   branch: <current branch>
   phase: exploring
   tier: <quick|standard|high-risk>
   signoff: <true|false>
   source: <path of the plan file the idea came from, or empty>
   source_sha: <git hash-object of that file, or empty>
   approved_sha:
   started: <today YYYY-MM-DD>
   updated: <today YYYY-MM-DD>
   ---

   <original idea text>
   ```

   Update `phase` and `updated` at the start of each later phase. If the idea came from a file, get `source_sha` with `git hash-object <path>`.

10. **Explore**. Steps 7 to 9 always run: with `--quick` or `--skip-explore`, skip only step 10.

    In Claude Code, invoke `opsx:explore` with `<idea text>` using the Skill tool. In Codex, use `openspec-explore` per the Codex workflow instructions. Let the user drive. When they say something like "looks good" or "let's go", continue to Phase 2.

### Phase 2: Propose

**`--quick`**: skip OpenSpec. Write the acceptance criteria as a short list, each one something a test can prove. Go to Phase 3.

11. **Generate artifacts**. In Claude Code, invoke `opsx:propose` with `<change-name>` using the Skill tool. In Codex, use `openspec-propose` per the Codex workflow instructions.

    Keep specs short. A long spec is not more accurate, and it costs review time. For standard tier, a stub `design.md` is enough: the stock schema requires the file, not an essay. For `--high-risk`, write a full design.

    If you edit requirement blocks by hand, keep to these rules, which `openspec validate --strict` enforces in CI:

    - Each requirement body uses SHALL or MUST.
    - Inside `openspec/changes/<name>/specs/`, use delta headers such as `## ADDED Requirements`. Main specs at `openspec/specs/<capability>/spec.md` use `# <Capability> Specification`, `## Purpose` and `## Requirements`.
    - Every requirement has at least one `#### Scenario:`.

12. **Check the artifacts**:

    ```bash
    openspec status --change "<change-name>" --json
    openspec validate "<change-name>" --strict
    ```

    All `applyRequires` artifacts must have `status: "done"`, and validation must pass. If not, fix or report what is missing and stop.

    Check that `tasks.md` uses numbered `## <n>. <title>` group headings. Mark a group `(no-test)` or `(refactor)` in its heading where that applies, for example `## 3. Update docs (no-test)`. Each group is delivered by fresh agents, so it must make sense on its own.

    - `(no-test)` means no red step. Use it for docs, wiring and config, and for tests that pass on today's code, such as characterisation, mutation-killing or coverage tests. Its tasks may add and edit tests.
    - `(refactor)` means no red step and no test edits. Its tasks must not name a test file.
    - A code group whose test would already pass on today's code stops at `passes-at-red`. Plan that work as `(no-test)`.
    - If a command proves a group with no red step, such as a mutation run, add a `Gate: <command>` line under its heading. The gate runs it, after the verify commands, before it accepts the group. Put the pass condition in the command, for example `--break-at 100`, because agents can edit the config files it reads. It must finish inside 10 minutes.

12a. **Check the plan against the gate** before approval, because the rules freeze at approval. Run `spec-deliver-gate preflight` with every repo path that `tasks.md` and `design.md` say will change:

    ```bash
    spec-deliver-gate preflight <path> <path>
    ```

    - Each `protected: <path>` line is a path the plan changes that the gate protects. Delivery stops at that group. Ask the user whether to add an `allow:` line to the verify file that matches exactly those paths, for example `allow: ^\.github/workflows/deploy\.yml$`, or to change the plan.
    - If the verify commands fail, delivery stops at the baseline. Fix the cause now. In an empty repo, write the smallest scaffold that makes each verify command pass, and add it to the approval commit.

### Phase 3: Approve

13. **Present for review**. If the state file has a `source_sha`, run `git hash-object <source>` first. If it changed, read the source again, tell the user what changed and how it affects the spec, and update the spec before you ask.

    Show the change name, tier, files to read (or the acceptance criteria for `--quick`), task groups, the commands in `.config/spec-deliver/verify`, and any `Gate:` lines in `tasks.md`. Those commands define done, and they are frozen at approval.

14. **Wait for approval**. Use AskUserQuestion: "Review the spec. Say **approved** to start delivery, or describe what to change." This is the main quality gate, so never skip it or infer approval.

    If the user requests changes, make them and ask again. If they cancel, delete the state file and stop.

15. **Record the approval** in a commit. The gate refuses any commit without this trailer. Use `--trailer`, so that other trailers join the same block. Add any scaffold files from step 12a, and use `git add -f` in local mode.

    Standard and high-risk:

    ```bash
    git add openspec/changes/<change-name> .config/spec-deliver/verify
    git commit -m "chore(spec): approve <change-name>" --trailer "Spec-Approved: <change-name>"
    ```

    Quick, keeping the criteria in the commit body:

    ```bash
    git add .config/spec-deliver/verify
    git commit --allow-empty -m "chore(spec): approve <change-name>" -m "<acceptance criteria>" --trailer "Spec-Approved: <change-name>"
    ```

    Save `git rev-parse --short HEAD` as `approved_sha` in the state file. If `git status --porcelain` still shows other changes, stop and ask the user to commit or stash them, because the gate needs a clean tree.

### Phase 4: Deliver

16. **Build the workflow input**:

    - `approvedSha`: the state file's `approved_sha`.
    - `change`: the change name. Omit it for `--quick`, and pass `brief` with the acceptance criteria instead.
    - `groups`: one `{id, title, kind}` per group in `tasks.md` that still has unticked tasks. `id` is the heading number, and `kind` is `code`, `no-test` or `refactor`. For `--quick`, use `[{id: "1", title: "<summary>", kind: "code"}]`. If the verify file has no `test` line, there is nothing to run red against, so use `kind: "no-test"`.
    - `constraints`: anything the proposal or design says must not change, plus resolved decisions.
    - `maxOutputTokens`: the `--max-output-tokens` value, if given.
    - `conformance: false` for a `--signoff` run that is not the last group, because later groups' scenarios are not delivered yet. Omit it otherwise.

17. **Start delivery**. For `--signoff`, pass one group per run.

    - Claude Code: call the Workflow tool with name `spec-deliver:deliver` and those `args`. Tell the user delivery has started and that `/workflows` shows progress. Then **end your turn**. The workflow runs in the background and its completion notification restarts you here.
    - Codex: run `deliver` with those `args`, following the [Codex workflow instructions](../../docs/codex-workflows.md). Stay in this session, report progress by group, and use its `result` in step 18.

18. **When the workflow finishes**, read its result:

    - `complete`: continue. Keep the result's `conformance` verdicts for Phase 6. For `--signoff`, sign-off covers every group, including the last: show what the group changed and ask with AskUserQuestion, then repeat step 17 if groups remain.
    - `stopped` with reason `test-defect`: the implementer says a test is wrong, and `detail` proposes a fix. Read the test and check the claim, then ask the user. If they agree, make only that test change. Never rewrite history to change a test. If the test is wrong because the spec or design is wrong, amend the spec first (step 18a).

      For a `code` group, commit the change and record it, then repeat step 17:

      ```bash
      git commit -m "test: <summary>" --trailer "Test-Fix-For: <group>"
      ```

      ```bash
      spec-deliver-gate test-fix --approved <approved_sha> --group <group>
      ```

      For a `no-test` or `refactor` group, there is no red step, so `gate test-fix` refuses. Commit with `git commit -m "test: <summary>"` and no trailer. Then repeat step 17 with this group's `kind` set to `no-test`. For a refactor group, tell the user first that the gate then stops checking the group's test edits. `gate final` accepts this, because the approved heading allows no red step.
    - `stopped` with reason `conformance-escalate`: the conformance review found something no test can prove, such as a departure from `design.md` or an ambiguous spec. Show `detail` and ask the user to fix the code in this session, amend the spec (step 18a) if the spec or design is what is wrong, or accept it as a gap in the evidence pack. Repeat step 17 after a fix or an amendment, so the conformance review runs again.
    - `stopped` with reason `conformance-failed`: the fix rounds did not clear the conformance findings in `detail`. Report them and ask the user how to proceed.
    - `stopped` with a `fixGroup` in the result: the stop happened inside a conformance fix group. Handle the reason as above, then add `fixGroup` to `groups` when you repeat step 17, so the group resumes from its commits.
    - `stopped` for any other reason: report `reason`, `group` and `detail`, and ask the user how to proceed. Do not work around a stop. Rerunning resumes from commits. In Claude Code, if the detail says the auto mode classifier denied a gate command, tell the user that `/auto-mode-setup` can describe `spec-deliver-gate` as this repo's local test gate.
    - `refused`: report the reason and stop.

    Carry the result's `notes` into Phase 5.

18a. **Amend the spec** when you find that the change's spec, proposal or design is wrong, at any point after approval: a conformance escalation, a test defect, or a QA finding. Make the correction when you find it. Reviewers and the conformance review read the spec at HEAD, so a known error left in place makes them judge the code against the wrong spec. Not for `--quick`: its criteria live in the approval commit, so record the correction in the evidence pack.

    1. Edit only `openspec/changes/<change-name>/specs/`, `proposal.md` and `design.md`. Edit `tasks.md` too if the correction needs new work: add a group, never remove or untick one, because the gate still requires every group the plan has held. Do not touch the verify file, tests, CI, test runner config or `openspec/specs/`. An amendment corrects what to build. It must not change what done means.
    2. Run `openspec validate "<change-name>" --strict`.
    3. Show the user the diff and the reason for it. Use AskUserQuestion: "Approve this amendment to <change-name>?" Never infer approval. If the user says no, use `git restore` to drop the edit and ask how to proceed.
    4. On approval, commit only those files:

       ```bash
       git add openspec/changes/<change-name>
       ```

       ```bash
       git commit -m "docs(spec): amend <change-name>: <summary>" --trailer "Spec-Amended: <change-name>"
       ```

    5. Check it at once:

       ```bash
       spec-deliver-gate amend --approved <approved_sha>
       ```

       If it fails with `protected-path ... amendment=<sha>`, the commit holds a file an amendment may not change, and every later gate call will fail on it. Nothing is built on the commit yet, so undo it with `git reset --soft HEAD~1`, unstage the other files, and commit again. This is the only history rewrite the skill makes. If it fails with `protected-path path=<file>` and no `amendment=`, an earlier commit changed that file without the trailer, so the user did not see all of the change. Undo the amendment the same way, put the file back as last approved with `git checkout <approved_sha or the last amendment> -- <file>`, commit that, and make the amendment again.
    6. Keep `approved_sha` as it is. The first approval stays the base for every gate call. If `tasks.md` gained a group, add it to `groups` when you repeat step 17.

### Phase 5: QA

19. **Run the review**. Use the [parallel review skill](../parallel-review/SKILL.md) with `<base> --change <change-name>` where base is the default branch. Prefer `origin/<default>`. Omit `--change` for `--quick`. In Claude Code, invoke `spec-deliver:parallel-review` via the Skill tool, end your turn, and continue when the background workflow reports. In Codex, follow the linked skill in this session and continue after it writes the report.

    Success is **coverage, not zero findings**: every file has a verdict and any failed lens is flagged. Zero findings is empirically unreachable with stochastic reviewers (arXiv:2509.01494).

20. **Triage**:

    - **Critical / High**: fix before continuing. If the engineer defers one, record that in the evidence pack.
    - **Medium**: surface to the engineer with your recommendation. Fix the ones they choose.
    - **Low / Info**: mention briefly. The engineer decides.

    If a finding shows that the spec, proposal or design is wrong, amend it now (step 18a), then fix the code against the amended spec.

    Deliver a fix that changes testable behaviour test-first: repeat step 17 with one group per fix, `{id: "qa1", title: "<finding title>", kind: "code", qa: true, detail: "<file:line, scenario and suggestion>"}`, and the same `approvedSha` and `change`. Make other fixes, such as docs or config, in this session.

    After fixes, run the verify commands again. Rerun the review only if fixes were extensive.

21. **Commit**. If `--change` was used, always commit the review report. If anything else changed, commit the QA fixes too, so Phase 8 pushes them. `git status --porcelain` must be empty before Phase 6, because the gate fails on a dirty tree.

### Phase 6: Verify

22. **Run the final gate** yourself, from this session. Do not delegate it:

    ```bash
    spec-deliver-gate final --approved <approved_sha> --change <change-name>
    ```

    Omit `--change` for `--quick`. If the last line is not `GATE final PASS`, report it and stop. Never report a delivery as done without this pass. If the engineer decides to proceed anyway, record that decision in the evidence pack and under Known limits in the PR body.

23. **Map scenarios to tests**. Use the `conformance` verdicts from the last deliver run, including any QA run in Phase 5. Check that every `#### Scenario:` in the change's specs (or each acceptance criterion) has a verdict. A scenario that is `partial`, `not-met` or missing is a gap: report it and ask the engineer whether to deliver it or accept the gap.

24. **Write the evidence pack** to `openspec/changes/<change-name>/evidence.md`, and commit it. For `--quick`, write it to `.config/spec-deliver/evidence.local.md` instead. Step 26 posts it as a PR comment.

    ```markdown
    # Evidence: <change-name>

    **Approved commit**: <sha>
    **Tier**: <tier>

    ## Spec amendments
    <per Spec-Amended commit since approval (`git log --first-parent --format='%h %s%x09%(trailers:key=Spec-Amended,valueonly,separator=%x2C)' <approved_sha>..HEAD`, the lines that end in `<change-name>`): the commit, what changed and why, or "None">

    ## Gate
    <the final gate's last line, and the verify commands it ran>

    ## Red to green
    <per group: tail of spec-deliver/<group>.red.log under `git rev-parse --absolute-git-dir`, showing why the tests failed first, or the no-test reason. For a group with a `Gate:` line, the tail of spec-deliver/<group>.evidence.log. List each Test-Fix-For commit, and each test fix in a no-test or refactor group, with the reason the test was wrong>

    ## Scenarios
    | Scenario | Verdict | Evidence |
    | --- | --- | --- |

    ## Review
    <verdict, lenses run and skipped, finding counts, path to the report>

    ## Deferred
    <deferred findings and accepted gaps with the engineer's reason, or "None">

    ## Human action items
    <out-of-band steps from the proposal, or "None">
    ```

### Phase 7: Archive

Skip this phase for `--quick`.

25. **Archive the change**. In Claude Code, invoke `opsx:archive` with `<change-name>` using the Skill tool. In Codex, use `openspec-archive-change` per the Codex workflow instructions. This syncs delta specs into `openspec/specs/` and moves the change to the archive.

    Then commit the archive output (the synced `openspec/specs/` deltas and the moved change directory) with a descriptive message. In local mode, stage it with `git add -f`.

### Phase 8: PR

26. **Create the pull request**. Run `gh pr view` first: if a PR already exists for this branch, push and skip to the next step. Otherwise push the branch and run `gh pr create`.

    In Codex, use the explicit authorization the user has already given for the push, PR creation and any evidence comment. Ask before sending anything outside that authorization. Use the active sandbox and approval policy for those commands.

    The body describes the end state: what the code does after merge. It does not tell the story of the delivery. Leave out the gate result, the groups, red to green, the scenario table, the review verdict and findings, and the fixes made on the way. The evidence pack holds them. Write these sections:

    - `## Summary`: what the change adds or changes, as behaviour, schema, public surface and configuration. Name the decisions it implements, such as ADRs and specs.
    - `## How it fits together`: the diagrams below.
    - `## Known limits`: what the code does not do yet or does not guard against, each with its owner or ticket. Take them from the deferred findings and accepted gaps, and write each one as a fact about the code, not about the review. Write "None" when there are none.
    - `## Action items`: steps a human must take before or after merge, from the proposal. Leave the section out when there are none.
    - A last line that links the evidence: `Spec, design and delivery evidence: openspec/changes/archive/<dir>/`.

    For `--quick`, and in local mode, the PR's diff has no `evidence.md`. After `gh pr create`, post the evidence pack as a comment with `gh pr comment <number> --body-file <evidence file>`, and edit the last line of the body to link that comment.

    In `## How it fits together`, draw the Mermaid diagrams that the change earns. GitHub renders them, so a reviewer sees the shape of the change before the code:

    | The change has | Diagram |
    | --- | --- |
    | Two or more components that pass data or calls | `flowchart`: a box per component, arrows labelled with the action and numbered in order. Split the write and read paths when both exist. Mark later work with a dashed class |
    | New or changed tables, entities or messages | `erDiagram`: columns with type and key, and the relationships. Say when links are logical ids and not foreign keys |
    | A multi-step path with order, locks, transactions or retries | `sequenceDiagram`: one participant per component, with `alt` and `loop` blocks where the code branches or repeats |

    Draw from the code at HEAD, not from the spec or from memory. Every name, column and step must match the code. Put one sentence above each diagram that says what it shows. If no diagram earns its place, for example in a one-file fix, leave the section out. Quote labels that hold punctuation, and keep `erDiagram` attribute types to one plain word (`datetime2`). If you can render Mermaid locally, check that every block parses before you create the PR.

    **Local mode**: open the PR from a separate branch that has no tooling files. If `<branch>-pr` exists, run `git switch <branch>-pr`. Otherwise:

    ```bash
    git switch -c <branch>-pr origin/<default>
    ```

    Then copy the delivered files across and commit them:

    ```bash
    git restore --source=<branch> --staged --worktree -- . ':(exclude)openspec' ':(exclude).config/spec-deliver' ':(exclude,glob).claude/skills/openspec-*/**' ':(exclude).claude/commands/opsx' ':(exclude,glob).agents/skills/openspec-*/**' ':(exclude).agents/skills/.openspec-target' ':(exclude).github/workflows/spec-validation.yaml'
    ```

    ```bash
    git commit -m "<conventional commit summary of the change>"
    ```

    Push `<branch>-pr` and create the PR from it. Then run `git switch <branch>`, which brings the tooling files back. The gate ran on `<branch>`, so the evidence pack comment is the record.

    Merging stays with a human. Say so in your summary.

27. **Clean up**. Delivery is complete once the state file is gone:

    ```bash
    rm .config/spec-deliver/state.local.md
    ```

28. **Final summary**:

    ```
    ## Delivery complete: <change-name>

    **PR**: #<number>: <title>
    **Gate**: <final gate line>
    **Review**: <verdict>, <N> findings fixed, <K> deferred
    **Waiting on**: human PR review
    ```

    Suggest a new session for follow-up work, because this one carries the whole delivery in its context.
