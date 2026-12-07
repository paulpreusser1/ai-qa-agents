---
name: bug-fix-analyse
description: Perform an independent, bounded codebase investigation to propose a concrete fix for a confirmed bug. Run in parallel by the bug-fix orchestrator — each instance investigates independently.
version: 1.0.0
changed: 2026-12-07
---

Perform an independent, bounded codebase investigation to propose a concrete fix for a
confirmed bug. This skill is run three times in parallel by the bug-fix orchestrator.
Each instance investigates independently — do not share or reference other agents' findings.

---

## Inputs

Received from the invoking coordinator:

```json
{
  "ticket": { },
  "rca_report": "full RCA markdown content",
  "src_path": "$APP_SRC_PATH"
}
```

---

**Knowledge base:** also `Read` `$QA_AGENTS_KB_PATH/index/codebase.md` and scan both shards.

---

## Investigation depth

**Up to 10 files.** Navigate the codebase with `Grep` and `Read`, using `{src_path}`
as the root for all paths. The filesystem MCP only sees the session's root directories, not the source path, so do not rely on it here.

Reference `.claude/skills/root-cause-analysis/codebase-reference.md` and `config/app.md`
"Code layout" (if present) for navigation hints on API entry points, service locations,
and frontend structure.

Start from the fault location identified in the RCA report and read as deeply as needed —
up to 10 files — to understand exactly what code needs to change and what the fix is.

Stay on the fault chain. Do not follow tangential imports, base classes, or unrelated
utilities. If the fault is clearly visible within fewer files, stop early.

---

## Instructions

### Step 1 — Read the context

Read the `ticket` and `rca_report` inputs. Note:
- The bug summary and description from the ticket
- The `fault_domain`, `entry_point_concept`, and `hypothesis` from the RCA
- Any network or console evidence that points to a specific code location

### Step 2 — Navigate to the fault location

Using the RCA's entry point concept and fault domain as your starting point:

**Backend fault:**
Find the API handler for the relevant endpoint using the codebase reference.
Read the handler, then follow the call chain into the service and/or repository method
that performs the failing operation.

**Frontend fault:**
Find the component or store action that constructs the failing request.
Read the relevant function and trace how the payload is assembled from state.

**Both:**
Start at the backend handler and read down the stack. If the backend logic looks
correct, check the frontend request construction for payload errors.

Continue reading related files — up to 10 total — until you can clearly identify the
specific line or block that causes the bug.

### Step 3 — Propose a concrete fix

Based on what you read, state:
- **Fault domain:** where the fix must be applied
- **Code location:** the class and method or function to change (concept name, not path)
- **Fix type:** the category of change required (e.g. "Add a filter condition to an UPDATE",
  "Scope state to active entity at save time", "Guard against null before insert")
- **Fix description:** a specific, actionable description — what to modify and what the
  correct logic should be, written so an implementor can act on it without re-reading the code
- **Confidence:** how certain you are based on the code you read

---

## Output contract

```json
{
  "fault_domain": "backend | frontend | both",
  "code_location": "TemplateRepository::save — the method that persists template values",
  "fix_type": "Delete existing records scoped to parent ID before insert",
  "fix_description": "The save method inserts new rows without first deleting the existing ones for the same parent entity. Delete the rows scoped to the parent id before the insert loop so that stale records do not accumulate across saves.",
  "confidence": "high | medium | low"
}
```

---

## Rules

- Investigate independently. This skill runs in parallel with two other instances.
  Do not reference or attempt to read other agents' outputs.
- Stay within the fault chain. Do not explore unrelated modules.
- Use concept names only — no file paths or line numbers in the output (these go stale).
- `confidence: low` is a valid result. Do not fabricate certainty if the fault is not
  clearly visible within the investigation scope.
- This skill proposes a fix. It does not implement it.
