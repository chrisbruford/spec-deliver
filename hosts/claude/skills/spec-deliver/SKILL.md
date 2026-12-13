---
name: spec-deliver
description: "Take a change from idea to pull request: short spec, human approval, test-first delivery checked by a deterministic gate, specialist review, and an evidence pack. Use when the user wants to build a feature or fix through to a PR. Detects when a project has .config/spec-deliver/verify."
argument-hint: "<idea or change-name> [--quick] [--high-risk] [--signoff] [--skip-explore] [--max-output-tokens N]"
---

Use `${CLAUDE_PLUGIN_ROOT}` as the installed plugin root. Resolve the links from `${CLAUDE_SKILL_DIR}`. Use `$ARGUMENTS` as the invocation text.

Read the [runtime binding](../../runtime.md) and follow the [shared procedure](../../../../procedures/spec-deliver.md).
