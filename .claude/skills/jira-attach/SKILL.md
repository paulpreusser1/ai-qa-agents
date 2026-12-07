---
name: jira-attach
description: Upload one or more files as attachments to a Jira ticket via the Jira REST API. Uploads all files at the end of the run, never mid-run.
version: 1.0.0
changed: 2026-12-07
---

Upload one or more files as attachments to a Jira ticket via the Jira REST API.
Uploads all files at the end of the run — one POST request per file, executed sequentially.
Never uploads mid-run.

---

## Inputs

```json
{
  "issue_key": "PROJ-123",
  "files": [
    ".claude/output/commands/qa-review/PROJ-123-20260101/test-plan.md",
    ".claude/output/commands/qa-review/PROJ-123-20260101/qa-report.md"
  ]
}
```

---

## Instructions

### Step 1 — Check environment variables

```bash
[ -f "$HOME/.claude.env" ] && source "$HOME/.claude.env"
if [[ -z "$JIRA_BASE_URL" || -z "$JIRA_EMAIL" || -z "$JIRA_API_TOKEN" ]]; then
    echo "MISSING"
fi
if [[ "$JIRA_BASE_URL" == *api.atlassian.com* ]]; then
    echo "WRONG_HOST"
fi
```

If `WRONG_HOST` is printed, skip the upload and tell the user:
> "Jira attachment skipped — JIRA_BASE_URL points at api.atlassian.com, which is the OAuth
> host and rejects email+API-token basic auth. Set it to your Jira site URL (the address you
> open Jira at, with trailing slash). Files saved locally at: {file paths}"

If any variable is missing, skip the upload and tell the user:
> "Jira attachment skipped — JIRA_BASE_URL, JIRA_EMAIL, or JIRA_API_TOKEN not set in ~/.claude.env.
> Files saved locally at: {file paths}"

> **Note:** These three variables are separate from the Atlassian MCP OAuth login. The MCP is
> used for reading and editing tickets; file attachment uses the Jira REST API directly with an
> API token. The README setup chapter explains how to create one.

### Step 2 — Upload the files

Pass every file in the `files` array to the helper in one call:

```bash
bash scripts/jira-attach.sh {issue_key} {file_path} [{file_path}...]
```

Never call `curl` directly. The helper fixes the method and the
`/rest/api/3/issue/<KEY>/attachments` path, shape-checks the issue key, and hands the
credentials to curl on stdin so the API token never reaches the argument list. Bare `curl`
is not in the permission allow-list precisely so that no run can reach another endpoint.

It prints one line per file — `OK <code> <file>` or `FAIL <code> <file>` — and continues
past a failure rather than aborting the batch. Exit 0 means all uploaded, 1 means at least one
failed, 2 means a usage or environment problem (nothing was attempted). Note any failure in the
completion summary and carry on.

---

## Output contract

```json
{
  "uploads": [
    { "file": "test-plan.md", "status": "success" },
    { "file": "qa-report.md", "status": "failed", "error": "401 Unauthorized" }
  ]
}
```
