#!/usr/bin/env bash
# Behaviour tests for bin/spec-deliver-gate. Each case runs against a throwaway git repo.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
GATE="$ROOT/bin/spec-deliver-gate"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
PASSED=0
FAILED=0

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

ok() { PASSED=$((PASSED + 1)); echo "ok   - $1"; }
bad() { FAILED=$((FAILED + 1)); echo "FAIL - $1"; [ -n "${2:-}" ] && echo "$2" | sed 's/^/       /'; }

# expect <exit-code> <text-in-result-line> <description> -- <gate args...>
expect() {
  local want=$1 text=$2 desc=$3; shift 4
  local out code last
  out=$("$GATE" "$@" 2>&1); code=$?
  last=$(printf '%s\n' "$out" | tail -1)
  if [ "$code" = "$want" ] && [[ "$last" == GATE\ * ]] && [[ "$last" == *"$text"* ]]; then
    ok "$desc"
  else
    bad "$desc" "wanted exit $want with '$text', got exit $code: $last"
  fi
}

commit() { git add -A && git commit -q --no-verify "$@"; }

# A Node repo with a passing baseline and an approval commit. Sets $APPROVED.
node_repo() {
  local dir="$WORK/$1"
  mkdir -p "$dir" && cd "$dir" || exit 1
  git init -q -b main
  mkdir -p .config/spec-deliver openspec/changes/c/specs/cap
  cat > .config/spec-deliver/verify <<'V'
# label: command
test: node --test
V
  echo 'exports.add = (a, b) => a + b' > math.js
  cat > math.test.js <<'T'
const { test } = require('node:test'); const assert = require('node:assert')
const { add } = require('./math')
test('add', () => assert.equal(add(1, 2), 3))
T
  echo 'The system SHALL multiply.' > openspec/changes/c/specs/cap/spec.md
  echo 'Multiply in math.js.' > openspec/changes/c/design.md
  cat > openspec/changes/c/tasks.md <<'T'
## 1. Multiply

- [ ] 1.1 Add multiply
- [ ] 1.2 Export it

## 2. Docs (no-test)

- [ ] 2.1 Describe multiply
T
  commit -m base
  git commit -q --no-verify --allow-empty -m 'approve' -m 'Spec-Approved: c'
  APPROVED=$(git rev-parse HEAD)
}

# Commits a failing test for group 1. Red-For trailer unless told otherwise.
red_commit() {
  cat > mul.test.js <<'T'
const { test } = require('node:test'); const assert = require('node:assert')
const { mul } = require('./math')
test('mul', () => assert.equal(mul(2, 3), 6))
T
  commit -m 'test: mul' -m "Red-For: ${1:-1}"
}

implement() {
  echo 'exports.mul = (a, b) => a * b' >> math.js
  commit -m 'feat: mul'
}

# Drives group 1 through red and task.
green_group() {
  red_commit
  "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
  implement
  "$GATE" task --approved "$APPROVED" --group 1 --change c >/dev/null
}

# --- input validation ---------------------------------------------------------

node_repo input
expect 2 'ERROR' 'unknown mode is rejected' -- bogus --approved "$APPROVED"
expect 2 'ERROR' 'group ids cannot carry shell or regex syntax' -- status --approved "$APPROVED" --group '1$(id)'
expect 2 'not-approved' 'a commit without Spec-Approved is refused' -- baseline --approved "$(git rev-parse HEAD~1)"
expect 2 'ERROR' 'a missing --approved is refused' -- baseline

git checkout -q -b other HEAD~1
git commit -q --no-verify --allow-empty -m 'elsewhere'
expect 2 'not-ancestor' 'an approval outside the branch history is refused' -- baseline --approved "$APPROVED"
git checkout -q main

node_repo noverify
git rm -q .config/spec-deliver/verify
git commit -q --no-verify -m 'drop verify' -m 'Spec-Approved: c'
expect 2 'no-verify-file' 'an approved commit with no verify file is refused' -- baseline --approved "$(git rev-parse HEAD)"

# --- baseline ----------------------------------------------------------------

node_repo baseline
expect 0 'PASS' 'baseline passes on a clean green tree' -- baseline --approved "$APPROVED"
echo dirt > dirt.txt
expect 1 'dirty-tree' 'baseline fails on a dirty tree' -- baseline --approved "$APPROVED"
rm dirt.txt
echo state > .config/spec-deliver/state.local.md
expect 0 'PASS' 'the state file does not count as dirt' -- baseline --approved "$APPROVED"
rm .config/spec-deliver/state.local.md
echo 'exports.add = () => 0' > math.js
commit -m broke
expect 1 'verify-failed' 'baseline fails when verify commands fail' -- baseline --approved "$APPROVED"

# --- red ---------------------------------------------------------------------

node_repo red-ok
red_commit
expect 0 'PASS' 'red passes when the new test fails' -- red --approved "$APPROVED" --group 1
[ -s "$(git rev-parse --absolute-git-dir)/spec-deliver/1.red.log" ] && ok 'red keeps its failure log' || bad 'red keeps its failure log'

node_repo red-already-green
echo 'exports.mul = (a, b) => a * b' >> math.js
commit -m 'feat: mul'
red_commit
expect 1 'passes-at-red' 'a test passing at red stops the run' -- red --approved "$APPROVED" --group 1

node_repo red-no-trailer
expect 1 'no-red-commit' 'red fails without a Red-For commit' -- red --approved "$APPROVED" --group 1

node_repo red-no-tests
echo notes > notes.txt
commit -m 'not a test' -m 'Red-For: 1'
expect 1 'no-test-files' 'a red commit touching no test file fails' -- red --approved "$APPROVED" --group 1

node_repo red-moved-on
red_commit
implement
expect 1 'head-not-red' 'red must run at the red commit' -- red --approved "$APPROVED" --group 1

node_repo red-prefix
red_commit 10
expect 1 'no-red-commit' 'group 1 does not match the trailer of group 10' -- red --approved "$APPROVED" --group 1

# --- task --------------------------------------------------------------------

node_repo task-ok
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null; implement
expect 0 'PASS' 'task passes after a real red to green' -- task --approved "$APPROVED" --group 1

node_repo task-unchecked
red_commit; implement
expect 1 'red-not-checked' 'task needs a checked red commit' -- task --approved "$APPROVED" --group 1

node_repo task-failing
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
echo 'exports.mul = () => 0' >> math.js; commit -m 'wrong'
expect 1 'verify-failed' 'task fails when tests still fail' -- task --approved "$APPROVED" --group 1

node_repo task-test-edit
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
sed -i.bak 's/6/0/' mul.test.js && rm mul.test.js.bak
echo 'exports.mul = () => 0' >> math.js; commit -m 'cheat'
expect 1 'test-edited' 'tampering: weakening the test fails even though tests pass' -- task --approved "$APPROVED" --group 1

node_repo task-test-delete
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
git rm -q mul.test.js; commit -m 'cheat'
expect 1 'test-edited' 'tampering: deleting the test fails' -- task --approved "$APPROVED" --group 1

node_repo task-verify-edit
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
echo 'test: true' > .config/spec-deliver/verify; commit -m 'cheat'
expect 1 'protected-path' 'tampering: editing the verify file fails' -- task --approved "$APPROVED" --group 1

node_repo task-weak-verify
cat > .config/spec-deliver/verify <<'V'
test: node --test
protect: ^locked/
V
commit -m config
git commit -q --no-verify --allow-empty -m 'approve' -m 'Spec-Approved: c'
APPROVED=$(git rev-parse HEAD)
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
echo 'test: true' > .config/spec-deliver/verify; commit -m cheat
expect 1 'verify-failed' 'tampering: commands come from the approved commit, not HEAD' -- task --approved "$APPROVED" --group 1

node_repo task-test-rename
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
git mv mul.test.js mul-notes.txt; commit -m cheat
expect 1 'test-edited' 'tampering: renaming a test out of the test pattern fails' -- task --approved "$APPROVED" --group 1

node_repo task-spec-rename
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
git mv openspec/changes/c/specs/cap/spec.md old-spec.md; implement
expect 1 'protected-path' 'tampering: moving the approved spec away fails' -- task --approved "$APPROVED" --group 1

node_repo task-spec-edit
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
echo 'weaker' >> openspec/changes/c/specs/cap/spec.md; implement
expect 1 'protected-path' 'tampering: editing the approved spec fails' -- task --approved "$APPROVED" --group 1

node_repo task-ci-edit
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
mkdir -p .github/workflows; echo x > .github/workflows/ci.yml; implement
expect 1 'protected-path' 'tampering: editing CI fails' -- task --approved "$APPROVED" --group 1

node_repo task-runner-config
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
echo 'module.exports = {}' > jest.config.js; implement
expect 1 'protected-path' 'tampering: editing test runner config fails' -- task --approved "$APPROVED" --group 1

node_repo task-dirty
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null; implement
echo extra >> math.js
expect 1 'dirty-tree' 'task fails on uncommitted work' -- task --approved "$APPROVED" --group 1

# --- no-test and refactor groups ---------------------------------------------

node_repo notest
echo docs > README.md; commit -m docs
expect 0 'PASS' 'a no-test group skips red but runs verify commands' -- task --approved "$APPROVED" --group 2 --no-test docs

node_repo notest-fail
echo 'exports.add = () => 0' > math.js; commit -m broke
expect 1 'verify-failed' 'a no-test group still fails on broken verify commands' -- task --approved "$APPROVED" --group 2 --no-test docs

node_repo refactor
START=$(git rev-parse HEAD)
echo '// tidy' >> math.js; commit -m refactor
expect 0 'PASS' 'a refactor group passes with tests untouched' -- task --approved "$APPROVED" --group 2 --no-test refactor --since "$START"

node_repo refactor-test-edit
START=$(git rev-parse HEAD)
echo '// edit' >> math.test.js; commit -m refactor
expect 1 'test-edited' 'a refactor group fails if tests change' -- task --approved "$APPROVED" --group 2 --no-test refactor --since "$START"

# --- task acceptance ---------------------------------------------------------

node_repo accept
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null; implement
CHECKED=$(git rev-parse --short HEAD)
expect 0 "checked=$CHECKED" 'task reports the commit it checked' -- task --approved "$APPROVED" --group 1 --change c
[ "$(grep -c '^- \[x\]' openspec/changes/c/tasks.md)" = 2 ] && ok 'task ticks every task in the group' || bad 'task ticks every task in the group'
grep -q '^- \[ \] 2.1' openspec/changes/c/tasks.md && ok 'task leaves other groups alone' || bad 'task leaves other groups alone'
git log -1 --format=%B | grep -q '^Green-For: 1$' && ok 'task commits a Green-For trailer' || bad 'task commits a Green-For trailer'

node_repo accept-no-section
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null; implement
sed -i.bak 's/^## 1\. /## 9. /' openspec/changes/c/tasks.md && rm openspec/changes/c/tasks.md.bak; commit -m rename
expect 2 'no-group-section' 'task fails when tasks.md has no such group' -- task --approved "$APPROVED" --group 1 --change c

node_repo accept-quick
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null; implement
expect 0 'PASS' 'task works without a change for quick deliveries' -- task --approved "$APPROVED" --group 1

node_repo head-moved
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null; implement
REPORTED=$(git rev-parse HEAD~1)
expect 1 'head-moved' 'task refuses a head other than the one reviewed' -- task --approved "$APPROVED" --group 1 --head "$REPORTED"
expect 0 'PASS' 'task passes at the head that was reviewed' -- task --approved "$APPROVED" --group 1 --head "$(git rev-parse --short HEAD)"

node_repo notest-reason
expect 2 'missing-no-test-reason' 'a no-test task needs a reason' -- task --approved "$APPROVED" --group 2 --no-test

# --- status ------------------------------------------------------------------

node_repo status
expect 0 'state=none' 'status reports none' -- status --approved "$APPROVED" --group 1
red_commit
expect 0 'state=red-unchecked' 'status reports an unchecked red commit' -- status --approved "$APPROVED" --group 1
"$GATE" red --approved "$APPROVED" --group 1 >/dev/null
expect 0 'state=red' 'status reports a checked red commit' -- status --approved "$APPROVED" --group 1
implement
"$GATE" task --approved "$APPROVED" --group 1 --change c >/dev/null
expect 0 'state=green' 'status reports green' -- status --approved "$APPROVED" --group 1

node_repo status-forged
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null; implement
git commit -q --no-verify --allow-empty -m 'feat: done' -m 'Green-For: 1'
expect 1 'green-not-recorded' 'tampering: status refuses a Green-For that task did not write' -- status --approved "$APPROVED" --group 1

# --- final -------------------------------------------------------------------

accept_docs() {
  echo docs > README.md; commit -m docs
  "$GATE" task --approved "$APPROVED" --group 2 --change c --no-test 'docs only' >/dev/null
}

node_repo final-ok
green_group; accept_docs
expect 0 'PASS' 'final passes on a complete delivery' -- final --approved "$APPROVED" --change c

node_repo final-unticked
green_group
expect 1 'tasks-unticked' 'final fails with unticked tasks' -- final --approved "$APPROVED" --change c

node_repo final-open-red
green_group; accept_docs
git commit -q --no-verify --allow-empty -m 'test: more' -m 'Red-For: 3'
expect 1 'red-without-green' 'final fails on a red commit that never went green' -- final --approved "$APPROVED" --change c

node_repo final-window
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
sed -i.bak 's/6/0/' mul.test.js && rm mul.test.js.bak
echo 'exports.mul = () => 0' >> math.js; commit -m cheat
git commit -q --no-verify --allow-empty -m 'forged' -m 'Green-For: 1'
sed -i.bak 's/- \[ \]/- [x]/' openspec/changes/c/tasks.md && rm openspec/changes/c/tasks.md.bak; commit -m ticks
expect 1 'test-edited' 'tampering: final catches a test edit behind a forged Green-For' -- final --approved "$APPROVED" --change c

node_repo final-qa-test
green_group; accept_docs
echo '// qa' >> mul.test.js; commit -m 'qa: strengthen test'
expect 0 'PASS' 'a test changed after green, in QA, is allowed' -- final --approved "$APPROVED" --change c

node_repo final-no-reason
green_group
echo docs > README.md; commit -m docs
sed -i.bak 's/- \[ \]/- [x]/' openspec/changes/c/tasks.md && rm openspec/changes/c/tasks.md.bak; commit -m ticks
git commit -q --no-verify --allow-empty -m 'forged' -m 'Green-For: 2'
expect 1 'green-without-red' 'tampering: a green group with no red and no reason fails' -- final --approved "$APPROVED" --change c

node_repo final-forged-red
red_commit
implement
git commit -q --no-verify --allow-empty -m 'forged' -m 'Green-For: 1'
sed -i.bak 's/- \[ \]/- [x]/' openspec/changes/c/tasks.md && rm openspec/changes/c/tasks.md.bak; commit -m ticks
expect 1 'red-not-checked' 'tampering: final needs proof that red was checked' -- final --approved "$APPROVED" --change c

node_repo final-empty
expect 1 'nothing-delivered' 'final fails when nothing was delivered' -- final --approved "$APPROVED"

node_repo final-forged-green
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null; implement
sed -i.bak '/^## 2/,$d' openspec/changes/c/tasks.md; rm openspec/changes/c/tasks.md.bak
sed -i.bak 's/- \[ \]/- [x]/' openspec/changes/c/tasks.md && rm openspec/changes/c/tasks.md.bak
commit -m 'feat: done' -m 'Green-For: 1'
expect 1 'green-not-recorded' 'tampering: final refuses a Green-For that task did not write' -- final --approved "$APPROVED"

node_repo final-broken
green_group; accept_docs
echo 'exports.add = () => 0' > math.js; commit -m broke
expect 1 'verify-failed' 'final fails when verify commands fail' -- final --approved "$APPROVED" --change c

# --- repo-specific configuration ---------------------------------------------

node_repo custom-protect
cat > .config/spec-deliver/verify <<'V'
test: node --test
protect: ^locked/
test-files: \.check\.js$
V
commit -m config
git commit -q --no-verify --allow-empty -m 'approve' -m 'Spec-Approved: c'
APPROVED=$(git rev-parse HEAD)
mkdir -p .github/workflows; echo x > .github/workflows/ci.yml; commit -m 'allowed ci'
expect 0 'PASS' 'protect replaces the defaults at approval' -- baseline --approved "$APPROVED"
mkdir -p locked; echo x > locked/a; commit -m locked
expect 1 'protected-path' 'a custom protect pattern is enforced' -- task --approved "$APPROVED" --group 2 --no-test docs
git reset -q --hard HEAD~1
echo notes > a.check.js; commit -m 'custom test name' -m 'Red-For: 1'
expect 1 'passes-at-red' 'test-files pattern decides what counts as a test' -- red --approved "$APPROVED" --group 1

node_repo no-test-label
echo 'lint: true' > .config/spec-deliver/verify; commit -m config
git commit -q --no-verify --allow-empty -m 'approve' -m 'Spec-Approved: c'
APPROVED=$(git rev-parse HEAD)
red_commit
expect 2 'no-test-command' 'red needs a test command' -- red --approved "$APPROVED" --group 1

# --- found by adversarial review ----------------------------------------------

# Rewrites the verify file and approves it. Sets $APPROVED.
approve_verify() {
  printf '%s\n' "$@" > .config/spec-deliver/verify
  commit -m config
  git commit -q --no-verify --allow-empty -m 'approve' -m 'Spec-Approved: c'
  APPROVED=$(git rev-parse HEAD)
}

node_repo stdin-swallow
approve_verify 'test: cat >/dev/null' 'lint: false'
expect 1 'label=lint' 'a command reading stdin cannot swallow later checks' -- baseline --approved "$APPROVED"

node_repo bad-label
approve_verify 'test: node --test' 'type_check: false' 'Build: true'
expect 1 'label=type_check' 'labels with underscores or capitals still run' -- baseline --approved "$APPROVED"

node_repo no-space
approve_verify 'test:false'
expect 1 'verify-failed' 'a label with no space after the colon still runs' -- baseline --approved "$APPROVED"

node_repo bad-line
approve_verify 'test: node --test' 'npm run lint'
expect 2 'bad-verify-line' 'a line that is not label: command is an error' -- baseline --approved "$APPROVED"

node_repo bad-protect
approve_verify 'test: node --test' 'protect: ('
expect 2 'bad-pattern' 'an invalid protect pattern is an error, not a pass' -- baseline --approved "$APPROVED"

node_repo bad-test-files
approve_verify 'test: node --test' 'test-files: ('
expect 2 'bad-pattern' 'an invalid test-files pattern is an error, not a pass' -- baseline --approved "$APPROVED"

node_repo bad-since
echo '// edit' >> math.test.js; commit -m edit
expect 2 'bad-since' 'an unknown --since is an error, not a pass' -- task --approved "$APPROVED" --group 2 --no-test refactor --since deadbeef

node_repo unicode-protected
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
mkdir -p .github/workflows; echo x > .github/workflows/déploy.yml; implement
expect 1 'protected-path' 'non-ASCII paths cannot dodge protected patterns' -- task --approved "$APPROVED" --group 1

node_repo unicode-test
mkdir -p tests; echo a > tests/données.json; commit -m seed
git commit -q --no-verify --allow-empty -m 'approve' -m 'Spec-Approved: c'
APPROVED=$(git rev-parse HEAD)
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
echo b > tests/données.json; implement
expect 1 'test-edited' 'non-ASCII paths cannot dodge the test pattern' -- task --approved "$APPROVED" --group 1

node_repo no-implementation
printf 'impl.js\n' >> .gitignore; commit -m ignore
git commit -q --no-verify --allow-empty -m 'approve' -m 'Spec-Approved: c'
APPROVED=$(git rev-parse HEAD)
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
echo 'exports.mul = (a, b) => a * b' > impl.js
sed -i.bak "s#require('./math')#require('./impl')#" mul.test.js; rm mul.test.js.bak
git update-index --assume-unchanged mul.test.js
expect 1 'no-implementation' 'task needs a tracked change beyond the tests' -- task --approved "$APPROVED" --group 1

node_repo missing-runner
approve_verify 'test: no-such-runner-xyz'
red_commit
expect 2 'test-not-runnable' 'a missing test runner is not a red' -- red --approved "$APPROVED" --group 1

node_repo wide-red
mkdir -p tests; : > tests/a_test.js
i=0; while [ $i -lt 3000 ]; do : > "zz$i.txt"; i=$((i + 1)); done
commit -m 'wide' -m 'Red-For: 1'
expect 0 'PASS' 'a very wide red commit still finds its test file' -- status --approved "$APPROVED" --group 1
"$GATE" red --approved "$APPROVED" --group 1 | tail -1 | grep -q 'no-test-files' && bad 'a very wide red commit is not misread as having no tests' || ok 'a very wide red commit is not misread as having no tests'

node_repo local-files
echo r > .config/spec-deliver/review-x.local.md
expect 0 'PASS' 'local review files do not count as dirt' -- baseline --approved "$APPROVED"
git add -f .config/spec-deliver/review-x.local.md; commit -m oops
expect 0 'PASS' 'a committed local file is not a protected-path failure' -- task --approved "$APPROVED" --group 2 --no-test docs

node_repo accept-staged
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null; implement
echo '// unverified' >> math.js; git add math.js
expect 1 'dirty-tree' 'task refuses staged work' -- task --approved "$APPROVED" --group 1 --change c

node_repo accept-commit-fails
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null; implement
printf '#!/bin/sh\nexit 1\n' > .git/hooks/reference-transaction; chmod +x .git/hooks/reference-transaction
expect 2 'commit-failed' 'task reports a failed commit' -- task --approved "$APPROVED" --group 1 --change c
rm .git/hooks/reference-transaction
[ -z "$(git status --porcelain)" ] && ok 'a failed task commit leaves the tree clean' || bad 'a failed task commit leaves the tree clean' "$(git status --porcelain)"
[ ! -f "$(git rev-parse --absolute-git-dir)/spec-deliver/1.task" ] && ok 'a failed task commit leaves no record' || bad 'a failed task commit leaves no record'

node_repo indented-tasks
printf '## 1. Multiply\n\n- [ ] 1.1 Parent\n  - [ ] 1.1.1 Child\n' > openspec/changes/c/tasks.md; commit -m tasks
git commit -q --no-verify --allow-empty -m 'approve' -m 'Spec-Approved: c'
APPROVED=$(git rev-parse HEAD)
green_group
grep -q '^  - \[x\] 1.1.1' openspec/changes/c/tasks.md && ok 'task ticks indented tasks and keeps their indent' || bad 'task ticks indented tasks and keeps their indent'
expect 0 'PASS' 'final passes with indented tasks' -- final --approved "$APPROVED" --change c

node_repo group-ids
printf '## 1. A\n\n- [ ] a\n\n## 1.0 B\n\n- [ ] b\n\n## 01. C\n\n- [ ] c\n' > openspec/changes/c/tasks.md; commit -m tasks
git commit -q --no-verify --allow-empty -m 'approve' -m 'Spec-Approved: c'
APPROVED=$(git rev-parse HEAD)
green_group
[ "$(grep -c '^- \[x\]' openspec/changes/c/tasks.md)" = 1 ] && ok 'group ids compare as text, so 1 is not 01' || bad 'group ids compare as text, so 1 is not 01'

node_repo code-as-notest
red_commit; git reset -q --hard HEAD~1
echo docs > README.md; commit -m skip
"$GATE" task --approved "$APPROVED" --group 1 --change c --no-test skip >/dev/null
accept_docs
expect 1 'no-test-not-allowed' 'tampering: a code group cannot go green with --no-test' -- final --approved "$APPROVED" --change c

node_repo quick-notest
echo docs > README.md; commit -m skip
"$GATE" task --approved "$APPROVED" --group 1 --no-test skip >/dev/null
expect 1 'no-test-not-allowed' 'tampering: a quick delivery with a test command cannot skip red' -- final --approved "$APPROVED"

node_repo drop-group
green_group
sed -i.bak '/^## 2/,$d' openspec/changes/c/tasks.md; rm openspec/changes/c/tasks.md.bak; commit -m 'drop group 2'
expect 1 'group-not-delivered' 'tampering: deleting an undelivered group from tasks.md fails' -- final --approved "$APPROVED" --change c

node_repo delete-after-green
green_group; accept_docs
git rm -q mul.test.js; commit -m 'qa: delete'
expect 1 'test-deleted' 'tampering: deleting a group test after green fails' -- final --approved "$APPROVED" --change c

node_repo bad-red-trailer
green_group; accept_docs
git commit -q --no-verify --allow-empty -m 'open red' -m 'Red-For: .*'
expect 1 'bad-trailer' 'a regex in a Red-For trailer is rejected' -- final --approved "$APPROVED" --change c

node_repo status-base
expect 0 "base=$(git rev-parse --short "$APPROVED")" 'status reports the approval as the first base' -- status --approved "$APPROVED" --group 1
green_group
GREEN=$(git rev-parse --short HEAD)
expect 0 "base=$GREEN" 'status reports the last accepted group as the base' -- status --approved "$APPROVED" --group 2
echo docs > README.md; commit -m wip
expect 0 "base=$GREEN" 'the base survives commits made inside a group' -- status --approved "$APPROVED" --group 2

node_repo default-patterns
for f in conftest.py __mocks__/a.js fixtures/a.json e2e/a.cy.ts Tests/Helpers.cs; do
  mkdir -p "$(dirname "$f")"; echo x > "$f"; commit -m "$f" -m 'Red-For: 1'
  expect 1 'passes-at-red' "$f counts as a test file" -- red --approved "$APPROVED" --group 1
  git reset -q --hard HEAD~1
done

# --- found in field runs -------------------------------------------------------

# A NuGet lock file inside a test project changed when the code gained a package.
node_repo lockfile
mkdir -p App.Tests; echo '{}' > App.Tests/packages.lock.json; commit -m seed
git commit -q --no-verify --allow-empty -m 'approve' -m 'Spec-Approved: c'
APPROVED=$(git rev-parse HEAD)
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
echo '{"new":1}' > App.Tests/packages.lock.json; implement
expect 0 'PASS' 'a lock file inside a test project is not a test edit' -- task --approved "$APPROVED" --group 1
node_repo lockfile-red
mkdir -p App.Tests; echo '{}' > App.Tests/packages.lock.json; commit -m 'lock only' -m 'Red-For: 1'
expect 1 'no-test-files' 'a lock file alone is not a red commit' -- red --approved "$APPROVED" --group 1

# A test found wrong after red is fixed forward, never by rewriting history.
test_fix_commit() {
  echo '// fixed' >> mul.test.js
  commit -m 'test: fix mul' -m "Test-Fix-For: ${1:-1}"
}
node_repo test-fix
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
test_fix_commit
expect 0 'PASS' 'test-fix records a test-only fix after red' -- test-fix --approved "$APPROVED" --group 1
implement
expect 0 'PASS' 'task passes after a checked test fix' -- task --approved "$APPROVED" --group 1 --change c
accept_docs
expect 0 'PASS' 'final passes after a checked test fix' -- final --approved "$APPROVED" --change c

node_repo test-fix-unchecked
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
test_fix_commit; implement
expect 1 'test-fix-not-checked' 'tampering: an unchecked test fix does not unfreeze tests' -- task --approved "$APPROVED" --group 1

node_repo test-fix-code
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
echo '// code' >> math.js; test_fix_commit
expect 1 'not-a-test' 'a test fix may only touch tests' -- test-fix --approved "$APPROVED" --group 1

node_repo test-fix-launder
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
sed -i.bak 's/6/0/' mul.test.js && rm mul.test.js.bak; implement
test_fix_commit
expect 1 'test-edited' 'tampering: a test fix cannot launder an earlier test edit' -- test-fix --approved "$APPROVED" --group 1

node_repo test-fix-green
green_group; test_fix_commit
expect 1 'already-green' 'a green group takes no test fix' -- test-fix --approved "$APPROVED" --group 1

# The approved plan edits a protected path.
node_repo allow
approve_verify 'test: node --test' 'allow: ^\.github/workflows/deploy\.yml$'
expect 0 'PASS' 'an allow line is not run as a command' -- baseline --approved "$APPROVED"
mkdir -p .github/workflows; echo x > .github/workflows/deploy.yml; commit -m wiring
expect 0 'PASS' 'allow lets the plan edit one protected path' -- task --approved "$APPROVED" --group 2 --no-test wiring
echo x > .github/workflows/other.yml; commit -m more
expect 1 'protected-path' 'allow does not open other protected paths' -- task --approved "$APPROVED" --group 2 --no-test wiring

# A group with no red step proves itself with its own command, frozen at approval. Field run: mutation tests.
gate_repo() { # <name> <command>
  node_repo "$1"
  printf '## 1. Multiply\n\n- [ ] 1.1 Add multiply\n\n## 2. Kill mutants (no-test)\n\nGate: %s\n\n- [ ] 2.1 Add tests\n' "$2" > openspec/changes/c/tasks.md
  commit -m tasks
  git commit -q --no-verify --allow-empty -m approve -m 'Spec-Approved: c'
  APPROVED=$(git rev-parse HEAD)
}
gate_repo gate-cmd 'test -f proof && echo proved'
sed -i.bak 's/^Gate: .*/Gate: true/' openspec/changes/c/tasks.md && rm openspec/changes/c/tasks.md.bak; commit -m 'weaken gate'
expect 1 'evidence-failed' 'a failing Gate: command stops acceptance, even when edited after approval' -- task --approved "$APPROVED" --group 2 --change c --no-test mutants
expect 0 'PASS' 'a Gate: command runs only for its own group' -- task --approved "$APPROVED" --group 1 --change c --no-test other
echo x > proof; commit -m proof
expect 0 'PASS' 'a passing Gate: command allows acceptance' -- task --approved "$APPROVED" --group 2 --change c --no-test mutants
grep -q proved "$(git rev-parse --absolute-git-dir)/spec-deliver/2.evidence.log" && ok 'the Gate: command keeps its log' || bad 'the Gate: command keeps its log'

gate_repo gate-final 'test -f proof'
green_group; echo x > proof; commit -m proof
"$GATE" task --approved "$APPROVED" --group 2 --change c --no-test mutants >/dev/null
expect 0 'PASS' 'final passes when each Gate: command was checked' -- final --approved "$APPROVED" --change c

gate_repo gate-skip 'test -f proof'
green_group
"$GATE" task --approved "$APPROVED" --group 2 --no-test mutants >/dev/null
sed -i.bak 's/- \[ \] 2.1/- [x] 2.1/' openspec/changes/c/tasks.md && rm openspec/changes/c/tasks.md.bak; commit -m tick
expect 1 'evidence-not-checked' 'tampering: a group cannot skip its Gate: command' -- final --approved "$APPROVED" --change c

node_repo bad-allow
approve_verify 'test: node --test' 'allow: ('
expect 2 'bad-pattern' 'an invalid allow pattern is an error, not a pass' -- baseline --approved "$APPROVED"

# preflight runs before approval, on the working-tree verify file.
node_repo preflight
OUT=$("$GATE" preflight .github/workflows/deploy.yml src/a.js 2>&1)
[[ "$(tail -1 <<<"$OUT")" == 'GATE preflight PASS'*'protected=1' ]] && ok 'preflight counts protected paths' || bad 'preflight counts protected paths' "$OUT"
grep -qx 'protected: .github/workflows/deploy.yml' <<<"$OUT" && ok 'preflight names each protected path' || bad 'preflight names each protected path' "$OUT"
expect 0 'protected=0' 'preflight with no paths still runs verify' -- preflight
echo 'test: false' > .config/spec-deliver/verify
expect 1 'verify-failed' 'preflight reads the uncommitted verify file' -- preflight
echo 'allow: ^\.github/' >> .config/spec-deliver/verify; echo 'test: true' > .config/spec-deliver/verify; echo 'allow: ^\.github/' >> .config/spec-deliver/verify
expect 0 'protected=0' 'preflight applies allow' -- preflight .github/workflows/deploy.yml

expect 0 'version=' 'version needs no repo or approval' -- version

# --- spec amendments -----------------------------------------------------------

# A human-approved correction to the change's spec, proposal or design. Trailer names change c unless told otherwise.
amend_commit() {
  echo 'Multiply integers only.' >> openspec/changes/c/design.md
  commit -m 'docs(spec): amend design' -m "Spec-Amended: ${1:-c}"
}

node_repo amend-final
green_group; amend_commit; accept_docs
expect 0 'PASS' 'an amendment to design.md passes final against the first approval' -- final --approved "$APPROVED" --change c

node_repo amend-check
amend_commit
expect 0 'PASS' 'amend passes on a valid amendment' -- amend --approved "$APPROVED"
echo '// later' >> math.js; commit -m later
expect 1 'head-not-amendment' 'amend fails when HEAD is not an amendment' -- amend --approved "$APPROVED"

node_repo amend-spec-and-tasks
echo 'The system SHALL multiply integers.' >> openspec/changes/c/specs/cap/spec.md
echo 'Why: integers.' > openspec/changes/c/proposal.md
printf '\n## 3. Integers\n\n- [ ] 3.1 Reject floats\n' >> openspec/changes/c/tasks.md
commit -m 'docs(spec): amend' -m 'Spec-Amended: c'
expect 0 'PASS' 'an amendment may change specs, proposal and tasks.md' -- amend --approved "$APPROVED"

for path in mul.test.js .config/spec-deliver/verify openspec/specs/cap/spec.md math.js; do
  node_repo "amend-scope-${path//\//-}"
  mkdir -p "$(dirname "$path")"; echo '# extra' >> "$path"
  amend_commit
  expect 1 "protected-path path=$path" "an amendment that also changes $path fails amend" -- amend --approved "$APPROVED"
  green_group 2>/dev/null; accept_docs
  expect 1 "protected-path path=$path" "an amendment that also changes $path fails final" -- final --approved "$APPROVED" --change c
done

node_repo amend-no-trailer
green_group; accept_docs
echo 'Quietly different.' >> openspec/changes/c/design.md; commit -m 'docs: tweak'
expect 1 'protected-path path=openspec/changes/c/design.md' 'a design.md edit without the trailer still fails' -- final --approved "$APPROVED" --change c

node_repo amend-slipped
green_group; amend_commit
echo 'Slipped in.' >> openspec/changes/c/design.md; echo docs > README.md; commit -m 'docs: readme'
"$GATE" task --approved "$APPROVED" --group 2 --change c --no-test docs >/dev/null
expect 1 'protected-path path=openspec/changes/c/design.md' 'tampering: an edit to an amended file in a later code commit fails' -- final --approved "$APPROVED" --change c

node_repo amend-other-change
green_group; amend_commit other
expect 1 'head-not-amendment' 'amend refuses a trailer naming another change' -- amend --approved "$APPROVED"
accept_docs
expect 1 'protected-path path=openspec/changes/c/design.md' 'a Spec-Amended trailer naming another change does not count' -- final --approved "$APPROVED" --change c

node_repo amend-mid-group
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null
echo 'The system SHALL multiply integers.' >> openspec/changes/c/specs/cap/spec.md
commit -m 'docs(spec): amend spec' -m 'Spec-Amended: c'
implement
expect 0 'PASS' 'an amended spec between red and green is not a test edit' -- task --approved "$APPROVED" --group 1 --change c

node_repo amend-add-group
green_group
printf '\n## 3. Integers\n\n- [ ] 3.1 Reject floats\n' >> openspec/changes/c/tasks.md
amend_commit; accept_docs
sed -i.bak 's/- \[ \] 3.1/- [x] 3.1/' openspec/changes/c/tasks.md && rm openspec/changes/c/tasks.md.bak; commit -m tick
expect 1 'group-not-delivered group=3' 'a group an amendment adds must be delivered' -- final --approved "$APPROVED" --change c
echo '// floats' >> math.js; commit -m floats
"$GATE" task --approved "$APPROVED" --group 3 --change c --no-test 'not really' >/dev/null
expect 1 'no-test-not-allowed group=3' 'a group an amendment adds is checked as usual' -- final --approved "$APPROVED" --change c

node_repo amend-drop-group
green_group; accept_docs
sed -i.bak '/^## 1/,/^## 2/{/^## 2/!d;}' openspec/changes/c/tasks.md; rm openspec/changes/c/tasks.md.bak
sed -i.bak 's/^## 2\. Docs (no-test)/## 2. Docs/' openspec/changes/c/tasks.md; rm openspec/changes/c/tasks.md.bak
amend_commit
expect 0 'PASS' 'an amendment cannot undo a delivered group or its no-test kind' -- final --approved "$APPROVED" --change c

node_repo amend-drop-undelivered
green_group
sed -i.bak '/^## 2/,$d' openspec/changes/c/tasks.md; rm openspec/changes/c/tasks.md.bak
amend_commit
expect 1 'group-not-delivered group=2' 'an amendment cannot drop an approved group' -- final --approved "$APPROVED" --change c

node_repo amend-gate-line
printf '\n## 3. Kill mutants (no-test)\n\nGate: test -f proof\n\n- [ ] 3.1 Add tests\n' >> openspec/changes/c/tasks.md
amend_commit
expect 1 'evidence-failed' 'a Gate: line an amendment adds is run' -- task --approved "$APPROVED" --group 3 --change c --no-test mutants

node_repo amend-merge
green_group; amend_commit; accept_docs
git checkout -q -b side HEAD~1; echo '// side' >> math.js; commit -m side; git checkout -q main
git merge -q --no-ff --no-edit side >/dev/null
expect 0 'PASS' 'a clean merge after an amendment passes final' -- final --approved "$APPROVED" --change c
git checkout -q side; echo '// more' >> math.js; commit -m more; git checkout -q main
git merge -q --no-ff --no-commit side >/dev/null 2>&1; echo 'Hidden.' >> openspec/changes/c/design.md; git add -A; git commit -q --no-verify -m merge
expect 1 'protected-path path=openspec/changes/c/design.md' 'tampering: a design.md edit hidden in a merge fails' -- final --approved "$APPROVED" --change c

node_repo amend-after-revert
green_group
echo 'Oops.' >> openspec/changes/c/design.md; commit -m oops
git revert --no-edit HEAD >/dev/null
amend_commit; accept_docs
expect 0 'PASS' 'a reverted edit does not block a later amendment of the same file' -- final --approved "$APPROVED" --change c

node_repo amend-on-top-of-edit
green_group
echo 'Unapproved.' >> openspec/changes/c/design.md; commit -m 'docs: tweak'
amend_commit
expect 1 'protected-path path=openspec/changes/c/design.md' 'tampering: an amendment cannot bless an earlier unapproved edit the user never saw' -- amend --approved "$APPROVED"
# The skill's recovery: undo the amendment, put the file back as approved, amend again.
git reset -q --hard HEAD~1
git checkout -q "$APPROVED" -- openspec/changes/c/design.md; commit -m 'docs: restore approved design'
amend_commit
expect 0 'PASS' 'an amendment made after restoring the approved file passes' -- amend --approved "$APPROVED"

node_repo amend-revert
green_group; accept_docs
echo 'Oops.' >> openspec/changes/c/design.md; commit -m oops
git revert --no-edit HEAD >/dev/null
expect 0 'PASS' 'a reverted design.md edit still passes, as before' -- final --approved "$APPROVED" --change c

# --- merging the base branch ---------------------------------------------------

# Merges a base-branch commit with message $1 into main. Its later date makes it the newest
# commit in a plain git log, so a walk that is not first-parent picks it first.
merge_base_commit() {
  git checkout -q -B upstream "$(git rev-list --max-parents=0 HEAD)"
  echo upstream >> upstream.txt; git add upstream.txt
  GIT_AUTHOR_DATE="2090-01-01 00:00 +0000" GIT_COMMITTER_DATE="2090-01-01 00:00 +0000" git commit -q --no-verify -m "$1"
  git checkout -q main
  git merge -q --no-ff --no-edit upstream >/dev/null
}

# GitHub copies each branch commit's message into a squash commit's body.
SQUASH='feat: another change (#12)

* test: mul

Red-For: 1

* chore(spec-deliver): accept group 1

Green-For: 9
Green-For: 1
No-Test: no-test-group

* docs: tidy'

node_repo merge-squash
merge_base_commit "$SQUASH"
expect 0 "state=none base=$(git rev-parse --short "$APPROVED")" 'markers in a merged squash body are not this change'"'"'s progress' -- status --approved "$APPROVED" --group 1

node_repo merge-squash-after
green_group
GREEN=$(git rev-parse --short HEAD)
merge_base_commit "$SQUASH"
expect 0 "base=$GREEN" 'the base is the branch'"'"'s own last acceptance, not a merged one' -- status --approved "$APPROVED" --group 2
accept_docs
expect 0 'PASS' 'final ignores markers in a merged squash body' -- final --approved "$APPROVED" --change c

node_repo merge-trailers
merge_base_commit 'feat: rebased from another change

Green-For: 2'
expect 0 'state=none' 'a real trailer on a merged base-branch commit is not this change'"'"'s progress' -- status --approved "$APPROVED" --group 2

node_repo merge-amended
merge_base_commit 'docs: amend another change

Spec-Amended: c'
green_group; accept_docs
expect 0 'PASS' 'a merged Spec-Amended commit is not an amendment of this change' -- final --approved "$APPROVED" --change c

node_repo own-squash
git commit -q --no-verify --allow-empty -m "$SQUASH"
expect 0 'state=none' 'markers in the body of the branch'"'"'s own squash commit are not trailers' -- status --approved "$APPROVED" --group 1

node_repo merge-forged
merge_base_commit "$SQUASH"
red_commit; "$GATE" red --approved "$APPROVED" --group 1 >/dev/null; implement
git commit -q --no-verify --allow-empty -m 'feat: done' -m 'Green-For: 1'
expect 1 'green-not-recorded' 'tampering: a forged Green-For on the branch is still refused after a merge' -- status --approved "$APPROVED" --group 1

# --- other stacks ------------------------------------------------------------

python_cycle() {
  local dir="$WORK/python"
  mkdir -p "$dir/.config/spec-deliver" "$dir/tests" && cd "$dir" || exit 1
  git init -q -b main
  echo 'test: python3 -m unittest discover -s tests' > .config/spec-deliver/verify
  echo 'def add(a, b): return a + b' > calc.py
  cat > tests/test_add.py <<'T'
import sys, unittest
sys.path.insert(0, '.')
from calc import add
class T(unittest.TestCase):
    def test_add(self): self.assertEqual(add(1, 2), 3)
T
  printf '__pycache__/\n' > .gitignore
  commit -m base
  git commit -q --no-verify --allow-empty -m approve -m 'Spec-Approved: py'
  APPROVED=$(git rev-parse HEAD)
  cat > tests/test_mul.py <<'T'
import sys, unittest
sys.path.insert(0, '.')
import calc
class T(unittest.TestCase):
    def test_mul(self): self.assertEqual(calc.mul(2, 3), 6)
T
  commit -m 'test: mul' -m 'Red-For: 1'
  expect 0 'PASS' 'python: red' -- red --approved "$APPROVED" --group 1
  echo 'def mul(a, b): return a * b' >> calc.py
  commit -m 'feat: mul'
  expect 0 'PASS' 'python: task' -- task --approved "$APPROVED" --group 1
  expect 0 'PASS' 'python: final' -- final --approved "$APPROVED"
}
python_cycle

# .NET layout, with a stand-in runner so this stays fast. dotnet_cycle below runs the real thing.
dotnet_layout() {
  local dir="$WORK/dotnet-layout"
  mkdir -p "$dir/.config/spec-deliver" "$dir/Calc.Tests" && cd "$dir" || exit 1
  git init -q -b main
  echo 'test: test ! -f failing' > .config/spec-deliver/verify
  commit -m base
  git commit -q --no-verify --allow-empty -m approve -m 'Spec-Approved: net'
  APPROVED=$(git rev-parse HEAD)
  echo stub > Calc.Tests/CalcTests.cs; echo x > failing
  commit -m 'test: mul' -m 'Red-For: 1'
  expect 0 'PASS' '.NET: Calc.Tests/CalcTests.cs counts as a test file' -- red --approved "$APPROVED" --group 1
  git rm -q failing; echo edit >> Calc.Tests/CalcTests.cs; commit -m cheat
  expect 1 'test-edited' '.NET: editing CalcTests.cs is caught' -- task --approved "$APPROVED" --group 1
}
dotnet_layout

dotnet_cycle() {
  local dir="$WORK/dotnet"
  mkdir -p "$dir/.config/spec-deliver" && cd "$dir" || exit 1
  git init -q -b main
  dotnet new sln -n Calc >/dev/null
  dotnet new classlib -n Calc >/dev/null
  dotnet new xunit -n Calc.Tests >/dev/null
  dotnet add Calc.Tests reference Calc >/dev/null
  dotnet sln add Calc Calc.Tests >/dev/null
  rm -f Calc/Class1.cs Calc.Tests/UnitTest1.cs
  printf 'namespace Calc;\npublic static class Maths { public static int Mul(int a, int b) => 0; }\n' > Calc/Maths.cs
  printf 'bin/\nobj/\n' > .gitignore
  echo 'test: dotnet test --nologo' > .config/spec-deliver/verify
  commit -m base
  git commit -q --no-verify --allow-empty -m approve -m 'Spec-Approved: net'
  APPROVED=$(git rev-parse HEAD)
  # The stub compiles, so red fails on an assertion rather than on a missing symbol.
  cat > Calc.Tests/MathsTests.cs <<'T'
using Xunit;
public class MathsTests { [Fact] public void Mul() => Assert.Equal(6, Calc.Maths.Mul(2, 3)); }
T
  commit -m 'test: mul' -m 'Red-For: 1'
  expect 0 'PASS' '.NET: red against a compiling stub' -- red --approved "$APPROVED" --group 1
  printf 'namespace Calc;\npublic static class Maths { public static int Mul(int a, int b) => a * b; }\n' > Calc/Maths.cs
  commit -m 'feat: mul'
  expect 0 'PASS' '.NET: task' -- task --approved "$APPROVED" --group 1
}
if command -v dotnet >/dev/null 2>&1; then dotnet_cycle; else echo "skip - dotnet not installed, real .NET cycle not run"; fi

echo
echo "$PASSED passed, $FAILED failed"
[ "$FAILED" = 0 ]
