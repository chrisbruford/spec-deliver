---
name: parallel-review
description: "Multi-lens code review. Runs specialist reviewers in parallel (qa, adversarial, security, tests, plus concurrency, observability, contract and ops when the diff warrants them), checks every finding against the code, then dedups and ranks."
argument-hint: "[base] [--change <name>] [--all-lenses]"
---

Use `${CLAUDE_PLUGIN_ROOT}` as the installed plugin root. Resolve the links from `${CLAUDE_SKILL_DIR}`. Use `$ARGUMENTS` as the invocation text.

Read the [runtime binding](../../runtime.md) and follow the [shared procedure](../../../../procedures/parallel-review.md).
