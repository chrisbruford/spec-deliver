# Parallel Review

Review pending changes with specialist lenses. The value is in the verification pass: each finding is checked against the code before you see it.

## Inputs

Accept `[base] [--change <name>] [--all-lenses]`. Use the current runtime binding to check that the review can dispatch independent workers before starting.

- `base` defaults to `main`. Prefer `origin/main` when local main may be stale.
- `--change <name>` gives the qa and adversarial lenses the change's spec, and writes the report into that OpenSpec change.
- `--all-lenses` runs every lens without selection. The selector already includes a lens when it is unsure, so use this only when you want every lens whatever the diff.
- If the `ponytail:ponytail-review` skill is installed, the selector can add it as a lens when the diff adds code that may be simpler.

## Steps

### 1. Resolve the diff

Run these shell commands:

- `git rev-parse --verify {base}`. If the base does not resolve, ask the user to clarify.
- `git rev-parse --abbrev-ref HEAD` gives `{branch}`.
- `git diff --stat {base}...HEAD`
- `git diff --name-only {base}...HEAD` gives `{files}`. If this is empty, say there is nothing to review and stop.

### 2. Size guard

Print `Reviewing {branch} → {base}: <N> files, +<X> / -<Y> lines.`

If the diff is over about 2,000 authored lines (excluding lockfiles) or 20 files, warn that review quality drops on large diffs and suggest splitting it. Do not abort.

### 3. Start the review

Build these workflow `args`:

- `base`, `branch`, `files` (as an array), and `stats` (the diff summary line).
- `allLenses: true` if `--all-lenses` was passed.
- `change`: the change name, if `--change` was passed. The qa and adversarial lenses then review against its proposal, design and specs.
- `ponytail: true` if the `ponytail:ponytail-review` skill is in your available skills list. Otherwise omit it. The selector decides whether it runs.

Use the binding to run `review` with those `args`. Wait for its result. If the workflow runs in the background, use the binding's handoff instructions and continue at step 4 on completion.

### 4. Write the report

If the result's status is `refused`, report the reason and stop. Use the result object supplied by the binding. Write the report to `openspec/changes/<change>/review.md` when `--change` was given, or to `.config/spec-deliver/review-<branch>.local.md` when it was not, replacing `/` with `-` in the branch name so the file stays git-ignored.

```markdown
# Review: {branch} → {base}

**Verdict:** <verdict>
**Lenses run:** <lensesRun>
**Lenses skipped:** <lens: reason, or "None">
**Refuted by verification:** <refuted>

## Test suite
<testSuite, or "Not run">

## Findings
<Grouped by severity. Each finding: title, lenses, file:line, evidence, scenario, impact, suggestion, and verification reason. Mark verified: false as "unverified".>

## Gaps
<failedLenses, uncoveredFiles and unverifiedOverCap, or "None">

## What's done well
<positives>
```

Show the user the verdict, finding counts, gaps and report path. `INCOMPLETE` means a lens failed, so the review cannot be called clean.

### 5. Close any gaps

Success is **coverage, not zero findings**, which is empirically unreachable with stochastic reviewers (arXiv:2509.01494). The pass is complete when every lens that ran returned, every file has a verdict, and the test suite was attempted.

If `failedLenses` or `uncoveredFiles` is not empty, or the tests lens did not report an attempt, use the binding to redo the missing work with fresh reviewers and verify any new findings. Update the report. If a gap remains, report the review as incomplete.

## Notes

- Reviewers are read-only. Acting on findings is a separate decision.
- Low and Info findings are not verified, to save cost. They are marked unverified.
- A finding the verifier could not rule on is kept and marked unverified.
