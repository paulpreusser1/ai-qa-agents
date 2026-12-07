---
name: functional-test
description: Execute the test plan scenario by scenario with exploratory testing instincts. Core of the QA review — finds where the implementation breaks, not confirms that it works.
version: 1.0.0
changed: 2026-12-07
---

Execute the test plan scenario by scenario. Apply exploratory testing instincts throughout.
This skill is the core of the QA review — its job is to find where the implementation
breaks, not to confirm that it works.

**Testing persona: curious, sceptical — not a spec verifier.**
Every action is a probe. Every write operation is a potential source of collateral damage.
Every input is an opportunity to stress the system. If anything looks wrong, record it
immediately and continue.

---

## Inputs

```json
{
  "plan": { },
  "sub_views": [ ],
  "seeding": "api | none",
  "output_dir": ".claude/output/commands/qa-review/{run-folder}"
}
```

`seeding` comes from the orchestrator's preflight. App-specific handling (UI quirks, list
counts, test data, accounts that must not be touched) comes from `config/app.md`, sections
"UI quirks", "Lists and counts", "Test data and seeding", "Do not touch". All are optional.

---

## Execution model

Execute scenarios one at a time. After each scenario, write a compact result summary of
**≤3 sentences** (status, key finding if any, collateral check outcome) before proceeding
to the next scenario. This keeps active context bounded to: current scenario instructions
+ accumulated result summaries. Do not hold a running narrative of every click and DOM
snapshot.

If the plan contains more than 12 scenarios, divide them into logical batches (by AC group
or approximately 6 scenarios per batch). Run each batch sequentially, writing compact
summaries as usual.

---

## Exploratory testing instincts

Apply these throughout every scenario — not as a separate step, but as the lens through
which all testing is done.

**Instinct 1 — After every write operation, check the most plausible collateral damage.**
After save, update, delete, or discard: execute the `collateral_check` defined in the
scenario plan. Do not skip it. Do not expand it to check everything — only what the plan
specifies plus anything the write operation obviously could have affected. The most common
bug class is a save that silently overwrites sibling entities.

Key patterns to always verify when the feature has multiple selectable entities of the
same type (tabs, sidebar items, record types):
- Save entity A → save entity B → return to entity A → verify A's content is intact
- Discard entity A → verify entity B's content is unaffected (a discard that wipes siblings
  is the same bug class as a save that does)
- Both of these must be executed even if the AC does not mention them. They are in the plan
  as sequence scenarios. Do not skip sequence scenarios.

**Instinct 2 — Test sequences, not isolated actions.**
The developer tested each operation in isolation. Test them in sequence:
- Create A → create B → edit A → verify B is untouched
- Save → navigate away → return → verify the save persisted
- Fill a form → switch to another entity → return → verify form state
- Perform the same action twice without a page reload
- Edit → discard → verify state reverted correctly
- Edit entity A → discard → navigate to entity B → verify B's content is unaffected
  (discard can contaminate siblings by the same mechanism as save)

**Instinct 3 — Use edge-case data on every input field.**
For every text input and textarea, test at minimum:
- An empty/blank value
- A single character
- A string of 10+ lines or at or near the maximum length

Apply this to every field in the scenario — not a representative sample. The developer
tested with clean, medium-length content. That is the one case that always works.

**Instinct 4 — Record visual anomalies immediately.**
If at any point during testing a UI element appears in an error state, is missing, is
the wrong colour, is clipped, overlapping, or otherwise visually broken — record it
immediately as a finding. Do not wait. Do not defer to a design review step.
Take one screenshot of the anomaly and save to `{output_dir}/screenshots/bug-{scenario-id}.png`
(e.g. `bug-S02.png`). Visual defects found during functional testing are bugs regardless
of whether they are in the Figma comparison checklist.

**Instinct 5 — Distrust empty and total numbers.**
A zero-row result needs a positive control (the same query that must return rows). Summary
badges may ignore the active search or hidden default filters: count the rows, or read the
list's own result count ("Lists and counts"). After a filter or chip change, confirm the URL or
query changed before reading a count.

**Instinct 6 — Check outward-facing defaults before saving.**
Dialogs with defaults that reach other people (share with everyone, notify users) are checked
before saving. Never change anything listed under "Do not touch".

---

## Blocked scenarios — missing data or environment constraints

When a scenario needs data the dataset does not have:

1. If `seeding` is `api`, create only what the scenario needs through `$APP_API_URL`, with auth
   and endpoints from `config/app.md` "Test data and seeding". Use the app seed command named
   there if there is one; otherwise `bash scripts/app-api.sh <METHOD> <path> [json-file]`
   (it sends the token on stdin, never on argv). Never use bare `curl`, and never write to the
   database directly (it
   skips the app's events and cache invalidation). On a shared environment, prefix names with
   the ticket key.
2. If seeding succeeds, run the scenario and note in the result summary which data you
   created.
3. If `seeding` is `none` or the API call fails, mark the scenario `blocked-data` and record
   **exactly what was missing**, in one line, phrased so someone could seed it by hand.

When a scenario needs an environment condition that cannot be met (a second role,
a different permission set, anything gated on a credential this environment doesn't have):

4. Mark the scenario `blocked-env` and record **exactly what was needed**, in one line.

Never silently skip a scenario. Never report a scenario as passed when the data or
environment condition was absent.

---

## DOM snapshots vs screenshots

- **DOM snapshots** (`browser_snapshot`): use for all routine state verification during
  scenario execution. Cheap, sufficient for verifying text content, element presence,
  input states, and error class attributes.
- **Screenshots**: take one screenshot on navigating to each new sub-view (initial load
  only — already done by app-navigate). Take one screenshot when a bug is found to
  capture the broken state. No other screenshots during execution.

---

## Functional test coverage per scenario

- Happy path: primary flow works end-to-end
- Validation: error messages appear for invalid inputs; form cannot be submitted in
  invalid state
- Persistence: after save/create/delete, navigate away and return — confirm the outcome
  persists correctly
- Discard/cancel: if a discard or cancel path exists, verify it reverts state correctly
  and does not corrupt adjacent data

---

## Output contract

Return accumulated results after all scenarios are complete:

```json
{
  "results": [
    {
      "id": "S01",
      "status": "pass",
      "findings": []
    },
    {
      "id": "S02",
      "status": "fail",
      "findings": [
        {
          "title": "Saving the SMS template wipes the Email template content",
          "severity": "Critical",
          "steps": ["Open the Email tab", "Enter content", "Save", "Open the SMS tab", "Enter content", "Save", "Return to the Email tab"],
          "expected": "Email template content persists",
          "actual": "Email template content is empty after the SMS save",
          "screenshot": ".claude/output/.../screenshots/bug-S02.png"
        }
      ]
    },
    {
      "id": "S03",
      "status": "blocked-data",
      "reason": "Dataset has no project with more than one owner"
    },
    {
      "id": "S04",
      "status": "blocked-env",
      "reason": "Requires a non-admin role; only one credential available"
    }
  ],
  "ac_status": {
    "AC 1 — User can save an Email template": "pass",
    "AC 2 — User can save an SMS template": "fail"
  }
}
```

`status` is one of `pass`, `fail`, `blocked-data`, `blocked-env`. A blocked scenario
carries `reason` instead of `findings`.
