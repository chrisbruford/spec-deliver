---
name: parallel-review
description: "Multi-lens code review. Runs specialist reviewers in parallel (qa, adversarial, security, tests, plus concurrency, observability, contract and ops when the diff warrants them), checks every finding against the code, then dedups and ranks."
argument-hint: "[base] [--change <name>] [--all-lenses]"
---

Use the absolute path of this installed entry at `hosts/codex/skills/parallel-review/SKILL.md`. Resolve the plugin root as `../../../..` from this entry's directory and resolve both links from the same directory. Use the user's invocation text as the arguments.

Read the [runtime binding](../../runtime.md) and follow the [shared procedure](../../../../procedures/parallel-review.md).
