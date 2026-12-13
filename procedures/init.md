# Spec Deliver: Init

Bootstrap a project for spec-driven delivery.

## Running commands

Use the runtime binding loaded by the entry point for shell commands, gate calls and user input. Resolve `<plugin-root>` using the installed entry. Run one command per shell call.

## Steps

1. **Parse the invocation arguments**. Look for `--tech-stack "<value>"` (or `-s "<value>"`). If it is absent, detect it in step 3. Use the binding's OpenSpec tool ID by default. `--tools` accepts any combination of the supported IDs in [project tooling](project-tools.md).

2. **Check prerequisites**:

   a. Verify OpenSpec is installed:
   ```bash
   openspec --version
   ```
   If the command is not found, say:
   > OpenSpec is not installed. Run the device setup first:
   > ```bash
   > bash "<plugin-root>/scripts/setup.sh"
   > ```
   Then stop.

   b. Check if already initialized: look for `openspec/config.yaml`. If the user only needs to add tool support to an existing setup, run step 4 for those tools, apply the new tool's local excludes if applicable, confirm the generated files and stop. Preserve the existing project config and CI. If they want a full reinitialization, confirm that it rewrites `openspec/config.yaml` and the CI check and keeps specs, changes, schemas and the existing verify file.

3. **Detect the tech stack** (if `--tech-stack` was not provided):

   - `package.json`, `tsconfig.json`: TypeScript
   - `*.csproj`, `*.sln`: C#
   - `go.mod`: Go
   - `Cargo.toml`: Rust
   - `requirements.txt`, `pyproject.toml`: Python
   - `Gemfile`: Ruby

   Present the result and ask the user to confirm or adjust it.

3a. **Ask where the tooling lives**. Let the user choose whether to commit the Spec Deliver and OpenSpec files for the whole team or keep them local to this clone.

    For local, add the shared lines and the [excludes for the selected tools](project-tools.md) to `.git/info/exclude` and skip step 9. Resolve the exclude file with `git rev-parse --git-path info/exclude` in a worktree. Deliveries still commit the spec and verify file on the change branch, because the gate reads them from commits, and the PR is opened from a clean branch.

    ```
    openspec/
    .config/spec-deliver/
    ```

4. **Initialize OpenSpec** with the tool list from step 1:
   ```bash
   openspec init --tools <tool-list> --profile core
   ```

5. **Create the OpenSpec config**. Read `<plugin-root>/scaffolds/openspec-config.yaml`, replace `{{TECH_STACK}}`, and write the result to `openspec/config.yaml`.

   This uses the stock `spec-driven` schema. If `openspec/schemas/spec-driven-tracey/` exists, leave it: changes pinned to it fail without it. See [the migration notes](../docs/MIGRATION.md).

6. **Create the verify file**, unless `.config/spec-deliver/verify` already exists. These commands define done for every delivery, so they must be concrete.

   Detect them from `package.json` scripts, `Makefile`, `pyproject.toml`, and CI config under `.github/workflows/`. Ask the user to confirm them. Write one `label: command` per line:

   ```
   # What "done" means. spec-deliver reads this from the approved commit.
   test: npm test
   lint: npm run lint
   build: npm run build
   ```

   If a command runs a script in this repo, add a `protect:` line covering it, because the gate protects the verify file but not the scripts it calls. `protect:` replaces the default list, so copy the defaults from `bin/spec-deliver-gate` into it.

   `test` should be the fastest command that runs the whole suite. If the repo has no tests, suggest a way to add them before you give up on `test`: for Terraform, `terraform test` with `mock_provider` blocks runs without cloud credentials. Only if the user declines, leave out `test` and mark every group `(no-test)`.

   If a plan will need to edit a protected path, such as a deploy workflow, an `allow: <regex>` line exempts exactly those paths and keeps the other defaults. spec-deliver suggests one before each approval, so init does not need one.

7. **Apply any project setup** for the [selected tools](project-tools.md).

8. **Ignore local state**. Add this line to `.gitignore` if it is not already covered:
   ```
   .config/spec-deliver/*.local.*
   ```

9. **Install the CI check**:

   ```bash
   mkdir -p .github/workflows
   ```

   Read `<plugin-root>/scaffolds/spec-validation.yaml` and write it verbatim to `.github/workflows/spec-validation.yaml`. It runs `openspec validate --all --strict` on every PR and on pushes to main. Run the repo's verify commands in CI too, because consumer CI backs up the gate.

10. **Verify setup**, one command at a time:
    ```bash
    openspec schema which spec-driven
    ```
    ```bash
    spec-deliver-gate preflight
    ```
    The gate runs every verify command on the current tree and must end with `GATE preflight PASS`. Every delivery starts from this baseline, so if a command fails on existing code, such as formatting drift, show the user and offer to fix it now.

11. **Display a summary** of the files and tools actually configured. Substitute the binding's delivery command for `<delivery-command>` and include the selected tools' trust instructions if applicable.

    ```
    ## Project initialized for spec-driven delivery

    **OpenSpec**: stock spec-driven schema
    **Tech stack**: {detected stack}
    **Verify commands**: {labels}

    ### Created or updated
    - openspec/config.yaml
    - OpenSpec skill files for the selected tools
    - .config/spec-deliver/verify
    - Personal project settings, if added
    - .gitignore
    - .github/workflows/spec-validation.yaml (not in local mode)

    ### Before your first delivery
    - Commit all of these, unless you chose local mode. Delivery needs a clean tree.
    - Protect the default branch.

    ### Next
    Run <delivery-command> "your idea". Add `--quick` for a small fix.
    ```
