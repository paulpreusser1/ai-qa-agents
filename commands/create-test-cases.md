---
name: create-test-cases
description: Generate a test plan from a Jira ticket (optionally from the branch diff too) and attach it to the ticket.
version: 1.0.0
changed: 2026-12-07
---

Reads the ticket, derives the scenarios that would prove the feature works, writes them to a
test plan and attaches the plan to the ticket. It never opens a browser and never tests
anything. Normally it runs before the code exists; a plan written here is reused by
`/qa-review` once the branch lands.

## Invocation

```
/create-test-cases PROJ-123             # plan -> local file -> attach to Jira + label
/create-test-cases PROJ-123 --diff      # also analyse the branch in $APP_SRC_PATH (diff + regression scope)
/create-test-cases PROJ-123 --no-jira   # skip attachment and label
```

`AI_LABEL` = `labels.ai_assisted` from `config/jira.config.json` (`ai-assisted` when the file is missing).

---

## Step 0 - Preflight

Abort with a fix hint on the first failure.

```bash
KB="${QA_AGENTS_KB_PATH:-$CLAUDE_PROJECT_DIR/../ai-qa-agents-kb}"
RUN_ID="{TICKET-KEY}-$(date +%Y%m%d)-$(git config user.email | cut -d@ -f1)"
bash "$KB/bin/sync.sh" "$RUN_ID"
```

This comes first: nothing under `.claude/rules/` or in the KB is read before `sync.sh` has run.
Print `Run id: {RUN_ID}`, then act on the status line:

- `KB_OK {n}`: proceed.
- `KB_ABSENT`: print once `Knowledge base absent at $QA_AGENTS_KB_PATH - running without facts` and carry on.

Then `Read` `.claude/rules/orchestrator.md` (canon id `k-orchestrator`, plus `k-qa-workflow-common`)
and `$KB/index/orchestrator.md`. Keep your own `canon_loaded`, `kb` and `facts_read`. Pass
`run_id` to every subagent prompt and to capture-learnings.

If `--diff` is set, `APP_SRC_PATH` must be set; otherwise stop with the hint to set it in
`~/.claude.env`. If `config/app.md` is missing, print once `config/app.md missing - using
generic defaults (copy config/app.md.example)` and continue.

Print `Preflight complete.`

## Step 1 - Output directory

`output_dir = .claude/output/commands/create-test-cases/{TICKET-KEY}-{YYYYMMDD}`, then `mkdir -p`.

## Step 2 - Read the ticket

Read and follow `.claude/skills/jira-read/SKILL.md` (KB retrieval as CLAUDE.md describes).
Pass `{ "ticket_key": "{TICKET-KEY}" }`. Capture as `ticket`.

- `ticket.error`: stop and report it.
- `ticket.insufficient_context`: stop and report `ticket.insufficient_context_reason`; the user
  must add detail to the ticket and re-run.

If the ticket names no acceptance criteria and no app area (`affected_module`, a URL), ask the
user to reply **proceed** or **abort**. On proceed, note in the summary that the plan was
generated from incomplete information.

## Step 2.1 - Reuse an existing plan

Run these globs separately and take the newest `test-plan.md` by folder date:

```
.claude/output/commands/qa-review/{TICKET-KEY}-*/test-plan.md
.claude/output/commands/create-test-cases/{TICKET-KEY}-*/test-plan.md
```

If found, tell the user `Found existing test plan at {path}. Reusing it; delete the file to
regenerate.`, load `scenarios` from a `test-plan.json` next to it when present (else parse the
Markdown), set `plan = { plan_file, scenarios, scenario_count }` and skip Steps 2.2 and 3.

## Step 2.2 - Diff and regression scope (`--diff` only)

Spawn one general-purpose subagent (include `run_id`). It reads and follows
`.claude/skills/diff-analyse/SKILL.md` with `{ "ticket": [ticket JSON] }`, then
`.claude/skills/regression-scope/SKILL.md` with `{ "diff": [diff output], "ticket": [ticket JSON] }`,
and returns both outputs plus its `canon_loaded` and `facts_read`. Capture as `diff` and
`regression`. If either returns `error`, say so and continue with both set to `null`.
Without `--diff`, both are `null`.

## Step 3 - Generate the test plan (subagent)

Spawn a general-purpose subagent. Substitute real values into the prompt:

> run_id: [run_id]
>
> Read and follow `.claude/skills/test-plan-generate/SKILL.md` (KB retrieval as CLAUDE.md describes).
>
> Input:
> ```json
> { "ticket": [ticket JSON], "diff": [diff or null], "regression": [regression or null],
>   "pr": null, "output_dir": "[output_dir]" }
> ```
>
> Return the skill's output contract (`plan_file`, `scenario_count`, `scenarios`,
> `canon_loaded`, `kb`, `facts_read`) and also write that object to `[output_dir]/test-plan.json`.
> If `scenario_count` is 0, return `{ "abort": true, "reason": "...", ... }` instead.

Capture as `plan`. If `plan.abort` is true, stop: `Test plan generation produced no scenarios.
{reason} Add acceptance criteria or a more detailed description to the ticket and re-run.`

## Step 4 - Attach the plan and label the ticket

Skip entirely with `--no-jira`.

1. Read and follow `.claude/skills/jira-attach/SKILL.md`. Pass
   `{ "issue_key": "{TICKET-KEY}", "files": ["{plan.plan_file}"] }`. Attach only the plan; the
   other run files are scratch. `plan.plan_file` (not `{output_dir}/test-plan.md`) because a
   reused plan lives in an older folder.
2. Merge `AI_LABEL` into the ticket's labels as `.claude/rules/orchestrator.md` requires:
   re-fetch `labels` with `getJiraIssue` right before the edit, add the label, write the merged
   array with `editJiraIssue`, verify every earlier label survived. Get `cloudId` from
   `config/jira.config.json` or `getAccessibleAtlassianResources`. On failure, note it and continue.

## Step 5 - Capture learnings

Read and follow `.claude/skills/capture-learnings/SKILL.md` in this agent (not a subagent).
Pass `{ "run_id": "[run_id]", "output_dir": "[output_dir]", "canon_loaded": [...], "facts_read": [...] }`, where both lists are
the deduplicated union of your own values and those returned by every subagent. Do not invent ids.
Note what `publish.sh` printed (`LOCAL_ONLY`, `PUSHED`, `NOT_PUSHED`, `NOTHING_TO_PUBLISH`).

## Step 6 - Summary

```
Test cases ready: {TICKET_KEY} - {summary}
Scenarios: {n} ({n} AC / {n} sequence / {n} regression)
Plan: {plan_file} ({generated / reused from {date}})
Attached to Jira: {yes / no - reason}   (or "skipped (--no-jira)")
Label applied: {AI_LABEL} {yes / no - reason}   (or "skipped (--no-jira)")
Files saved: {output_dir}
Learnings: {n} facts, {n} recurrences, {n} none
Published: {LOCAL_ONLY | PUSHED | NOT_PUSHED | NOTHING_TO_PUBLISH | REFUSED - what}
Promotions ready: {n} (see $QA_AGENTS_KB_PATH/promotions/pending.md)
KB maintenance due   (only when capture-learnings reports it)
```

Count `plan.scenarios` by `source` (`AC`, `sequence`, `regression`; `exploratory` if present).
Fill the KB lines as `capture-learnings` "Output" specifies. Never edit `.claude/rules/` and
never write a `promote` row. Then stop: this command files no bugs; the plan on the ticket is
the deliverable.
