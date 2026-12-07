# Jira Task Create — Field Reference

Where each value comes from. Nothing here is specific to one Jira instance; instance values
live in `config/jira.config.json`.

## System fields (same on every Jira instance)

| Field | fieldId | Value format |
|---|---|---|
| Summary | `summary` | `"<prefix> <title>"` |
| Description | `description` | use `contentFormat: "markdown"` |
| Issue type | `issuetype` | set via `issueTypeName` |
| Project | `project` | set via `projectKey` |
| Assignee | `assignee` | `{"id": "<account_id>"}` |
| Priority | `priority` | `{"id": "<id>"}`; prefer the id over the name (names vary by locale) |
| Labels | `labels` | `["label1", "label2"]` |
| Due date | `duedate` | `"YYYY-MM-DD"` |
| Parent | `parent` | `{"key": "PROJ-123"}`; pass as a top-level parameter of `createJiraIssue` |
| Fix versions | `fixVersions` | `[{"id": "<version_id>"}]` |
| Components | `components` | `[{"id": "<component_id>"}]` |
| Linked issues | `issuelinks` | use `createIssueLink` instead |

## Configured fields

Custom field ids come from `config/jira.config.json` `fields.<role>.id`; allowed values of
select roles from `options.<role>` (label to option id). Value formats by `type`:

| `type` | Payload |
|---|---|
| `sprint` | `[{"id": <sprint_id>}]` |
| `date` | `"YYYY-MM-DD"` |
| `number` | `5` |
| `string` | `"text"` |
| `labels` | `["a", "b"]` |
| `user` | `{"id": "<account_id>"}` (resolve names with `lookupJiraAccountId`) |
| `select` | `{"id": "<option id>"}` |
| `multiselect` | `[{"id": "<option id>"}]` |

An `id` of `""` means "not configured": omit the field, or discover it with
`getJiraIssueTypeMetaWithFields` by the entry's `name` and tell the user which id to paste.

Sprint ids change each sprint. Always resolve at runtime:
```
project = {projects.tasks} AND sprint in openSprints() ORDER BY created DESC
```
and read the id from `fields.sprint.id`.

## Priority

Default: `priorities.default`. The id for a name is `priorities.levels[<name>]`. Jira's default
scheme uses `"1"` Highest to `"5"` Lowest. Custom priority schemes differ: set them in the config.

## Discipline prefixes

From `discipline_prefixes` in the config, one `{prefix, meaning}` per entry. Example with the
example config: `[BE] Migrate auth tokens to a managed secret store`. The prefix is prepended to
the summary, separated by one space.
