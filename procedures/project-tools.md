# OpenSpec project tooling

Use the selected tool IDs to determine which generated files to show in the init summary. For local mode, add each selected tool's generated paths to `.git/info/exclude`.

| Tool ID | Generated paths |
| --- | --- |
| `claude` | `.claude/skills/openspec-*/` and `.claude/commands/opsx/` |
| `codex` | `.agents/skills/openspec-*/` and `.agents/skills/.openspec-target` |

## Project settings for the `claude` target

Merge `<plugin-root>/scaffolds/claude-settings.json` into `.claude/settings.local.json`. Append to the `permissions` lists and preserve existing rules and keys. Add one `Bash(<command>:*)` allow rule per verify command, such as `Bash(npm test:*)`.

Run `git check-ignore -q .claude/settings.local.json`. If the path is visible to Git, add it to `.gitignore` or to `.git/info/exclude` in local mode. Show the user the rules you added and have them accept the trust dialog in an interactive session before relying on those rules. Preserve the `ask` rules for pushes, PRs and comments. If the active approval policy blocks writing personal settings, show the user the rules and ask them to approve the write.

The `codex` target uses the session sandbox and approval policy. It requires no project settings for Spec Deliver.
