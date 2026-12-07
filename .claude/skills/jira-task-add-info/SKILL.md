---
name: jira-task-add-info
description: Add a structured description and acceptance criteria to an existing Jira task. Use when user wants to update a ticket's description, fill in details on an existing task, or add acceptance criteria to a Jira issue they already have a key for.
version: 1.0.0
changed: 2026-12-07
---

# Jira Task Add Info

## Quick Start

Get ticket key → ask scoping questions → update ticket.

## Workflow

### Step 1: Resolve the site

Read `config/jira.config.json` if it exists. Use `cloud_id` and `site_url` from it when set.
Otherwise call `getAccessibleAtlassianResources` (pick the site matching `site_url` or
`$JIRA_BASE_URL` when there are several). The config is optional for this skill, unless the
project uses a structured body field (see Step 4).

---

### Step 2: Gather info (single message)

Ask in one message:

1. **Ticket key** — "What's the Jira ticket key? (e.g. PROJ-123)"
2. **What needs to be done?** — Brief description of the work and its purpose
3. **Done conditions** — "List the acceptance criteria (what must be true for this to be complete?)"

If the user already gave the ticket key, skip asking for it.

---

### Step 3: Optionally fetch current ticket title

If you need to confirm context or the user seems unsure, call `getJiraIssue` with the key to
read the current summary. Otherwise skip this call.

---

### Step 4: Build and update the ticket

Format the body as:

```
## Description
{description}

## Acceptance Criteria
1. {criterion}
2. {criterion}
```

Call `editJiraIssue`:
```json
{
  "cloudId": "<resolved>",
  "issueKey": "PROJ-123",
  "description": "<formatted body>",
  "contentFormat": "markdown"
}
```

If `config/jira.config.json` has a `task_description` field with a non-empty `id` and the ticket
uses it instead of `description` (its `description` is empty and that field is filled), write the
body into `fields.task_description.id` instead, via the edit call's field payload.

---

### Step 5: Confirm

After the update, output:
```
Updated: {KEY} — {site_url}/browse/{KEY}
```
