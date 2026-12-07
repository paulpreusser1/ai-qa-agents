# Jira Field Reference: External Bug

Nothing in this file is hard-coded. Read `config/jira.config.json` (schema:
`config/jira.config.example.json`) and resolve everything by role.

- **Project:** `projects.bugs`.
- **Issue type:** `issue_types.external_bug` (`name`, `id`, `enabled`).
- **Fields:** `fields.<role>.id` is the Jira field id. An empty `id` means "not configured":
  omit the field from the payload, or look it up by `fields.<role>.name` with
  `getJiraIssueTypeMetaWithFields` and tell the user which id to paste into the config.
- **Options:** `options.<role>` maps a label to an option id (empty = discover the same way).
- Keys starting with `_` in the config are comments; ignore them.

---

## Always set (no intake question)

Everything under `defaults.external_bug` (for example `development_type`).

## Required (`external_bug.required`)

`summary` (concise, no discipline prefix), `description` (markdown, template below),
`severity` (select from `options.severity`), `priority` (derived, see below),
`reproduction_steps`, `expected_behavior`, `actual_behavior`. If the project has no separate
fields for the last three, they live in the description only.

## Optional (`external_bug.optional`)

`customer_impact` (text), `reporter_source` (string), `environment`, `discussion_link`,
`additional_info`, `domain`. A role with an empty field id goes into the description instead.

## Severity to priority

`external_bug.severity_to_priority` maps a severity label to a priority name. Take the name,
and send `{"id": "<priorities.levels[name]>"}`. The values in the example config are
placeholders; the team edits them.

## Not present on external bugs (do not set)

Roles in `external_bug.not_at_intake` (assignee, story points, sprint, sprint priority, epic
link).

---

## Description template

```markdown
## Customer Impact
{who is affected and how many, as reported}

## Reproduction Path
{numbered steps, or "Not available"}

## Expected vs Actual
{expected behaviour} / {actual behaviour}

## Environment
{environment, plus version if known}

## Additional Information
{source, discussion link, support ticket, screenshots, console errors}
```
