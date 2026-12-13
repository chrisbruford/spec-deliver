# Running Spec Deliver in Codex

These instructions apply when a Spec Deliver skill runs in Codex. Use the user's invocation text for arguments. Use Codex's shell and file tools wherever the shared skill names a Claude Code tool. For required decisions, use the available user input tool or ask in chat and wait for an explicit answer.

## Locate the bundled files

Take the absolute path of the loaded `skills/<skill>/SKILL.md` from the session's skill list. The plugin root is two directories above the skill's directory. Resolve gate calls to `"<plugin-root>/bin/spec-deliver-gate"` and run them from the target repository. Run the gate or adapter from the installed plugin's path, even when the target repository has its own scripts with similar names.

To use an OpenSpec skill, read its instructions and follow them in this session with the selected change name or idea. OpenSpec 1.12 writes these files under `.agents/skills/`:

| Step | Skill directory |
| --- | --- |
| Explore | `openspec-explore` |
| Propose | `openspec-propose` |
| Archive | `openspec-archive-change` |

If those skills are missing from a project already set up for Claude Code, run `openspec init --tools codex --profile core` from the project. Codex can then read the files directly, including during the current session.

## Run delivery or review

The adapter executes the bundled JavaScript workflow with the supplied responses. It returns the next batch of work or the final result. Codex executes that work under its active session permissions.

1. Create a private temporary directory for the run. Create `run.json` with `workflow` set to `deliver` or `review`, `args` set to the object specified by the calling skill, and `responses` set to `{}`. Keep the file outside the working tree and keep `args` fixed for the run. Use a new file for each invocation, including each sign-off group and each QA fix. For a standalone review, the `ponytail` option requires the matching skill to be available to Codex subagents.
2. From the target repo, run `node "<plugin-root>/scripts/codex-workflow.mjs" "<temp-dir>/run.json"`. The response contains `requests` or `result`. If the shell truncates a large batch, redirect the JSON to a temporary file and read it one request at a time.
3. For a request with `gateArgs`, run the bundled gate yourself with those arguments in the target repo. Capture the actual exit status, the verbatim last line as `resultLine` and the last 30 lines as `tail`. Wait for longer commands to finish. Use Codex's normal approval flow when needed and record an actual failure if it is blocked.
4. For all other requests, start a **fresh Codex subagent** with the request's `prompt` and `schema`. If it has a `role`, tell the subagent to read the role file at that path under the plugin root and follow its instructions. Adapt references to Claude tools to Codex's equivalent tools. Keep the output in the requested JSON schema. Only a `test-writer` or `implement` request may edit or commit in the main working tree, and each must finish before dispatching the next request. Reviewers and verifiers may read the code and run the requested checks. Tell all subagents to use the target repository and never push or open a PR. Run a batch of read-only requests in parallel within the client's subagent limit. Wait for and close each finished agent so queued requests can start. Use the models available in your Codex session.
5. Add each response under its exact request `id` in `responses` and rerun the adapter. Enter the gate's actual output and the subagent's JSON response. For a failed subagent, retry only when you can do so safely. For a writer that stopped after changing the worktree, surface the state and follow the delivery skill's stop handling before running another writer. Record `null` for an unresolved failed request so the workflow can report the failure. If the adapter rejects the shape of a response, correct it against the original output or ask the subagent for valid JSON. Keep earlier accepted replies. The adapter uses them to reach the next request without repeating completed work.
6. Once the adapter returns `result`, return to the calling skill and follow its result handling. For a review with missing coverage, replace the relevant lens replies with fresh replies and remove later verification replies before advancing again. A changed set of findings requires fresh verification.

Codex runs this loop in the active session. The workflow's agent and retry limits still apply. `--max-output-tokens` is available in Claude Code only.

## Resume and approvals

Resume with `$spec-deliver:spec-deliver`. Reconcile the state file and commits with the shared skill before dispatching work. If an earlier agent may still be working, wait for it or stop it before launching a replacement. The gate's status and approved commits control which work still needs to run. When resuming at QA or verification with no saved conformance result, rerun `deliver` with the approved groups to recover it. The workflow skips groups that the gate already recorded as green. For `--signoff`, confirm the user's sign-off for the last delivered group before proceeding when the prior answer is unavailable.

Confirm the user's approval at the shared skill's spec, amendment, test fix, and sign-off checkpoints. Use explicit authorization for a push, PR creation, or evidence comment. Ask before sending anything outside that authorization. The active Codex sandbox and approval policy cover commands and file access.
