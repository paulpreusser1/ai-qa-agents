---
name: bug-fix-implement
description: Implement a reviewed fix plan in the app's source repo on a dedicated branch, commit the changes, and push the branch to origin. The coordinator opens the pull request.
version: 1.0.0
changed: 2026-12-07
---

Implement a reviewed fix plan in the app's source repo (`$APP_SRC_PATH`) on a dedicated
branch, commit the changes, and push the branch to origin. This skill commits in the app
repo, never in this repo.

If the codebase has pre-commit hooks (linters, type checks, unit tests), they run on every
commit. Wait for them to complete. If they fail, fix the reported errors and retry.

---

## Inputs

Received from the invoking coordinator:

```json
{
  "ticket_key": "PROJ-123",
  "fix_plan": "full content of fix-plan.md",
  "src_path": "$APP_SRC_PATH",
  "target_branch": "<default branch of src_path, else main>"
}
```

`target_branch` defaults to the default branch of `{src_path}` (`git symbolic-ref
refs/remotes/origin/HEAD`), else `main`. The coordinator passes an alternative value when
the `--target-branch` flag was used at invocation.

---

**Knowledge base:** also `Read` `$QA_AGENTS_KB_PATH/index/codebase.md` and scan both shards.
Also read `config/app.md` "Code layout" and "After a branch switch" if present.

---

## Step 1 — Prepare the branch

Fetch and check out the target branch:

```bash
cd {src_path}
git fetch origin
git checkout {target_branch}
git pull origin {target_branch}
```

Derive the branch name from the ticket key and the fix type in the fix plan:
- Format: `{ticket_key}-{kebab-slug}`
- Slug: lowercase, hyphenated summary of the fix, max 40 characters
- Example: `PROJ-123-fix-template-save-overwrite`

Create and check out the new branch:

```bash
git checkout -b {branch_name}
```

---

## Step 2 — Implement the fix

Read the fix plan carefully:
- **Location:** which class and method to change
- **Fix type:** what category of change to make
- **Implementation notes:** the specific logic change required

Use `Grep` and `Read` to locate the relevant source file under `{src_path}`, and `Edit` to
change it. The filesystem MCP only sees the session's root directories, not the source path, so do not rely on it here.
Read the full method or function before making any changes.

Apply the minimal change required to fix the bug as described in the plan.
Do not refactor, reformat, rename variables, or modify unrelated code.

---

## Step 3 — Quick browser verification (loop, max 3 iterations)

Before committing, verify the fix works in the running local app using Playwright.
Track `verify_attempt` starting at 1. If the fix needs a rebuild or restart to take effect,
use the steps in `config/app.md` "After a branch switch".

### 3.1 — Log in to the app

Establish the app session exactly as `.claude/skills/app-navigate/SKILL.md` Step 1 and Step 1b
describe (Playwright MCP, no credentials, requests from `config/app.md` "Requests to block" aborted).

### 3.2 — Perform the happy-path test

Derive the affected page URL from the fix plan (e.g. `$APP_BASE_URL` + `projects/import`).
Navigate there with `mcp__playwright__browser_navigate`.

Perform the **minimum interaction that previously triggered the bug**, based on the fix
plan's implementation notes. Use these Playwright tools as needed:
- `mcp__playwright__browser_click` — click buttons, radio buttons, checkboxes
- `mcp__playwright__browser_type` (one field) or `mcp__playwright__browser_fill_form` (several fields) — fill form inputs
- `mcp__playwright__browser_file_upload` — upload files (e.g. a CSV for an import)
- `mcp__playwright__browser_snapshot` — read current DOM/page state
- `mcp__playwright__browser_network_requests` — inspect outgoing request URLs/params

After performing the interaction, use `mcp__playwright__browser_snapshot` to read the
page state and `mcp__playwright__browser_take_screenshot` to capture evidence.

### 3.3 — Evaluate the result

Compare what you observed against the expected post-fix behaviour from the fix plan.

**Pass** — expected behaviour is observed:
- Set `browser_verified = true`, `verify_iterations = verify_attempt`
- Proceed to Step 4.

**Fail** — the bug is still reproducible:
- If `verify_attempt >= 3`:
  Return `success: false` with `error: "Browser verification failed after 3 iterations: {observed failure}"`.
  Do not commit or push.
- Otherwise:
  1. Examine the snapshot and network requests to understand why the fix did not work.
  2. Re-read the relevant source file and apply a corrected change (`Read` and `Edit` only).
     Change only the faulty logic — do not touch unrelated code.
  3. Increment `verify_attempt` and go back to Step 3.1.

---

## Step 4 — Write a test (best effort)

Look in the tests location named in `config/app.md` "Code layout" (else the repo's usual test
directory under `{src_path}`) for an existing test file that covers the class or method
being changed.

- If a clear testing pattern exists (a test class for the changed class, or an
  integration test for the same endpoint), write one focused test case that covers
  the fixed behaviour.
- If no clear pattern exists, skip this step. Do not create test infrastructure
  from scratch.

Set `test_written = true` if a test was added, `false` if skipped.

---

## Step 5 — Commit

Stage only the files you changed (plus a test file if written):

```bash
cd {src_path}
git add {changed_files}
```

Commit with a descriptive message. The title must begin with the ticket key:

```bash
git commit -m "{ticket_key}: {one sentence describing what was fixed and how}"
```

**The codebase's pre-commit hooks (if any) fire automatically.** Wait for them to complete;
do not interrupt.

**If the hook passes:** continue with Step 6.

**If the hook fails:**
1. Read the hook output to identify the specific lint, type or test error.
2. Fix only the reported error(s). Do not make unrelated changes.
3. Re-stage the corrected files and attempt the commit again.
4. Repeat up to **3 attempts total** (including the first).
5. If the hook still fails after 3 attempts, return `success: false` with the last
   hook error in the `error` field.

Never use `--no-verify`. The pre-commit hook must always run.

---

## Step 6 — Push and hand off the pull request

```bash
cd {src_path}
git push -u origin {branch_name}
```

If the push fails, return `success: false` with the git error in `error`.

The coordinator then opens the pull request from `{src_path}` (so `gh` resolves the repo from
`origin`):

```bash
gh pr create --base {target_branch} --head {branch_name} \
  --title "{ticket_key}: <fix type, one sentence>" \
  --body-file {output_dir}/pr-body.md --label "<labels.ai_assisted from config/jira.config.json>" [--draft]
```

Draft when the analysis review did not pass. If the label does not exist on the repo, retry
once without `--label` and note it. The URL `gh` prints is the coordinator's `pr_url`; if
`gh` is missing or not signed in, report the pushed branch instead. On GitLab, swap `gh pr
create` for `glab mr create` (flags in the README's `glab` table).

---

## Output contract

Success:

```json
{
  "success": true,
  "branch": "PROJ-123-fix-template-save-overwrite",
  "commit_hash": "abc1234",
  "test_written": true,
  "browser_verified": true,
  "verify_iterations": 1,
  "diff_summary": "Delete existing rows scoped to the parent id before the insert loop in TemplateRepository::save, so stale records no longer accumulate on update.",
  "error": null
}
```

Failure (browser verification exhausted after 3 iterations):

```json
{
  "success": false,
  "branch": "PROJ-123-fix-template-save-overwrite",
  "commit_hash": null,
  "test_written": false,
  "browser_verified": false,
  "verify_iterations": 3,
  "diff_summary": null,
  "error": "Browser verification failed after 3 iterations: imported rows still not shown after upload"
}
```

Failure (pre-commit hook could not be resolved after 3 attempts):

```json
{
  "success": false,
  "branch": "PROJ-123-fix-template-save-overwrite",
  "commit_hash": null,
  "test_written": false,
  "browser_verified": true,
  "verify_iterations": 1,
  "diff_summary": null,
  "error": "Type check: property TemplateRepository::$connection does not accept null. (3 attempts exhausted)"
}
```

---

## Rules

- Make the minimal change needed. Do not improve, refactor, or reformat surrounding code.
- Never use `--no-verify` — the pre-commit hook must run on every commit.
- Never commit directly to the target branch — always work on the new branch.
- Stage specific files by name, never `git add -A` or `git add .`.
- The commit message title must begin with the ticket key: `PROJ-123: ...`
- If no obvious test home exists, skip tests rather than creating new infrastructure.
