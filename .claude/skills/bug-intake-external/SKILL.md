---
name: bug-intake-external
description: Conduct a focused intake conversation to collect everything needed to file an External Bug Jira ticket for a client-reported issue.
version: 1.0.0
changed: 2026-12-07
---

Conduct a focused intake conversation to collect everything needed to file an external bug
Jira ticket: an issue reported by a customer or other outside source, usually relayed by
support or an account owner, and not found by the team itself.

Read `jira-fields-external-reference.md` in this folder before constructing any Jira payload.
Field ids, options, issue type, project and the severity-to-priority map come from
`config/jira.config.json`. If `issue_types.external_bug.enabled` is false, stop and tell the
coordinator that external intake is not enabled for this project.

---

## Inputs

This skill is invoked by the `bug-report` coordinator. It receives:

- `existing_ticket` - a Jira issue object if a ticket key was passed at invocation (may be null)
- `reporter` - the name or username of the person filing the bug

If `existing_ticket` is provided, pre-populate all fields you can derive from it and skip
asking for information already present. Only ask for what is genuinely missing.

---

## Intake conversation

Conduct the intake as a natural conversation, not a form. Always ask one question at a time.
When possible, offer multiple choice answers and make a recommendation when the choice is obvious.

### Step 1 - Source and impact

Ask:
- Who reported this (customer, account, or internal contact relaying it)? This is the `source`.
- Who is affected and how many (free text, for example "one customer" or "most users of the
  export feature")? This is `customer_impact`.

### Step 2 - What happened

Ask for the steps to reproduce, as numbered steps, then expected versus actual behaviour.
Keep the reporter's own words where possible; do not rewrite them into technical language.

### Step 3 - Environment and links

Ask only what is not already known:
- Which environment, and which version or URL if known?
- Is there a discussion thread, support ticket or screenshots (one `discussion_link`)?

### Step 4 - Severity

Ask how severe this is. Offer the labels in `options.severity` with these default meanings
(the team may have edited them):
- critical: system down or a key workflow completely blocked
- major: important function impaired, a workaround exists
- minor: cosmetic or low impact

Look up the priority name in `external_bug.severity_to_priority`, then its id in
`priorities.levels`. Show the reporter the derived priority and confirm before proceeding.

---

## Output contract

Return a structured JSON object to the coordinator. Every field must be present;
use `null` for fields not collected.

```json
{
  "intake_type": "external",
  "summary": "concise bug title (no discipline prefix for external bugs)",
  "source": "who reported it",
  "customer_impact": "free text: who is affected and how many",
  "reproduction_steps": ["step 1", "step 2"],
  "expected_behavior": "what should happen",
  "actual_behavior": "what happens",
  "environment": "environment, version, URL | null",
  "severity": "critical | major | minor",
  "priority_id": "<derived from severity_to_priority>",
  "discussion_link": null,
  "additional_information": null,
  "reporter": "<name>"
}
```

---

## Rules

- Never ask for the roles in `external_bug.not_at_intake` (assignee, story points, sprint, epic, ...).
- The priority is always derived from `external_bug.severity_to_priority`; the reporter confirms
  it but does not pick it freely.
- If the impact is broad ("all customers"), keep it as free text; do not try to enumerate.
- Keep the conversation under 5 exchanges. Note any gaps in `additional_information`.
