---
name: bug-report
description: Bug intake, local reproduction, evidence capture and root-cause analysis, ending in a Jira bug ticket you confirm before filing. Internal by default; add --external for client-reported issues.
version: 1.0.0
changed: 2026-12-07
---

Coordinate a bug intake, reproduction, evidence gathering and root-cause analysis session.
Produce a complete Jira bug ticket and, if the bug was reproduced, an attached RCA report.

**Core principle: recommend, never act autonomously.** Show the reporter the draft ticket
before filing anything. Wait for explicit confirmation before creating any Jira issue or
uploading any attachment.

---

## Invocation

```
/bug-report                        # new bug, internal
/bug-report --external             # new bug, client-reported
/bug-report PROJ-123               # existing internal ticket: skip pre-filled fields
/bug-report PROJ-123 --external    # existing external ticket
```

## Constants

```
AI_LABEL = labels.ai_assisted from config/jira.config.json ("ai-assisted" if the file is missing)
```

Applied to every ticket this command files. It is never shown to the reporter during intake
and never needs a decision.

---

## Step 1 - Preflight

**Run id and knowledge base.** This is the first action of the run. Nothing under
`.claude/rules/` or in the knowledge base is read before `sync.sh` has run: an earlier read
carries no run id.

`{TICKET-KEY}` is the provided key, or the literal `NEW` when none was given. The run id is
stamped into rows written during the run and is never rewritten after filing.

```bash
KB="${QA_AGENTS_KB_PATH:-$CLAUDE_PROJECT_DIR/../ai-qa-agents-kb}"
RUN_ID="{TICKET-KEY}-$(date +%Y%m%d)-$(git config user.email | cut -d@ -f1)"
echo "$RUN_ID"
bash "$KB/bin/sync.sh" "$RUN_ID"
```

Print `Run id: {run_id}`, then act on what `sync.sh` printed:

- `KB_OK {n}`: the knowledge base is live with {n} active facts. Proceed.
- `KB_ABSENT`: print this warning exactly once and carry on without facts:

  > Warning: knowledge base absent at $QA_AGENTS_KB_PATH, running without facts

  Never repeat it, and never fail the run over it.

Pass `run_id` to every subagent prompt and to capture-learnings in Step 10.

Orchestrator retrieval, as CLAUDE.md describes: `Read` `.claude/rules/orchestrator.md`
(canon `k-orchestrator`, plus `k-qa-workflow-common`) and `$KB/index/orchestrator.md` before
any subagent is spawned or Jira is written. Keep your own `canon_loaded`, `kb` and
`facts_read`.

**Environment.** Resolve `profile = ${APP_PROFILE:-default}`, `base_url = $APP_BASE_URL`
and `api_url = ${APP_API_URL:-none}`. If `APP_BASE_URL` is unset, stop with the hint
`copy profiles/default.env.example to profiles/default.env and set APP_BASE_URL`. Print
`Environment: {profile} ({base_url}, API {api_url})`. Values come from `profiles/<profile>.env`,
loaded by the SessionStart hook (`profiles/README.md`).

**App config.** If `config/app.md` is missing, print once
`config/app.md missing - using generic defaults (copy config/app.md.example)` and continue.

**Seeding route.** If `APP_API_URL` is set print `Seeding: API ($APP_API_URL)` and set
`seeding = "api"`; otherwise print `Seeding: none - missing data will be listed as blocked-data`
and set `seeding = "none"`. Never write to the database directly.

**Jira config.** `config/jira.config.json` drives labels, issue types, field ids and sprint
lookup. If it is missing, intake and reproduction still run, but filing (Step 7) stops with
`config/jira.config.json missing - copy config/jira.config.example.json and fill in your project`.

**Existing ticket.** If a key was provided, run `.claude/skills/jira-read/SKILL.md` (read it
with `Read`, retrieval as CLAUDE.md describes) or call `getAccessibleAtlassianResources` then
`getJiraIssue`. Note which fields are already populated; intake skips them. Without a key,
go straight to intake. Bug type is `internal` unless `--external` is present.

**Output directory.**

- Ticket key given: `output_dir = .claude/output/commands/bug-report/{TICKET-KEY}-{YYYYMMDD}`
- No key: `output_dir = .claude/output/commands/bug-report/new-{YYYYMMDD-HHMMSS}`

Run `mkdir -p {output_dir}/screenshots/evidence`.

---

## Step 2 - Intake

Internal: `Read` and follow `.claude/skills/bug-intake-internal/SKILL.md`.
External: `Read` and follow `.claude/skills/bug-intake-external/SKILL.md` (it stops if
`issue_types.external_bug.enabled` is false in the Jira config; relay that to the user).
Retrieval as CLAUDE.md describes.

Pass:
- `existing_ticket`: Jira issue object or null
- `reporter`: current user

Collect the intake JSON before proceeding. External intake returns `source`, `customer_impact`,
`severity`, `priority_id` and `discussion_link` among its keys.

**Sprint resolution (internal bugs only).** If the intake has `"sprint": "current"`, resolve
the active sprint id now. Never ask the reporter for an id.

```
searchJiraIssuesUsingJql with:
  jql: "project = {projects.bugs} AND sprint in openSprints() ORDER BY created DESC"
  fields: ["<fields.sprint.id from config>"]
  maxResults: 1
```

Read the id from `issues[0].fields.<sprint field id>[0].id` and store it as
`active_sprint_id`. No open sprint: `active_sprint_id: null`, note it in the draft. If
`fields.sprint.id` is empty, look the field up by name and tell the user which id to paste
into the config. `"sprint": "backlog"`: `active_sprint_id: null` and omit the sprint field.
External bugs always omit the sprint field.

---

## Step 3 - Reproduce and gather evidence (subagent)

Spawn a **general-purpose subagent** with the Agent tool. Substitute real values inline:

> run_id: [run_id]
>
> `Read` and follow `.claude/skills/bug-reproduce/SKILL.md`, with knowledge-base retrieval as
> CLAUDE.md describes.
>
> Input:
> ```json
> {
>   "intake": [intake JSON],
>   "area_url": "[intake.area_url]",
>   "reproduction_steps": [intake.reproduction_steps],
>   "branch": "[branch checked out in $APP_SRC_PATH, or omit]",
>   "seeding": "[seeding]",
>   "output_dir": "[output_dir]"
> }
> ```
>
> If the verdict is `reproducible: true` or `"partial"`, continue immediately: `Read` and
> follow `.claude/skills/bug-evidence/SKILL.md` (same retrieval) in the same browser
> session. Do not close or navigate away between the two skills. Input:
> ```json
> {
>   "intake": [intake JSON],
>   "reproduce": [reproduce output],
>   "area_url": "[intake.area_url]",
>   "output_dir": "[output_dir]"
> }
> ```
>
> Return one JSON object:
> ```json
> {
>   "reproduce": { /* reproduce output contract */ },
>   "evidence": { /* evidence output contract, or null if not reproduced */ },
>   "canon_loaded": ["<canon id>", ...],
>   "kb": "ok" | "absent",
>   "facts_read": ["<fact id>", ...]
> }
> ```

Take the branch from `git -C "${APP_SRC_PATH}" branch --show-current` when `APP_SRC_PATH` is
set. Split the result into `reproduce_output` and `evidence_output`.

**Reproduction gate**

| Verdict | Action |
|---------|--------|
| `reproducible: true` | Continue to Step 4 |
| `reproducible: "partial"` | Continue to Step 4; note partial reproduction in the ticket |
| `reproducible: false` | Skip Step 4; go to Step 5 (lean ticket, no RCA) |

---

## Step 4 - Root cause analysis (subagent, reproduced bugs only)

Spawn a **general-purpose subagent**:

> run_id: [run_id]
>
> `Read` and follow `.claude/skills/root-cause-analysis/SKILL.md`, with knowledge-base
> retrieval as CLAUDE.md describes.
>
> Input:
> ```json
> {
>   "intake": [intake JSON],
>   "reproduce": [reproduce_output],
>   "evidence": [evidence_output]
> }
> ```
>
> Return the RCA output contract from the skill, with `canon_loaded`, `kb` and `facts_read`
> added as top-level keys.

Capture the result as `rca_output`.

---

## Step 5 - Assemble the ticket draft

Field ids and option ids come from `config/jira.config.json` by role, as described in
`.claude/skills/bug-intake-internal/jira-fields-reference.md` (internal) or
`.claude/skills/bug-intake-external/jira-fields-external-reference.md` (external). A field
whose `id` is empty is omitted from the payload (or discovered by name, see those files).

### If reproduced (full ticket)

If `reproducible: "partial"`, append to Additional Information:
`Partial reproduction only: behaviour observed intermittently or under specific conditions. See Agent Reproduction Note in description.`
and add this section to the description:

```
## Agent Reproduction Note
This issue was only partially reproduced. [reproduce.verdict_notes]
```

**Internal bugs**, by field role:

```
summary:              [intake.summary]
reproduction_steps:   [intake.reproduction_steps as numbered list]
expected_behavior:    [intake.expected_behaviour]
actual_behavior:      [intake.actual_behaviour]
environment:          Local - branch: `[reproduce.branch]` (app)
additional_info:
  ## Observations
  [evidence summary: console errors, network failures, server error log exceptions;
   "server error log not configured" when debug_exceptions is "not configured"]
  ## Root Cause Analysis
  Fault domain: [rca.fault_domain] | Confidence: [rca.confidence] (AI-assisted)
  [rca.hypothesis]
  [rca.investigation_note if present]
sprint:               [active_sprint_id, or omitted for backlog]
labels:               [AI_LABEL]
description (markdown):
  [1-2 plain sentences from intake.actual_behaviour and the RCA hypothesis, written for a
   developer reading the ticket cold: no jargon, no field labels. Example: "Saving the Email
   template overwrites the SMS and Push templates with empty content."]
```

If the Jira project uses a single `task_description` field instead of `description` (see the
reference file), put the description there.

**External bugs:** fold everything into the description using the template in
`.claude/skills/bug-intake-external/jira-fields-external-reference.md`, add the RCA as a
final section, and always include the `AI_LABEL` label.

### If not reproduced (lean ticket)

Intake data only: summary, reproduction steps, expected/actual (internal) or folded into the
description (external), additional information, `AI_LABEL`, and this description:

```
## Agent Reproduction Note
This bug could not be reproduced on the local environment by the AI QA agent following the
provided reproduction steps. Root cause analysis was not performed. The ticket has been
filed with the reporter's description for manual investigation.
```

---

## Step 6 - Show the draft and confirm

Display the full draft. Ask:

> "Does this look correct? Reply **yes, file it** to create the Jira ticket, or tell me what
> to change."

Create nothing until you receive explicit confirmation. Apply requested edits and show the
updated draft before filing.

---

## Step 7 - File the ticket

If `config/jira.config.json` is missing, stop with
`config/jira.config.json missing - copy config/jira.config.example.json and fill in your project`
and print the draft so nothing is lost.

On confirmation call `createJiraIssue` (Atlassian MCP) with project `projects.bugs`, the
issue type from `issue_types.internal_bug` (or `external_bug`) and the field ids from the
reference file. Capture the returned key (e.g. `PROJ-124`).

Not reproduced: file the ticket, then go to Step 9. Reproduced: continue to Step 8.

---

## Step 8 - Create and attach the RCA report (reproduced bugs only)

If `output_dir` is a temp folder (starts with `new-`), rename it now and use the new path
from here on:

```bash
mv {output_dir} .claude/output/commands/bug-report/{ISSUE_KEY}-{YYYYMMDD}
```

Write `{output_dir}/rca.md`:

```markdown
# Root Cause Analysis - [ISSUE_KEY]
**Bug:** [intake.summary]
**Date:** [today]
**Confidence:** [rca.confidence]
**Filed by:** AI QA agent (`ai-assisted`)

## Fault Domain
[rca.fault_domain]

## Hypothesis
[rca.hypothesis]

## Evidence Summary

### Console Errors
[evidence.console_errors, one bullet each]

### Network Anomalies
[evidence.network_failures, one bullet each]

### Server Error Log
[evidence.debug_exceptions; "Not configured" when it is the string "not configured";
 "No exceptions found" when no_exceptions_found is true]

## Investigation Note
[rca.investigation_note or "Investigation reached depth 2 with no additional notes."]

## Reproduction Screenshots
[screenshot paths from the reproduce and evidence outputs]
```

Attach with the helper. Never call `curl` directly: the helper fixes the method and the Jira
REST path, and reads `JIRA_BASE_URL`, `JIRA_EMAIL` and `JIRA_API_TOKEN` itself (falling back
to `~/.claude.env`):

```bash
bash scripts/jira-attach.sh [ISSUE_KEY] {output_dir}/rca.md [evidence.bug_highlight_screenshot]
```

Pass the highlight screenshot in the same call; omit it when the evidence skill produced
none. The helper prints `OK <code> <file>` or `FAIL <code> <file>` per file and never aborts
the batch on one failure. Exit `2` means a usage or environment problem and nothing was
attempted (the message names the missing variable). On exit `2`, or a `FAIL` for `rca.md`,
tell the reporter:

> "RCA report saved to `{output_dir}/rca.md`. Please attach it to the ticket manually."

and print the markdown inline. A `FAIL` on the screenshot alone goes in the summary without
aborting.

---

## Step 9 - Agent comment (not reproduced only)

If `reproducible: false`, add a Jira comment with `addCommentToJiraIssue`:

> "This bug could not be reproduced on the local environment by the AI QA agent following the
> provided reproduction steps. Root cause analysis was not performed. The ticket has been
> filed with the reporter's description for manual investigation."

---

## Step 10 - Capture workflow learnings

`Read` and follow `.claude/skills/capture-learnings/SKILL.md`, with retrieval as CLAUDE.md
describes. Pass:

```json
{
  "run_id": "[run_id]",
  "output_dir": "[output_dir]",
  "canon_loaded": [every `canon_loaded` id returned by a subagent plus your own, deduplicated],
  "facts_read": [every `facts_read` id returned by a subagent plus your own, deduplicated]
}
```

This step runs in **this** agent, not a subagent: the run is already in context. It is not
optional; the summary below cannot be filled in without it. A subagent that returned no ids
contributes nothing: never invent ids. Note what `bin/publish.sh` printed at the end of the
skill (`LOCAL_ONLY`, `PUSHED`, `NOT_PUSHED` or `NOTHING_TO_PUBLISH`); the summary reports it
verbatim.

---

## Completion summary

```
Bug filed: [ISSUE_KEY] - [summary]
Reproduced: [yes / no / partial]
RCA confidence: [high / medium / low / n/a]
RCA report attached: [yes / no]
Bug highlight screenshot attached: [yes / no / n/a - not reproduced]
Label applied: [AI_LABEL]
Learnings: {n} facts, {n} recurrences, {n} none
Published: {LOCAL_ONLY | PUSHED | NOT_PUSHED | NOTHING_TO_PUBLISH}
Promotions ready: {n} (see $QA_AGENTS_KB_PATH/promotions/pending.md)
KB maintenance due
```

Fill the four knowledge-base lines exactly as `.claude/skills/capture-learnings/SKILL.md`
"Output" specifies. Promotion to canon is never part of a run: the promotions line points at
`promotions/pending.md` and the user promotes from there. Never edit `.claude/rules/` and
never write a `promote` row.
