---
name: qa-review-design
description: Design fidelity review of a Jira ticket. Compares the app's implementation against the linked Figma frames using computed CSS from the DOM and screenshot comparison, reports deviations, and writes back to Jira. Needs the playwright and figma MCP servers.
version: 1.0.0
changed: 2026-12-07
---

**Design review persona: a trained eye for implementation fidelity.**
Find every deviation between the Figma design and the app: typography, colour, spacing,
component types, copy, layout. You are not testing functionality; you are auditing how
accurately the build matches the design.

---

## Invocation

```
/qa-review-design PROJ-123
```

**Requirements:** the playwright and figma MCP servers must be active, and `FIGMA_API_KEY` set
in `~/.claude.env`. Playwright holds the authenticated app session; every DOM read and
screenshot in this run goes through it. If either server is unavailable, stop:

> Design review needs the playwright and figma MCP servers.
> Run `bash scripts/enable-figma.sh`, restart Claude Code, and re-run this command.

## The loop

| Step | What | Skill |
|---|---|---|
| 1 | Run id, KB sync, environment, output dir, design-token map | `scripts/design-tokens.sh` |
| 2 | Read the Jira ticket | `jira-read` |
| 3 | Read the Figma frames | `figma-read` |
| 3b | Source branch check | — |
| 4 | Navigate the app, one screenshot per frame | `app-navigate` |
| 5 | Computed CSS per view | `dom-inspect` |
| 6 | Compare design and build | `design-compare` |
| 7 | Write the report | — |
| 8–9 | Attach the report to Jira, add the label | `jira-attach` |
| 9.5 | Capture learnings, publish the KB | `capture-learnings` |
| 10–11 | Summary, offer to file bugs | — |

Every step runs in this agent; this command spawns no subagents.

---

## Constants

```
AI_LABEL = labels.ai_assisted from config/jira.config.json, else "ai-assisted"
```

---

## Step 1 — Preflight and output directory

**Run id and knowledge base**

This is the first action of the run. Nothing under `.claude/rules/` or in the knowledge base
is read before `sync.sh` has run: a read made earlier carries no run id.

```bash
KB="${QA_AGENTS_KB_PATH:-$CLAUDE_PROJECT_DIR/../ai-qa-agents-kb}"
RUN_ID="{TICKET-KEY}-$(date +%Y%m%d)-$(git config user.email | cut -d@ -f1)"
echo "$RUN_ID"
bash "$KB/bin/sync.sh" "$RUN_ID"
```

Print `Run id: {run_id}`. Then act on what `sync.sh` printed:

- `KB_OK {n}`: the knowledge base is live with {n} active facts. Proceed.
- `KB_ABSENT`: print this once, carry on without facts, and never fail the run over it:

  > ⚠️ Knowledge base absent at $QA_AGENTS_KB_PATH — running without facts

Pass `run_id` to capture-learnings in Step 9.5.

Orchestrator retrieval, as CLAUDE.md describes: `Read` `.claude/rules/orchestrator.md`
(`k-orchestrator`) and `$KB/index/orchestrator.md` before Jira is written. Keep your own
`canon_loaded`, `kb` and `facts_read`, and add those each skill step reports.

**Active environment**

```
profile  = ${APP_PROFILE:-default}
base_url = $APP_BASE_URL
api_url  = ${APP_API_URL:-none}
```

The values come from `profiles/<profile>.env`, loaded by the SessionStart hook
(`profiles/README.md`). If `APP_BASE_URL` is unset, stop and tell the user to copy
`profiles/default.env.example` to `profiles/default.env`. Print:
`Environment: {profile} ({base_url}, API {api_url})`.

If `config/app.md` is missing, print once
`config/app.md missing — using generic defaults (copy config/app.md.example)` and continue.

**Output directory**

```
output_dir = .claude/output/commands/qa-review-design/{TICKET-KEY}-{YYYYMMDD}
```

```bash
mkdir -p {output_dir}/screenshots/figma {output_dir}/screenshots/app {output_dir}/figma-notes {output_dir}/dom
```

Layout:
- `screenshots/figma/NN-<state>.png`: Figma PNG exports (figma-read)
- `screenshots/app/NN-<state>.png`: app screenshots, one per frame (app-navigate)
- `figma-notes/NN-<state>.md`: per-frame structural notes (figma-read)
- `dom/`: per-view DOM dumps (dom-inspect)
- `tokens.json`: design-token map (below)

**Design-token map**

```bash
bash scripts/design-tokens.sh "{output_dir}/tokens.json"
```

The script reads the `:root` block of `$APP_DESIGN_TOKENS_FILE` (relative to `$APP_SRC_PATH`,
or absolute) and writes `tokens` (token → value), `by_value` (value → tokens) and
`figma_typography` (from the optional `config/figma-typography.tsv`). dom-inspect and
design-compare match a computed value to its token name first and the raw value second, so a
deviation can be reported as the wrong token rather than only the wrong colour.

- Exit 0, `TOKENS_OK <n>` → continue.
- Exit 4, `TOKENS_ABSENT` (`APP_DESIGN_TOKENS_FILE` unset) → print
  `Design tokens: not configured — comparing raw values.` and continue; dom-inspect then
  reports `tokens_file: "absent"`.
- Any other non-zero exit → stop and show the user the script's stderr.

---

## Step 2 — Read the Jira ticket

`Read` and follow `.claude/skills/jira-read/SKILL.md`, with knowledge-base retrieval as
CLAUDE.md describes. Pass `{ "ticket_key": "{TICKET-KEY}" }`.

Capture the output as `ticket`. If `ticket.error` is present, stop and report it. If
`ticket.figma_urls` is empty or null, stop:

> No Figma URL found in this ticket. Design review needs a linked Figma frame.
> Add a Figma URL to the ticket and re-run.

---

## Step 3 — Read the Figma frames

`Read` and follow `.claude/skills/figma-read/SKILL.md`, with knowledge-base retrieval as
CLAUDE.md describes. Pass:

```json
{ "ticket": [ticket], "output_dir": "[output_dir]" }
```

Capture the output as `figma`. Keep `figma.errors` for the report.

---

## Step 3b — Source branch check

A review of the wrong branch produces a confident report about code that was never under test.
Before touching the app:

```bash
CURRENT_BRANCH=$(git -C "${APP_SRC_PATH}" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "unknown")
BASE_BRANCH=$(git -C "${APP_SRC_PATH}" symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | sed 's@^refs/remotes/origin/@@')
```

If `APP_SRC_PATH` is unset, report the branch as `unknown`, add a Designer Note
("source branch not verified: APP_SRC_PATH unset") and continue.

If `{TICKET-KEY}` is not in `CURRENT_BRANCH` (case-insensitive), look for it in the branch's
commit subjects:

```bash
[ -n "$BASE_BRANCH" ] || { echo "NO_ORIGIN_HEAD"; exit 1; }
git -C "${APP_SRC_PATH}" log --oneline "origin/${BASE_BRANCH}"..HEAD | grep -i "{TICKET-KEY}"
```

`NO_ORIGIN_HEAD` means the check could not run, not that the branch is foreign. Report:

> ⚠️ Cannot verify the branch: `origin/HEAD` is not set in `${APP_SRC_PATH}`.
> Run `git -C "${APP_SRC_PATH}" remote set-head origin --auto` and re-run.

If neither the branch name nor a commit carries the key, stop:

> ⚠️ The checked-out source branch does not belong to this ticket.
> **Ticket:** {TICKET-KEY} · **Branch:** `{CURRENT_BRANCH}`
>
> Check out the ticket's branch in `${APP_SRC_PATH}` and re-run, or reply **proceed** to
> review this branch anyway.

On **proceed**, carry the mismatch into the report header and every issue filed from this run.

---

## Step 4 — Navigate the app

`Read` and follow `.claude/skills/app-navigate/SKILL.md`, with knowledge-base retrieval as
CLAUDE.md describes. It owns login (`scripts/app-login.sh`, only when the browser is signed
out). Pass:

```json
{ "ticket": [ticket], "output_dir": "[output_dir]", "frame_map": [figma.frame_map] }
```

Capture the output as `navigation`. If `navigation.error` is present, stop and report it.

With `frame_map`, `navigation.sub_views` has one entry per Figma frame, in frame order, keyed
by `view` = the frame's `state`, each with the `viewport` its screenshot was taken at. A frame
missing from `sub_views` was unreachable: its note is in `navigation.initial_observations`;
report it under Figma Errors.

---

## Step 5 — DOM inspection

`Read` and follow `.claude/skills/dom-inspect/SKILL.md`, with knowledge-base retrieval as
CLAUDE.md describes. Pass:

```json
{
  "sub_views": [navigation.sub_views],
  "design_tokens": [figma.design_tokens],
  "frame_map": [figma.frame_map],
  "tokens_path": "{output_dir}/tokens.json",
  "output_dir": "[output_dir]"
}
```

Capture the output as `dom`.

---

## Step 6 — Design comparison

`Read` and follow `.claude/skills/design-compare/SKILL.md`, with knowledge-base retrieval as
CLAUDE.md describes. Pass:

```json
{
  "figma": [figma],
  "dom": [dom],
  "sub_views": [navigation.sub_views],
  "frame_map": [figma.frame_map],
  "tokens_path": "{output_dir}/tokens.json",
  "output_dir": "[output_dir]"
}
```

Capture the output as `comparison`. When done, call `browser_close` (`No open tabs` counts as
success).

---

## Step 7 — Write the report

Write `{output_dir}/design-review-report.md`. Two rules:

- **Scope split.** A deviation is **in scope** when the element or property is covered by the
  ticket's acceptance criteria or by the branch's changes. It is **adjacent** when it is in the
  Figma frame but belongs to other work. Count only in-scope deviations in the header total;
  list adjacent ones separately.
- **Token column.** design-compare returns `token` (expected) and `matched_tokens` (tokens whose
  value equals the actual value). Write it as `value = token X (expected Y)`. A token mismatch
  is an inference from the value, not proof of what the stylesheet references; never phrase it
  as "wrong token used". When `dom.tokens_file` is `"absent"`, write `—` and say so in Designer
  Notes.

```markdown
# Design Review — {TICKET_KEY}: {summary}
**Reviewed on:** {profile} ({base_url}) | **Date:** {date}
**Branch:** `{CURRENT_BRANCH}` | **Viewport:** {WxH when every view used the same, else "per view, see below"}
{⚠️ **Branch mismatch:** reviewed `{CURRENT_BRANCH}`, which does not carry {TICKET_KEY}. — only after **proceed** in Step 3b}
**Views checked:** {sub_views[*].view}
**Total deviations found (in scope):** {n} | **Adjacent:** {n}

---

## Findings by View

### {view} — {url}{ · WxH, when viewports differ}

#### Matching (verified)

| Element | Property | Value | Token | Method |
|---------|----------|-------|-------|--------|
| Primary button | background-color | #2563eb | --primary-600 | computed-css |
| Body text | font-size | 14px | --font-size-m | computed-css |

#### Deviations — In scope (acceptance criteria)

| # | Element | Property | Expected (Figma) | Actual (app) | Token | Method | Severity |
|---|---------|----------|------------------|--------------|-------|--------|----------|
| 1 | Heading | color | #374151 (Gray/Gray-700) | #6b7280 | #6b7280 = token --gray-500 (expected --gray-700) | computed-css | Medium |
| 2 | Status badge | component type | Pill with label | Dot indicator | — | screenshot | Medium |

#### Deviations — Adjacent (same frame, other work)

| # | Element | Property | Expected (Figma) | Actual (app) | Token | Method | Severity |
|---|---------|----------|------------------|--------------|-------|--------|----------|
| 3 | Sidebar heading | font-size | 16px (Headings/H2) | 14px | 14px = token --font-size-m (expected none) | computed-css | Low |

---

## ✅ Views with No Deviations
- {view}

## ⚠️ Figma Errors
{frames that could not be read or reached, or "None"}

## Designer Notes
1. {observations that would improve future reviews: detached components, unnamed frames,
   missing style definitions, token map not configured}
```

**Number every deviation and every note.** The `#` column runs on across all views and both
tables (never restarting per view), so a developer or designer can refer to "deviation 7".

---

## Step 8 — Attach the report to Jira

`Read` and follow `.claude/skills/jira-attach/SKILL.md`, with knowledge-base retrieval as
CLAUDE.md describes. Pass:

```json
{ "issue_key": "{TICKET-KEY}", "files": ["{output_dir}/design-review-report.md"] }
```

---

## Step 9 — Add the label

Merge `AI_LABEL` into the ticket's labels as `.claude/rules/orchestrator.md` requires: Jira
replaces the whole `labels` array, so re-fetch `labels` with `getJiraIssue` right before the
edit, add `AI_LABEL`, write the merged array with `editJiraIssue`, and check the response still
carries every earlier label. Get the `cloudId` as `jira-read` does if not already in hand. On
any failure, note it in the summary and continue.

---

## Step 9.5 — Capture learnings

This runs in **this** agent and is not optional: the summary cannot be filled in without it.

`Read` and follow `.claude/skills/capture-learnings/SKILL.md`, with knowledge-base retrieval as
CLAUDE.md describes. Pass:

```json
{
  "run_id": "[run_id]",
  "output_dir": "[output_dir]",
  "canon_loaded": [every canon_loaded id recorded at each step, deduplicated],
  "facts_read": [every facts_read id recorded at each step, deduplicated]
}
```

Never invent ids. The skill ends by running `$KB/bin/publish.sh`; note what it printed
(`LOCAL_ONLY`, `PUSHED`, `NOT_PUSHED` or `NOTHING_TO_PUBLISH`) for the summary.

---

## Step 10 — Completion summary

```
✅ Design Review complete: {TICKET_KEY} — {summary}
Views checked: {n}
Deviations found: {n} in scope, {n} adjacent (Critical: {n} | High: {n} | Medium: {n} | Low: {n})
Design tokens: {present / not configured}
Artifact uploaded to Jira: {yes / no — reason}
Label applied: {AI_LABEL} {yes / no — reason}
Files saved: {output_dir}
📚 Learnings: {n} facts, {n} recurrences, {n} none
🔁 Published: {LOCAL_ONLY | PUSHED | NOT_PUSHED | NOTHING_TO_PUBLISH}
⭐ Promotions ready: {n} (see $QA_AGENTS_KB_PATH/promotions/pending.md)
🩺 KB maintenance due
```

Fill the four knowledge-base lines exactly as capture-learnings "Output" specifies. Promotion
to canon is never part of a run: never edit `.claude/rules/` and never write a `promote` row.

Then show the full report inline.

---

## Step 11 — Offer to file bugs

**In scope.** For in-scope deviations of severity High or Critical:

> Found {n} High/Critical deviation(s) in scope. Reply **file bugs** to create Jira tickets,
> or name the ones to file.

Wait for explicit confirmation. Never file bugs on your own.

**Adjacent.** These belong to other work, so they are not bugs on this ticket and are not part
of the offer above. If the report lists any:

> Found {n} adjacent deviation(s): in the Figma frame but outside this ticket's acceptance
> criteria. Reply **route to designer** to hand the list to the designer, **separate ticket**
> to file them as one new ticket, or **skip** to leave them in the report only.

On **separate ticket**, confirm summary and body with the user before filing. On **route to
designer**, print the adjacent table and the report path and stop. Never file adjacent findings
against `{TICKET-KEY}`.
