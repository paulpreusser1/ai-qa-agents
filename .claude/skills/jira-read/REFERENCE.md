# Jira Read — Custom Field Resolution

This skill has no built-in field ids. Every project names its custom fields differently, so the
mapping lives in `config/jira.config.json` (copy of `config/jira.config.example.json`).

## How to resolve a `customfield_XXXXX` key

1. Read `config/jira.config.json` `fields`. Each entry is `<role>: { id, name, type }`.
2. For every non-null `customfield_XXXXX` in the ticket response, find the role whose `id`
   equals it. Write the value to the output under the **role name** as key.
3. If a role has `id: ""` (not configured), try to match by display name: compare the role's
   `name` with the field names in the response (or in `getJiraIssueTypeMetaWithFields` output for
   the ticket's issue type). On a match, use it for this run and tell the user once:
   `Field "<name>" is customfield_XXXXX — paste this id into config/jira.config.json fields.<role>.id`.
4. Anything left over goes into `unknown_custom_fields` unchanged.
5. Keys starting with `_` in the config are comments; ignore them.

## Converting values by `type`

| `type` | Output form |
|---|---|
| `user` | `{ "displayName": "...", "email": "..." }` |
| `string`, `date`, `number` | the raw value |
| `text` | plain text from rich-text content, headings preserved |
| `sprint` | `{ "id": <n>, "name": "...", "state": "active\|closed\|future" }`; if several sprints are listed, the active one, else the latest |
| `labels` | array of strings |
| `select` | the option's display value (string) |
| `multiselect` | array of display values |

## Roles

Role names are fixed; they are the output keys of this skill.

| Group | Roles |
|---|---|
| People | `tester`, `reviewer`, `reviewer_2`, `design_reviewer`, `developer` |
| Planning | `epic_link`, `start_date`, `story_points`, `sprint`, `release_tag` |
| Classification | `development_type`, `domain`, `sprint_priority` |
| Bug body | `qa_notes`, `reproduction_steps`, `expected_behavior`, `actual_behavior`, `additional_info`, `environment` |
| Alternate body | `task_description` |
| External bug | `severity`, `customer_impact`, `reporter_source`, `discussion_link` |

System fields (`summary`, `description`, `priority`, `labels`, `parent`, `assignee`, `duedate`,
`fixVersions`, `components`) are read directly, never through the config.

## Ticket body

- If the bug-body roles are non-null and `description` is null, the ticket uses a bug template:
  treat those fields as the ticket body.
- If `task_description` is non-null and `description` is null, treat it as the ticket body and
  parse an "Acceptance criteria" section out of it into `acceptance_criteria`.
