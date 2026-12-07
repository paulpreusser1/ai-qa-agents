# Jira Field Reference: Internal Bug

Nothing in this file is hard-coded. Read `config/jira.config.json` (schema:
`config/jira.config.example.json`) and resolve everything by role.

- **Project:** `projects.bugs`.
- **Issue type:** `issue_types.internal_bug` (`name`, and `id` when set).
- **Fields:** `fields.<role>.id` is the Jira field id. An empty `id` means "not configured":
  omit the field from the payload, or look it up by `fields.<role>.name` with
  `getJiraIssueTypeMetaWithFields` and tell the user which id to paste into the config.
- **Options:** `options.<role>` maps a label to an option id (empty = discover the same way).
- **Cloud id and site:** `cloud_id` and `site_url`; empty = discover with `getAccessibleAtlassianResources`.
- Keys starting with `_` in the config are comments; ignore them.

---

## Always set (no intake question)

Everything under `defaults.internal_bug` (for example `development_type`), written with the
option id from `options.<role>`.

## Required (`internal_bug.required`)

Default set: `summary`, `reproduction_steps`, `expected_behavior`, `actual_behavior`, `priority`.

| Role | Notes |
|---|---|
| `summary` | Plain text. Add the discipline prefix when `internal_bug.use_discipline_prefix` is true. |
| `reproduction_steps` | Numbered steps as plain text. |
| `expected_behavior` | Discrete field. Do not merge with actual. |
| `actual_behavior` | Discrete field. Do not merge with expected. |
| `priority` | `{"id": "<id>"}` from `priorities.levels`; default `priorities.default`. |

## Optional (`internal_bug.optional`)

`description` (markdown, extra context), `sprint` (`[{"id": <sprint id>}]`), `sprint_priority`
(select), `epic_link` (issue key), `domain` (select), `additional_info`, `environment`
(where the bug was found, from the reproduce skill), `labels` (string array), `parent`
(`{"key": "PROJ-<n>"}`).

**Sprint lookup** (at filing time):
`project = {projects.bugs} AND sprint in openSprints() ORDER BY created DESC`, then read the
sprint id from the field whose config role is `sprint` (`fields.sprint.id`).

## Not used at intake (`internal_bug.not_at_intake`)

Assignee, story points, tester, reviewer, second reviewer, developer, plus the system fields
`issuelinks`, `fixVersions`, `components`. The team sets these after filing.

---

## Description template (additional context block)

```markdown
## Environment
{branch and local/staging, filled by the reproduce skill}

## Steps to Reproduce
{numbered steps, filled from intake}

## Expected Behaviour
{filled from intake; also maps to the expected_behavior field}

## Actual Behaviour
{filled from intake; also maps to the actual_behavior field}

## Additional Information
{logs, screenshots, console errors, filled by the evidence skill}
```
