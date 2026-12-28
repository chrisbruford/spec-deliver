#!/usr/bin/env bash
# Regression checks for defects that live in skill text, where no runtime test can reach them.
set -u
cd "$(dirname "$0")/.." || exit 1
fail=0
check() { # check <description> <command...>
  local desc=$1; shift
  if "$@" >/dev/null 2>&1; then echo "ok   - $desc"; else echo "FAIL - $desc"; fail=1; fi
}
absent() { ! grep -qE "$1" "$2"; }

S=procedures/spec-deliver.md
P=procedures/parallel-review.md
CLAUDE_RUNTIME=hosts/claude/runtime.md

check "archive detection does not quote its glob" absent 'test -d "openspec/changes/archive/\*' "$S"
check "state file is not updated after it is deleted" absent 'Update state file.*phase: complete' "$S"
check "a branch is created before work starts" grep -q 'git switch -c' "$S"
check "--skip-explore still creates the branch and state file" grep -q 'skip only step 10' "$S"
check "delivery refuses to run on the default branch" grep -qi 'never.*default branch' "$S"
check "resume handles delivering with all tasks ticked" grep -qE '\| delivering +\| All tasks \[x\]' "$S"
check "QA fixes are committed" grep -qi 'commit the QA fixes' "$S"
check "archive output is committed" grep -qi 'commit the archive' "$S"
check "reviewer subagent types are plugin-prefixed" grep -q '`spec-deliver:qa-code-reviewer`' "$CLAUDE_RUNTIME"
check "every reviewer defines the shared severity scale" bash -c 'for f in agents/*-reviewer.md; do grep -q "^## Severity Scale" "$f" || exit 1; done'

# No retired dependency may survive outside the migration notes.
# init must still name the old schema, so that it can leave the directory in place.
check "no references to retired tools" bash -c '! grep -rnIiE "ralph|tracey|opsx:verify|agent team" . --exclude-dir=.git --exclude-dir=node_modules --exclude=MIGRATION.md --exclude=skill-lint.sh | grep -v "schemas/spec-driven-tracey"'
check "the approval commit carries the trailer the gate needs" grep -q 'Spec-Approved: <change-name>' "$S"
check "Claude ends its turn after starting the workflow" grep -q 'end your turn' "$CLAUDE_RUNTIME"
check "Claude checks for a pending run before dispatching workers" grep -q 'If it is still running, wait for it' "$CLAUDE_RUNTIME"
# Runs the gate runner's own wait condition on the ways that a background command's output ends.
# shellcheck disable=SC2016 # the backticks are Markdown
WAIT=$(sed -n 's/^`until \(.*\); do sleep 5; done; .*`$/\1/p' agents/gate-runner.md)
stops() { # stops <output>: does the wait end on this output?
  local out status
  out=$(mktemp); printf '%b' "$1" >"$out"
  bash -c "${WAIT//<output file>/$out}"; status=$?
  rm -f "$out"; return "$status"
}
waits() { ! stops "$1"; }
check "the gate runner waits for a gate that outlasts the shell timeout" test -n "$WAIT"
check "the wait ends at the result line" stops 'ok 1\nGATE task PASS group=1\n'
check "the wait ends when Claude Code adds the exit code" stops 'GATE task PASS group=1\n\n[exited with code 0]'
check "the wait ends when a wrapper prints after the result line" stops 'GATE task PASS group=1\n15:27\n\n[exited with code 0]\n'
check "the wait ends when the gate stops with no result line" stops 'command not found\n\n[exited with code 127]'
check "the wait goes on while the tests run" waits 'ok 1\nok 2\n'
check "the wait goes on after a test prints a result line" waits 'GATE task PASS group=1\nok 2\n'
check "the gate runner reports the result line and not the exit code line" grep -q 'the last line of the output that starts with `GATE`' agents/gate-runner.md
check "the final gate runs in the main session" grep -q 'Do not delegate it' "$S"
check "the licence the manifest claims exists" grep -q "MIT License" LICENSE
check "plugin manifest points at the new repo" grep -q 'chrisbruford/spec-deliver' .claude-plugin/plugin.json

# Found by reading the skills as a model would. Each of these dead-ended or corrupted a run.
I=procedures/init.md
TOOLS=procedures/project-tools.md
C=scaffolds/claude-settings.json
check "the review report is committed before the clean-tree gate" grep -q 'always commit the review report' "$S"
check "the local report name cannot contain a slash" grep -qi 'replacing `/` with `-`' "$P"
check "resume returns to the change branch" grep -q 'git switch <branch>' "$S"
check "a different change does not resume an old state file" grep -qi 'names a different change' "$S"
check "resume without a valid approval goes back to Phase 3" grep -qi 'not an ancestor of HEAD' "$S"
check "quick resume recovers the criteria from the approval commit" grep -q 'git show -s --format=%b' "$S"
check "quick handles repos with no test command" grep -qi 'no `test` line' "$S"
check "high-risk asks for sign-off on the last group too" grep -qi 'every group, including the last' "$S"
check "init documents the OpenSpec tool files" grep -q '.claude/commands/opsx/' "$TOOLS"
check "the branch step is single commands, with no pipe" absent 'symbolic-ref.*\|' "$S"
check "the PR step checks for an existing PR" grep -q 'gh pr view' "$S"
check "red log paths work in a worktree" absent '\.git/spec-deliver/' "$S"
check "the workflow finds the red log through git" absent '\.git/spec-deliver/' workflows/deliver.js
for rule in 'git switch' 'git branch' 'git symbolic-ref' 'openspec'; do
  check "settings allow $rule" grep -q "Bash($rule:\*)" "$C"
done
check "settings allow removing the state file" grep -q 'Bash(rm .config/spec-deliver/state.local.md)' "$C"
# .claude/ is a protected directory: writes there are refused unattended and prompt interactively.
check "nothing the plugin writes at run time lives in .claude" bash -c '! grep -rnE "\.claude/(spec-deliver|review-)" procedures hosts bin workflows scaffolds README.md'
# The first end-to-end run only passed because these were allowed by hand.
check "the skill needs no shell commands beyond the allow rules" absent 'command -v|test -[fd] |^ *ls -d' "$S"
check "the skill states the single-command rule" grep -q 'one command per shell call' "$S"
check "a denied command is not read as Bash being unavailable" grep -qi 'one denied command does not mean' "$CLAUDE_RUNTIME"
check "init ignores local state" grep -q '.config/spec-deliver/\*.local.\*' "$I"
check "creating a PR asks a human" grep -q 'Bash(gh pr create:\*)' "$C"

# Found in the first field runs (ems, infrastructure).
check "approval trailers use --trailer, so attribution cannot split them off" grep -q -- '--trailer "Spec-Approved: <change-name>"' "$S"
check "a wrong test is fixed forward, not by rewriting history" grep -q 'spec-deliver-gate test-fix' "$S"
check "the plan is checked against the gate before approval" grep -q 'spec-deliver-gate preflight' "$S"
check "the source plan is checked for drift before approval" grep -q 'git hash-object' "$S"
check "spec-deliver does not force every lens" absent '--all-lenses' "$S"
check "nothing calls the removed accept mode" bash -c "! grep -rnE \"spec-deliver-gate accept|gate\\('accept'\" procedures hosts workflows README.md"
check "init writes permissions to personal settings" grep -q '.claude/settings.local.json' "$TOOLS"
check "init offers to keep tooling out of the repo" grep -q '.git/info/exclude' "$I"
check "init states the single-command rule" grep -q 'one command per shell call' "$I"
check "settings do not allow git rm" absent 'git rm' "$C"

# Found in the add-mutation-tests field run (ems).
check "the approval subject passes Conventional Commits" absent '"spec: approve' "$S"
check "the plan says tests that pass today are no-test" grep -q 'mutation-killing' "$S"
check "a test fix in a group with no red step reruns it as no-test" grep -qF 'set to `no-test`' "$S"
check "the evidence pack quotes each Gate: command log" grep -q 'evidence.log' "$S"

# Found reviewing the ems bitemporal store PR: prose alone did not show the data flow or the entities.
check "the PR body draws the change before the evidence" grep -q '## How it fits together' "$S"
check "PR diagrams are drawn from the code" grep -q 'Draw from the code at HEAD' "$S"
# The same PR body told the story of the delivery (gate, review findings) instead of the end state.
check "the PR body describes the end state" grep -q 'The body describes the end state' "$S"
check "the PR body is not built from the evidence pack" absent 'Build the body from the evidence pack' "$S"
check "evidence outside the diff goes to a PR comment" grep -q 'gh pr comment <number> --body-file' "$S"
check "settings ask before commenting on a PR" grep -q 'Bash(gh pr comment:\*)' "$C"

# Found delivering ems EMS-74: four spec corrections waited for archive, so every review judged the code against a wrong spec.
W=procedures/workflow-reference.md
check "a correction amends the spec with its own trailer" grep -q -- '--trailer "Spec-Amended: <change-name>"' "$S"
check "the gate checks an amendment as soon as it is committed" grep -q 'spec-deliver-gate amend' "$S"
check "an amendment needs the user's approval" grep -qi 'Approve this amendment' "$S"
check "corrections are not deferred to archive or a second approval" absent 'approve it again|at archive' "$S"
check "the evidence pack names the amendments" grep -q '## Spec amendments' "$S"
check "the workflow reference lists the amendment trailer" grep -q 'Spec-Amended: <change>' "$W"
check "the workflow reference lists the amend mode" grep -qF '| `amend` |' "$W"

exit $fail
