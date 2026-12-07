---
name: bug-fix
description: Analyse, plan and implement a fix for a Jira bug ticket, then open a GitHub pull request. Requires an existing ticket key. Optionally specify a target branch with --target-branch.
version: 1.0.0
changed: 2026-12-07
---

Read a filed bug ticket and its RCA report, run three independent codebase analyses in
parallel, reach a consensus on the fix, implement it on a dedicated branch, push it and open
a GitHub pull request. If no RCA report exists locally, one is generated first.

---

## Invocation

```
/bug-fix PROJ-123                            # fix targeting the default branch
/bug-fix PROJ-123 --target-branch release/1.4   # fix targeting a specific branch
```

## Constants

```
SRC_PATH = $APP_SRC_PATH
AI_LABEL = labels.ai_assisted from config/jira.config.json ("ai-assisted" if the file is missing)
```

`APP_SRC_PATH` is required; if unset or not a git repo, stop with a fix hint. The default
target branch is the default branch of `$APP_SRC_PATH` (`git symbolic-ref
refs/remotes/origin/HEAD`), else `main`.

---

## Step 1 - Preflight, ticket and RCA report

**Run id and knowledge base.** This is the first action of the run. Nothing under
`.claude/rules/` or in the knowledge base is read before `sync.sh` has run: an earlier read
carries no run id.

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

Pass `run_id` to every subagent prompt and to capture-learnings in Step 8.

Orchestrator retrieval, as CLAUDE.md describes: `Read` `.claude/rules/orchestrator.md`
(canon `k-orchestrator`, plus `k-qa-workflow-common`) and `$KB/index/orchestrator.md` before
any subagent is spawned or Jira is written. Keep your own `canon_loaded`, `kb` and
`facts_read`.

**Environment.** Resolve `profile = ${APP_PROFILE:-default}`, `base_url = $APP_BASE_URL` and
`api_url = ${APP_API_URL:-none}`; print `Environment: {profile} ({base_url}, API {api_url})`.
If `config/app.md` is missing, print once
`config/app.md missing - using generic defaults (copy config/app.md.example)`.

**Branch note.** The fix is made in `$APP_SRC_PATH`, not in this repo. If the working tree
there has uncommitted changes, stop and ask the user before `bug-fix-implement` checks out
branches.

**Read the ticket.** `Read` and follow `.claude/skills/jira-read/SKILL.md` for the key, with
retrieval as CLAUDE.md describes. Capture the result as `ticket`. If it returns
`{ "error": ... }`, stop and report the error.

**Output directory.** `output_dir = .claude/output/commands/bug-fix/{TICKET-KEY}-{YYYYMMDD}`;
run `mkdir -p {output_dir}`.

**Locate the RCA report.** Look for `.claude/output/commands/bug-report/{TICKET-KEY}-*/rca.md`.

- Found: read it and store as `rca_report`.
- Not found: spawn a general-purpose subagent:

  > run_id: [run_id]
  >
  > `Read` and follow `.claude/skills/root-cause-analysis/SKILL.md`, with knowledge-base
  > retrieval as CLAUDE.md describes.
  >
  > Input:
  > ```json
  > {
  >   "intake": [ticket JSON],
  >   "reproduce": {},
  >   "evidence": {}
  > }
  > ```
  >
  > Use the ticket description, acceptance criteria and any linked evidence in place of the
  > reproduce/evidence outputs. Return the RCA output contract from the skill, with
  > `canon_loaded`, `kb` and `facts_read` added as top-level keys.

  Write the returned output to `{output_dir}/rca.md` and store the content as `rca_report`.

---

## Step 2 - Three independent analyses (parallel)

Spawn **three general-purpose subagents simultaneously**. Each gets identical input and does
a fully independent investigation. Prompt for each (substitute values inline):

> run_id: [run_id]
>
> `Read` and follow `.claude/skills/bug-fix-analyse/SKILL.md`, with knowledge-base retrieval
> as CLAUDE.md describes.
>
> Input:
> ```json
> {
>   "ticket": [ticket JSON],
>   "rca_report": "[full rca_report content]",
>   "src_path": "[value of $APP_SRC_PATH]"
> }
> ```
>
> Return the output contract from the skill, with `canon_loaded`, `kb` and `facts_read` added
> as top-level keys.

Capture results as `analysis_1`, `analysis_2`, `analysis_3`.

---

## Step 3 - Consensus check

Check whether at least 2 of the 3 agents agree on each dimension:

1. **Fault domain**: same value (`frontend` / `backend` / `both`)?
2. **Code location**: same class or function concept? Judge by meaning; exact string match is
   not required.
3. **Fix type**: same category of change?

Write one sentence of justification per dimension.

**Consensus = at least 2 of 3 dimensions match across at least 2 agent reports.**

---

## Step 4a - No consensus

If fewer than 2 dimensions match, add this comment with `addCommentToJiraIssue` and stop:

```
**AI Fix Analysis - No Consensus Reached**

Agent 1: [one-line finding]
Agent 2: [one-line finding]
Agent 3: [one-line finding]

Scoring:
- Fault domain: [agreed / disagreed]
- Code location: [agreed / disagreed]
- Fix type: [agreed / disagreed]

Result: Insufficient consensus. Manual investigation recommended.
```

Report `No consensus - [TICKET-KEY]; agents disagreed on: [failed dimensions]; report added to
Jira ticket.` Do not implement. (Still run Step 8 before ending the run.)

---

## Step 4b - Consensus: write the fix plan

Synthesise the agreeing reports and save `{output_dir}/fix-plan.md`:

```markdown
# Fix Plan - [TICKET-KEY]
**Date:** [today]
**Consensus:** [X/3 dimensions matched]

## Bug Summary
[one sentence from the ticket summary]

## Root Cause
[RCA hypothesis, one paragraph]

## Proposed Fix
**Fault domain:** [agreed value]
**Location:** [agreed code location]
**Fix type:** [agreed fix type]

## Implementation Notes
[synthesised from the agreeing agents: what to change and why]
```

---

## Step 5 - Implementation (subagent)

Spawn a **general-purpose subagent**:

> run_id: [run_id]
>
> `Read` and follow `.claude/skills/bug-fix-implement/SKILL.md`, with knowledge-base
> retrieval as CLAUDE.md describes.
>
> Input:
> ```json
> {
>   "ticket_key": "[TICKET-KEY]",
>   "fix_plan": "[full content of fix-plan.md]",
>   "src_path": "[value of $APP_SRC_PATH]",
>   "target_branch": "[default branch of $APP_SRC_PATH, or the --target-branch value]"
> }
> ```
>
> Return the output contract from the skill, with `canon_loaded`, `kb` and `facts_read`
> added as top-level keys.

Capture the result as `implement_output`. The skill commits and pushes the branch
(`git push -u origin <branch>`); this command opens the pull request in Step 7.

If `implement_output.success` is `false`, add a Jira comment with the error and stop. Do not
open a PR. (Still run Step 8.)

---

## Step 6 - Review the implementation

```bash
git -C "${APP_SRC_PATH}" diff {target_branch}...{implement_output.branch}
```

Verify:
- changes are scoped to the location in the fix plan
- no unrelated files were modified
- the approach matches the fix type in the fix plan
- no obvious regressions

The codebase's pre-commit hooks (linters, tests), if any, already ran during the commit in
Step 5; a successful commit means they passed. Do not re-run them.

If the diff is out of scope or the approach differs from the plan, add a Jira comment
describing the discrepancy and set `review_passed = false`; the PR is opened as a draft.
Otherwise `review_passed = true`.

---

## Step 7 - Open the pull request

Write `{output_dir}/pr-body.md`:

```markdown
## Summary
[one sentence: what was broken and what was fixed]

## Root Cause
[RCA hypothesis]

## Fix
[implement_output.diff_summary]

## Analysis Consensus
Fault domain: [value] | Location: [value] | Fix type: [value]
Confidence: [majority confidence from the agreeing agents]
```

Check `command -v gh >/dev/null && gh auth status >/dev/null 2>&1`. If it fails, set
`pr_url = null`, print `GitHub PR: skipped - gh not installed or not signed in.` and report
the pushed branch so the user can open the PR by hand.

Otherwise run from the source repo (so `gh` resolves the GitHub repo from its `origin`):

```bash
cd "$APP_SRC_PATH"
gh pr create --base {target_branch} --head {implement_output.branch} \
  --title "{TICKET-KEY}: {fix type, one sentence}" \
  --body-file {output_dir}/pr-body.md --label "{AI_LABEL}" [--draft]
```

- Add `--draft` when `review_passed = false`.
- If the label does not exist on the repo, retry once without `--label` and note it.
- Store the URL `gh pr create` prints as `pr_url`. No URL: `pr_url = null` and report the
  branch.

On GitLab, swap `gh pr create` for `glab mr create` (flags in the README's `glab` table).

---

## Step 8 - Capture workflow learnings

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

This step runs in **this** agent, not a subagent. It is not optional; the summary below
cannot be filled in without it. A subagent that returned no ids contributes nothing: never
invent ids. Note what `bin/publish.sh` printed at the end of the skill (`LOCAL_ONLY`,
`PUSHED`, `NOT_PUSHED` or `NOTHING_TO_PUBLISH`); the summary reports it verbatim.

---

## Completion summary

```
Fix complete: [TICKET-KEY] - [ticket.summary]
Branch:    [implement_output.branch]
PR:        [pr_url]
Consensus: [X/3 dimensions agreed]
Browser:   [passed on attempt N / failed - see Jira comment]
Test:      [written / not written]
Review:    [passed / draft - see Jira comment]
Learnings: {n} facts, {n} recurrences, {n} none
Published: {LOCAL_ONLY | PUSHED | NOT_PUSHED | NOTHING_TO_PUBLISH}
Promotions ready: {n} (see $QA_AGENTS_KB_PATH/promotions/pending.md)
KB maintenance due
```

Fill the four knowledge-base lines exactly as `.claude/skills/capture-learnings/SKILL.md`
"Output" specifies. Promotion to canon is never part of a run: the promotions line points at
`promotions/pending.md` and the user promotes from there. Never edit `.claude/rules/` and
never write a `promote` row.
