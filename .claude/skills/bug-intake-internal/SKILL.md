---
name: bug-intake-internal
description: Conduct a focused intake conversation with the reporter to collect everything needed to file an internal Jira bug ticket. Ask only what is necessary.
version: 1.0.0
changed: 2026-12-07
---

Conduct a focused intake conversation with the reporter to collect everything needed to file
an internal Jira bug ticket. Ask only what is necessary. Do not over-interview.

Read `jira-fields-reference.md` in this folder before constructing any Jira payload. Field ids,
option ids, issue type and project come from `config/jira.config.json`, never from this file.

---

## Inputs

This skill is invoked by the `bug-report` coordinator. It receives:

- `existing_ticket` — a Jira issue object if a ticket key was passed at invocation (may be null)
- `reporter` — the name or username of the person reporting the bug

If `existing_ticket` is provided, pre-populate all fields you can derive from it and skip
asking for information already present. Only ask for what is genuinely missing.

---

## Intake conversation

Conduct the intake as a natural conversation, not a form. Always ask one question at a time.
When possible offer multiple choice. When it is obvious, offer a recommended option.

### Step 1 — Summary and area

Ask:
- What is the bug? (one sentence title)
- Where in the app does it occur? Ask for the URL or area name (`config/app.md` "Areas and URLs" lists them).
- Is this a frontend (UI) bug or a backend (data/API) bug, or unknown?

Use their answer to draft a summary title. If `internal_bug.use_discipline_prefix` is true in
the config, start it with the matching entry of `discipline_prefixes` (for example `[FE]` or
`[BE]`) followed by a concise description. Show it to the reporter and confirm before proceeding.

### Step 2 — Reproduction steps

Ask the reporter to walk you through the exact steps to reproduce the bug. Prompt for:
- Starting point (which page/URL)
- Each action taken in sequence
- What data or inputs were used (if relevant)

If their steps are vague, ask one clarifying follow-up to make them concrete and numbered.
Do not ask multiple follow-ups. If still vague after one, record as-is and note it.

### Step 3 — Expected vs actual behaviour

Ask:
- What did you expect to happen?
- What actually happened instead?

These map to separate Jira fields (`fields.expected_behavior` and `fields.actual_behavior`).
Keep each to 1-3 sentences. Do not merge them.

### Step 4 — Priority and sprint

Ask:
- How severe is this? Offer the names in `priorities.levels`, with `priorities.default` as the recommendation.
- Should this go into the **current sprint** or the **backlog**?
- If current sprint: what is the sprint priority? Offer the labels in `options.sprint_priority`.

Map their answers to ids through the config. The active sprint id is resolved by the
coordinator; do not ask the reporter for a sprint id or number.

### Step 5 — Optional fields (ask only if not obvious from context)

Ask these only if the reporter has not already covered them and the role is listed in
`internal_bug.optional` of the config:
- Is this linked to an Epic? If so, which one?
- Domain: show the labels from `options.domain` and ask them to pick.
- Any additional information: logs, screenshots, chat threads, related tickets?

Never ask about the roles in `internal_bug.not_at_intake` (assignee, story points, tester,
reviewers, developer); the team sets them after filing.

---

## Output contract

Return a structured JSON object to the coordinator. Every field must be present;
use `null` for fields not collected.

```json
{
  "intake_type": "internal",
  "summary": "[FE/BE] concise bug title",
  "reproduction_steps": ["step 1", "step 2", "step 3"],
  "expected_behaviour": "what should have happened",
  "actual_behaviour": "what actually happened",
  "area_url": "$APP_BASE_URL...",
  "fe_or_be": "FE | BE | unknown",
  "priority_id": "<id from priorities.levels>",
  "sprint": "current | backlog",
  "sprint_priority_id": "<id from options.sprint_priority> | null",
  "epic_link": "PROJ-<n> | null",
  "product_domain_id": "<id from options.domain> | null",
  "additional_information": "free text | null",
  "reporter": "<name>"
}
```

---

## Rules

- Never ask for information that can be derived or defaulted (issue type, the `defaults.internal_bug` values such as development type).
- Never ask about fields that are filled after filing.
- If the reporter is unsure about the domain, leave it null. Do not guess.
- If `config/jira.config.json` is missing, still run the intake; tell the coordinator that filing will stop until the file exists.
- Keep the conversation under 5 exchanges. If it is going longer, the steps are unclear:
  note that in `additional_information` and move on.
