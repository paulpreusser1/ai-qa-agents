---
name: jira-read
description: Read a Jira ticket and extract all fields needed to drive a QA workflow.
version: 1.0.0
changed: 2026-12-07
---

Read a Jira ticket and extract all fields needed to drive a QA workflow. Custom fields are
resolved through `config/jira.config.json` (see `REFERENCE.md`), so the skill works on any Jira
project.

---

## Instructions

1. Resolve the site. If `config/jira.config.json` exists and `cloud_id` is non-empty, use it.
   Otherwise call `getAccessibleAtlassianResources`; when several sites are returned, pick the
   one matching `site_url` from the config (or `$JIRA_BASE_URL`). Do not guess a site.

2. Call `getJiraIssue` with the `cloudId` and the ticket key provided by the coordinator.
   Always use `fields: ["*all"]` so custom fields are included.
   Use `responseContentFormat: "markdown"` to get rich-text fields as readable text.

3. Extract all standard fields. Use `null` for any field not present:
   - `summary` — ticket title
   - `description` — standard description field (may be null on bug tickets)
   - `acceptance_criteria` — all AC items as a list; if embedded in the description, parse them out
   - `figma_urls` — all Figma URLs found anywhere in the ticket (description, comments, attachments)
   - `affected_module` — app area or view mentioned in the ticket
   - `pages_in_scope` — explicit list of pages/tabs/views if stated
   - `testing_notes` — any explicit QA or testing guidance in the ticket
   - `linked_branch` — branch name if linked in the ticket, on any host (may be null)
   - `labels` — current label strings on the ticket as an array; return `[]` if none

4. Resolve custom fields. If **any** `customfield_XXXXX` key is present and non-null in the
   response, read `REFERENCE.md` from this skill's directory and follow it: look each key up in
   `config/jira.config.json` `fields`, and put known fields into the output under their role
   name. Collect non-null custom fields that match no configured id under
   `unknown_custom_fields` as `{ "customfield_XXXXX": <raw value> }`, so the user can add them to
   the config. If the config file is missing, every non-null custom field goes there.

5. **Quality gate:** after extracting all fields, assess whether there is enough information to
   write a meaningful test plan and run a QA session. The bar: a tester could understand what is
   being reviewed, how to navigate to it, and what a passing result looks like. Use judgment, not
   a checklist. If the bar is not met, add to the output:
   ```json
   { "insufficient_context": true, "insufficient_context_reason": "one sentence explaining what is missing" }
   ```
   If the bar is met, omit these fields entirely (do not set `insufficient_context: false`).

6. If the Atlassian MCP call fails for any reason, stop immediately and return:
   ```json
   { "error": "Atlassian MCP unavailable — cannot proceed without ticket data" }
   ```
   Do not fall back to browser navigation.

---

## Output contract

Role keys are present only when the configured field is non-null on the ticket. All others are
omitted or `null`.

```json
{
  "summary": "ticket title",
  "description": "full feature description (null on bug tickets)",
  "acceptance_criteria": ["AC 1", "AC 2"],
  "figma_urls": ["https://figma.com/..."],
  "affected_module": "Projects > Filter",
  "pages_in_scope": ["Projects > Members"],
  "testing_notes": "check discard path as well as save",
  "linked_branch": "feature/PROJ-123-template-save | null",
  "labels": ["existing-label", "another-label"],

  "reproduction_steps": "1. Do X\n2. Do Y\n3. Observe Z",
  "expected_behavior": "The column shows the resolved value",
  "actual_behavior": "The column is empty",
  "additional_info": "Developer test setup, environment details",
  "qa_notes": "QA-specific instructions from the reporter",
  "task_description": "structured body used instead of description, if configured",

  "tester": { "displayName": "Jane Doe", "email": "jdoe@example.com" },
  "developer": { "displayName": "...", "email": "..." },
  "reviewer": null,
  "sprint": { "id": 101, "name": "PROJ Sprint 12", "state": "active" },
  "development_type": "New feature",
  "story_points": null,

  "unknown_custom_fields": {}
}
```

Other roles from the config (`reviewer_2`, `design_reviewer`, `epic_link`, `start_date`,
`release_tag`, `domain`, `sprint_priority`, and the external-bug roles such as `severity`,
`customer_impact`, `discussion_link`) use the same role name as key.
