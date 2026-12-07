---
name: bug-reproduce
description: Attempt to reproduce the reported bug on the local app environment using reproduction steps from the intake skill. Produce a clear verdict and capture evidence.
version: 1.0.0
changed: 2026-12-07
---

Attempt to reproduce the reported bug on the local app environment using the reproduction
steps provided by the intake skill. Produce a clear verdict and capture evidence.

---

## Inputs

Received from the `bug-report` coordinator:

```json
{
  "intake": { },
  "area_url": "$APP_BASE_URL...",
  "reproduction_steps": ["step 1", "step 2", "step 3"],
  "branch": "optional — branch currently checked out",
  "seeding": "api | none",
  "output_dir": ".claude/output/commands/bug-report/{run-folder}"
}
```

---

## Instructions

### Step 1 — Navigate to the app

- Establish the app session exactly as `.claude/skills/app-navigate/SKILL.md` Step 1 describes,
  using the Playwright MCP; never read or type credentials. Then navigate to `intake.area_url`.
  If the URL is not specific enough, navigate to the most likely starting point based on the
  reproduction steps.
- Read `config/app.md` if present ("Login", "Requests to block", "UI quirks"); if it is missing,
  continue with generic defaults.

If the steps assume data this instance lacks (a project, an order, a user), create only that.
Never write to the database directly.
- `seeding: "api"`: create it through `$APP_API_URL`, with auth and endpoints from
  `config/app.md` "Test data and seeding". Use the app seed command named there if there is one;
  otherwise `bash scripts/app-api.sh <METHOD> <path> [json-file]`. Never use bare `curl`.
  On shared environments prefix names with the ticket key. List what you created in `verdict_notes`.
- `seeding: "none"` or the API call fails: return `reproducible: false` and say exactly which
  data was missing and what to seed by hand.

### Step 2 — Execute the reproduction steps

Follow the intake steps exactly as provided — do not interpret or shortcut them.

For each step:
- Perform the action
- Call `take_snapshot` to verify the resulting page state as text — do not take screenshots
- Note any unexpected behaviour observed, even if it's not the reported bug

### Step 3 — Verdict

After completing all steps, make a reproduction verdict:

**Reproduced** — the exact behaviour described in `actual_behaviour` was observed.
Set `reproducible: true`. Note the step at which it first occurred.

**Not reproduced** — the bug did not occur following the exact steps provided.
Set `reproducible: false`. Note what happened instead.

**Partially reproduced** — related but not identical behaviour was observed.
Set `reproducible: "partial"`. Describe the deviation clearly.

Do not attempt to investigate the cause here — that is the RCA skill's job.
Do not modify any test data beyond what the reproduction steps require.

---

## Output contract

```json
{
  "reproducible": true,
  "verdict_notes": "Bug reproduced at step 4 — after saving the Email template, the SMS template content was empty on return",
  "steps_executed": ["step 1", "step 2", "step 3"],
  "first_occurrence_step": 4,
  "branch": "feature/PROJ-123-template-save",
  "environment": "local"
}
```

---

## Not reproduced — filing behaviour

If `reproducible: false`, the coordinator will file the ticket with intake data only
and add the following comment to the Jira ticket:

> "This bug could not be reproduced on the local environment by the AI QA agent following
> the provided reproduction steps. Root cause analysis was not performed. The ticket has
> been filed with the reporter's description for manual investigation."

Do not add this comment yourself — return the output contract and let the coordinator handle it.

---

## Rules

- Never skip steps or reorder them — reproduce exactly what the reporter described.
- If a step is ambiguous, make a reasonable interpretation, note it in `verdict_notes`,
  and proceed. Do not stop to ask the reporter.
- If the app is not running or the URL returns an error, set `reproducible: false` with
  `verdict_notes: "app not accessible at APP_BASE_URL"` — do not attempt to start it.
- DOM snapshots are mandatory — take one after each action to verify state. Do not take screenshots during reproduction; the evidence skill handles the single highlight screenshot.
- Do not clean up or reverse any data changes made during reproduction. The evidence skill
  may need the state as-is.
