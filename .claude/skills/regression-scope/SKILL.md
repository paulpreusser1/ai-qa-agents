---
name: regression-scope
description: Trace changed and deleted functions across the codebase to identify areas plausibly affected by a diff. Produces a targeted regression test scope.
version: 1.0.0
changed: 2026-12-07
---

Given a diff analysis, trace changed and deleted functions across the app's codebase
(`$APP_SRC_PATH`) to identify areas plausibly affected by the change. Produces a targeted
regression test scope. Works for any language or framework.

This skill is token-conscious by design. It reads only what the diff directly implicates —
it does not explore speculatively.

---

## Inputs

```json
{
  "diff": { },
  "ticket": { }
}
```

---

**Knowledge base:** also `Read` `$QA_AGENTS_KB_PATH/index/codebase.md` and scan both shards.

**Config:** if `config/app.md` exists, read `## Code layout` for the source directories to
search. No section or no file: search the whole repo.

---

## Investigation depth limit

**Default depth: 2 levels**

Level 1 — Find callers of each changed/deleted function in the codebase.
Level 2 — For each caller found, identify what feature or user-facing behaviour it serves.

Stop at level 2. Do not follow import chains beyond direct callers.
Do not read files speculatively — only read a file if it is directly implicated by name
in what you found at level 1.

---

## Instructions

### Pre-flight check

If the `diff` input is null, return immediately — do not search the codebase:

```json
{ "regression_areas": [], "unrelated_flags": [], "depth_reached": 0, "skipped": true, "reason": "diff input was null" }
```

### Step 1 — Identify high-risk changes

From the diff output, prioritise:
1. **Deleted functions/methods** — callers will break silently
2. **Signature-changed functions** — callers may pass wrong arguments
3. **Modified functions in shared utilities or services** — widest blast radius
4. **Data shape changes** — payloads consumed elsewhere may break

### Step 2 — Find callers with Grep under `$APP_SRC_PATH`

Search with the `Grep` tool rooted at `$APP_SRC_PATH` and read call sites with `Read`. The
filesystem MCP only sees the session's root directories, so do not rely on it here.

For each high-risk change, search the codebase for usages:
- Search for the function name as a string across the source directories
- If the function name is very common (e.g. `save`, `get`, `update`), search for the
  qualified call instead (`receiver.save(`, `ClassName::save`, `ClassName.save`, whatever the
  language uses) to avoid false positives from generic names
- Search for the class name where the method was deleted or changed
- Note every file and calling context found

Do not read entire files — read only the function or method that contains the call site.
Set `depth_reached` to 1 if you searched for callers but read no caller files; set it to
2 if you read at least one caller file to determine user-facing behaviour.

### Step 3 — Map to user-facing behaviour

For each caller found, determine what user-facing feature or app area it serves. Use the
ticket's `affected_module` and your codebase reading as context. Classify each as:
- `direct` — caller is in the same feature being tested
- `adjacent` — caller is in a related feature that shares this code
- `unrelated` — caller is in a feature with no obvious connection to this ticket

Include `adjacent` areas in the regression scope. Note `unrelated` areas but do not
include them in the active test scope — flag them for awareness only.

---

## Output contract

```json
{
  "regression_areas": [
    {
      "area": "Settings > Notification templates — export report",
      "risk": "getLegacyFormat() deleted — any export that still reads it will fail",
      "caller_concept": "Scheduled report export job",
      "scope": "adjacent"
    },
    {
      "area": "Settings > Notification templates — Email tab",
      "risk": "ExportFormat.fullName() now returns 'csv:utf8' — any downstream parser expecting bare 'csv' will misparse",
      "caller_concept": "TemplateRepository::save",
      "scope": "direct"
    }
  ],
  "unrelated_flags": [
    "The audit log module has its own export path — verify it does not share the modified ExportFormat helper"
  ],
  "depth_reached": 2
}
```
