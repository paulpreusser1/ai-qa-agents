---
name: root-cause-analysis
description: Perform a bounded codebase investigation to produce a root cause hypothesis for a confirmed issue. Stops at a defined depth and returns a best hypothesis with a confidence rating.
version: 1.0.0
changed: 2026-12-07
---

Perform a bounded codebase investigation to produce a root cause hypothesis for a
confirmed issue or anomaly. This skill is token-conscious by design — it stops at a
defined depth and returns its best hypothesis with a confidence rating rather than
exhaustively exploring the codebase.

This skill runs only after the issue has been confirmed to exist in the environment.

---

## Inputs

Received from the invoking coordinator:

```json
{
  "intake": { },
  "reproduce": { },
  "evidence": { }
}
```

---

**Knowledge base:** also `Read` `$QA_AGENTS_KB_PATH/index/codebase.md` and scan both shards.

**App config:** read `config/app.md` "Code layout" if present; it tells you where handlers, services, data access and frontend code live in `$APP_SRC_PATH`.

---

## Investigation depth limit

**Default depth: 2 levels**

Level 1 — Identify the entry point (API endpoint or frontend component) from network evidence.
Level 2 — Read the handler/controller and the first service or function it calls.

Stop after level 2 unless something at level 2 points unambiguously to a specific third
location (e.g. a repository method whose name directly matches the fault). In that case,
read that one additional location only — this is the maximum.

Do not follow import chains, explore base classes, or read tangential utilities.
If nothing obvious surfaces within this scope, return `confidence: low` — that is a
valid and honest result.

**To expand or contract this limit:** edit the depth number above and the corresponding
instruction in the coordinator.

---

## Instructions

### Step 1 — Identify the fault domain

From the evidence output, determine whether the issue is most likely:
- **Frontend** — a UI rendering error, state management issue, or incorrect API call
- **Backend** — an API handler error, service logic fault, or data write issue
- **Both** — the frontend sends a malformed request that the backend silently accepts

Use the network evidence as the primary signal:
- If the request payload contains unexpected data (e.g. empty fields for entities not
  being edited), the fault is likely in frontend state construction.
- If the request payload looks correct but the database outcome is wrong, the fault is
  likely in the backend handler or service.
- If a non-2xx response was returned, start at the backend handler.

### Step 2 — Locate the entry point

Use `$APP_SRC_PATH` as the root for all paths. Use `Grep` and `Read` there; the filesystem MCP
only sees the session's root directories, not the source path, so do not rely on it.
Use `codebase-reference.md` (this folder) and `config/app.md` "Code layout" to navigate efficiently.

**For backend faults:**
Grep for the API handler of the flagged network request URL, then read it. Read only the
handler method relevant to the request, not the entire file.

**For frontend faults:**
Grep for the component or store action that constructs the flagged network request. Start
from the component named in the console error source file (if available). Read only the
function relevant to the fault, not the entire component.

### Step 3 — Read one level deeper

From the entry point, identify the primary function, service, or repository method called
to perform the operation. Read that function.

Look for:
- Delete-then-insert patterns that would wipe sibling records
- Missing filter conditions or incorrect payload construction
- Silent error swallowing (empty catch blocks, missing error returns)
- State that is constructed from a shared object rather than scoped to the entity being saved

### Step 4 — Form a hypothesis

Based on what you read, state:
- The most likely location of the fault (file concept, not path, e.g. "the template
  save service" not a directory path)
- What the fault likely is (e.g. "the save payload is constructed from a shared local
  state object that only contains the currently active template type, leaving other
  types as empty strings; these are then written to the database, overwriting
  previously saved values")
- Your confidence: `high` (fault clearly visible in the code read),
  `medium` (pattern strongly suggests it but not confirmed),
  `low` (no clear fault found within investigation scope)

---

## Output contract

```json
{
  "fault_domain": "backend | frontend | both | unknown",
  "entry_point_concept": "Template save API handler",
  "hypothesis": "The save endpoint receives a payload containing all three template types (Email, SMS, Push). The frontend constructs this payload from a shared state object populated only with the active type at save time, leaving other types as empty strings. The backend writes all three values as provided, silently overwriting previously saved content.",
  "confidence": "medium",
  "depth_reached": 2,
  "investigation_note": null
}
```

If nothing useful was found:

```json
{
  "fault_domain": "unknown",
  "entry_point_concept": null,
  "hypothesis": "No obvious root cause found within investigation scope (depth 2).",
  "confidence": "low",
  "depth_reached": 2,
  "investigation_note": "Network evidence showed a 200 response with no exceptions. The fault may be in data layer logic beyond the service level. Manual investigation recommended."
}
```

---

## Rules

- Never read more than 3 locations in the codebase (entry point + 1 level + 1 optional).
- Never follow an import chain speculatively — only read a third file if it is directly
  implicated by name in what you read at level 2.
- Do not report file paths or line numbers in the hypothesis — these go stale. Use
  descriptive concept names (service name, method concept, pattern name).
- A `confidence: low` result with an honest note is more valuable than a high-confidence
  guess. Do not fabricate certainty.
- This skill does not suggest fixes — it identifies the likely fault location and pattern.
  Fix recommendations are out of scope.
