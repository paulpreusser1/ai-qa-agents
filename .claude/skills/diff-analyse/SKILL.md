---
name: diff-analyse
description: Extract and summarise the code changes on the current branch relative to the default remote branch using local git only.
version: 1.0.0
changed: 2026-12-07
---

Extract and summarise the code changes on the current branch of the app's source repo
(`$APP_SRC_PATH`) relative to the default remote branch. Uses local git only; works for any
language or framework.

---

## Inputs

```json
{
  "ticket": { }
}
```

---

**Knowledge base:** also `Read` `$QA_AGENTS_KB_PATH/index/codebase.md` and scan both shards.

**Config:** if `config/app.md` exists, read its `## Code layout` section for the source
directories to diff. No section or no file: diff the whole repo.

---

## Instructions

### Step 1 — Verify git availability

```bash
git -C "${APP_SRC_PATH}" rev-parse --is-inside-work-tree 2>/dev/null || echo "NOT_GIT"
```

If `APP_SRC_PATH` is unset or not a git repository, return:
```json
{ "error": "Not inside a git repository at APP_SRC_PATH — diff analysis unavailable" }
```

### Step 2 — Detect default branch

```bash
DEFAULT_BRANCH=$(git -C "${APP_SRC_PATH}" symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | sed 's@^refs/remotes/origin/@@')
```

If the command returns empty (remote HEAD not set), fall back to checking which of `main` or
`master` exists:

```bash
git -C "${APP_SRC_PATH}" ls-remote --heads origin main master 2>/dev/null
```

Use whichever is present. If neither is found, return:
```json
{ "error": "Could not determine default branch — run: git remote set-head origin --auto" }
```

### Step 3 — Get the diff

```bash
git -C "${APP_SRC_PATH}" diff origin/${DEFAULT_BRANCH}...HEAD
```

If `config/app.md` "Code layout" names source directories, append `-- <dir> [<dir>...]`.

If the diff is empty, return:
```json
{ "warning": "No changes found relative to origin/${DEFAULT_BRANCH} — branch may not be checked out correctly" }
```

### Step 4 — Analyse the diff

From the diff output, extract:

**Changed files** — every file modified, added, or deleted.

**Changed functions/methods** — for each changed file, the specific functions, methods, or
class members that were added, modified, or removed. Use the `@@` hunk headers and surrounding
context to name them accurately.

**Change type classification** — for each changed function, classify as:
- `new` — added for the first time
- `modified` — existing logic changed
- `deleted` — removed entirely
- `signature-changed` — parameter types, names, or return type changed

**Data shape changes** — changes to query structure, API request/response payload shape,
configuration keys added or removed, enum values added or removed.

**Deleted code** — classes, methods, or configuration keys that were removed entirely. These
are high-risk for silent breakage in callers that are not in the diff.

---

## Output contract

```json
{
  "changed_files": ["src/reports/ReportExportConfig.ts"],
  "changed_functions": [
    {
      "file_concept": "ReportExportConfig",
      "function": "constructor",
      "change_type": "modified",
      "summary": "Removed the legacy format field and its initialisation from the constructor"
    }
  ],
  "deleted_code": [
    {
      "concept": "ReportExportConfig.getLegacyFormat()",
      "risk": "Any caller of getLegacyFormat() will now throw at runtime"
    }
  ],
  "data_shape_changes": [
    "ExportFormat.fullName() now prefixes the value with the encoding — e.g. 'csv:utf8' instead of 'csv'"
  ],
  "raw_files_changed": 6
}
```
