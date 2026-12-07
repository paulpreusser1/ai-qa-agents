---
name: jira-task-create
description: Create a Jira Task ticket quickly with a discipline prefix, description, and acceptance criteria. Use when user wants to create a Jira task, file a ticket, add work to Jira, or mentions creating a task/ticket.
version: 1.0.0
changed: 2026-12-07
---

# Jira Task Create

## Quick Start

Read config → gather info → create ticket.

All project keys, issue types, field ids, option ids and discipline prefixes come from
`config/jira.config.json`. See `REFERENCE.md` for how each is used.

## Workflow

### Step 1: Load config

Read `config/jira.config.json`.

**If the file is missing, stop** and tell the user:
`config/jira.config.json missing — copy config/jira.config.example.json and fill in your project`.

Use from it: `cloud_id` / `site_url`, `projects.tasks` (fall back to `projects.default`),
`issue_types.task`, `priorities`, `discipline_prefixes`, `fields`, `options`, `defaults.task`,
`labels.ai_assisted`.

Resolve the site: `cloud_id` if set, else call `getAccessibleAtlassianResources` (pick the site
matching `site_url` or `$JIRA_BASE_URL` when there are several). A field or issue type whose `id`
is `""` is "not configured": Step 3 discovers it.

---

### Step 2: Gather issue fields

Open with the target project inline so the user can correct it:

_"Creating in **{projects.tasks}** — here's what I need:"_

Then ask (combine into one message):

- **Discipline** — what type of work? List the entries of `discipline_prefixes` as
  `{prefix} {meaning}`. If the list is empty, skip this question and use no prefix.
- **Title** — short imperative phrase (the skill prepends the prefix)
- **Description** — what needs to be done and why
- **Acceptance Criteria** — numbered list of done conditions
- **Parent ticket** — "Link to a parent epic or story? (key like PROJ-123, or skip)"
- **Placement** — "Add to the **current sprint** or the **backlog**?"

---

### Step 3: Resolve what the config leaves open

Only when needed; skip entirely when everything below is configured.

- **Issue type id** (`issue_types.task.id` is `""`): call `getJiraProjectIssueTypesMetadata`
  for the project and match `issue_types.task.name`.
- **Required fields**: call `getJiraIssueTypeMetaWithFields` (project, issue type id). For each
  field that is required and not covered by `defaults.task`, ask the user (allowed values come
  from the response).
- **Field or option ids** that are `""` in the config but needed (sprint, development type, …):
  find them in the same response by `name` (fields) or label (options). Use them for this run
  and tell the user which id to paste into `config/jira.config.json`.
- **Current sprint** (only if the user chose sprint): run via `searchJiraIssuesUsingJql`
  ```
  project = {projects.tasks} AND sprint in openSprints() ORDER BY created DESC
  ```
  and read the sprint `id` from `fields.sprint.id` of any returned issue. If nothing is returned,
  warn _"Couldn't resolve the current sprint — adding to backlog instead."_ and omit the sprint
  field.

---

### Step 4: Build and create the ticket

**Summary format:** `{prefix} <title>`

**Description (markdown):**
```
## Description
{description}

## Acceptance Criteria
1. {criterion}
2. {criterion}
```

**Silent defaults** (apply unless the user stated otherwise):
- Every role in `defaults.task`, set to its option id from `options.<role>`.
- **Priority**: `priorities.default`, as `{"id": priorities.levels[<name>]}`.
- **Label**: `labels.ai_assisted`, if non-empty.

Call `createJiraIssue`:
```json
{
  "cloudId": "<resolved>",
  "projectKey": "<projects.tasks>",
  "issueTypeName": "<issue_types.task.name>",
  "summary": "<prefix> <title>",
  "description": "<formatted description>",
  "contentFormat": "markdown",
  "parent": "<PROJ-123 or omit>",
  "additional_fields": {
    "<fields.sprint.id>": [{"id": "<sprint id>"}],
    "<fields.<role>.id>": {"id": "<option id>"},
    "priority": {"id": "<priority id>"},
    "labels": ["<labels.ai_assisted>"]
  }
}
```

Omit any field whose id is empty, the sprint field if the user chose backlog or resolution
failed, and `parent` if not provided. `parent` is a top-level parameter, never inside
`additional_fields`.

---

### Step 5: Confirm

After creation, output:
```
Created: {KEY} — {site_url}/browse/{KEY}
```
