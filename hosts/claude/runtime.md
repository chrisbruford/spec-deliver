# Spec Deliver in Claude Code

The entry point supplies the installed plugin root and invocation text. Use `/spec-deliver:` as the command prefix and `claude` as the default OpenSpec tool ID. The delivery and review prerequisite is Claude Code with dynamic workflows enabled.

## Tools and permissions

- Run one command per Bash call, with no `;`, `&&` or pipes. The plugin's allow rules match single commands. Use the Read and Glob tools for files. One denied command does not mean Bash is unavailable. Try a permitted single command or another available tool.
- Run `spec-deliver-gate` by name. Claude Code adds the installed plugin's `bin/` to the Bash tool's path and the project's permissions match the bare command. For a gate command denied by the auto mode classifier, `/auto-mode-setup` can describe it as the repo's local test gate.
- Use `AskUserQuestion` at the shared procedure's decision points. If it is unavailable, ask in chat and wait for a reply. The user approves the spec and other human checkpoints. A Workflow permission prompt authorizes the tool call and does not serve as spec approval.
- Use the Skill tool for OpenSpec with the selected idea or change name. The explore, propose and archive skills are `opsx:explore`, `opsx:propose` and `opsx:archive`.

## Run and resume a workflow

Check that the Workflow tool is available before delivery or review. If it is missing, ask the user to enable Dynamic workflows in `/config` or check whether their admin set `disableWorkflows`.

1. Start a native Workflow with the saved name `spec-deliver:deliver` or `spec-deliver:review` and the argument object from the shared procedure. Pass `maxOutputTokens` if supplied. Tell the user that `/workflows` shows progress.
2. Once the run starts, **end your turn**. On completion, use the notification and result for that run and continue at the waiting step of the shared procedure. A started, paused or pending run has yet to produce a result. Avoid polling or starting a second run while waiting.
3. On a resumed invocation, first reconcile the existing run for the same repo, branch, workflow and arguments using the session's run information or `/workflows`. If it is still running, wait for it. If it is paused, resume that run. If the session was closed, reopen it with `claude --resume` and relaunch the same interrupted run to reuse saved results. If the runtime reports `nothing to resume`, confirm that the prior workers have stopped before starting a new workflow from Git and the state file. If the active run cannot be identified, ask the user to check `/workflows` before dispatching workers.
4. Use the returned workflow result. If reading the native output file, decode its `.result` JSON string with `jq '.result | fromjson'`. Keep the decoded result for the shared procedure.

For review gaps, use the Agent tool with `spec-deliver:<lens>-reviewer` or `spec-deliver:qa-code-reviewer` for `qa`. Give the reviewer the unresolved coverage and suite execution requirements. Use `spec-deliver:finding-verifier` for any new Critical, High and Medium findings and carry verified outcomes into the report.
