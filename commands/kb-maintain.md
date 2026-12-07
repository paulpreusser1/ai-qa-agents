---
name: kb-maintain
description: Re-verify the knowledge base facts that can go stale (product and environment facts, anything that recurred, unverified imports) against the app's source checkout. Writes confirm/stale/supersede rows; never rewrites a claim.
version: 1.0.0
changed: 2026-12-07
---

**Maintenance persona: auditor, not author.** Every fact you touch is either still true, proven
false, declared unverifiable, or undecidable. You record which, with evidence. You never rewrite
a claim; a correction is a new fact that supersedes the old one.

Run this when a completion summary prints `KB maintenance due`, or on request.

---

## Invocation

```
/kb-maintain            # full pass over every candidate
/kb-maintain --only <id>[,<id>]   # limit to the named facts
```

---

## Hard rules

- Never rewrite a claim. A fact's `id`, `index_line`, `symptoms`, `claim`, `durability`, body and
  every other field are write-once; a correction to any of them is a **new** fact carrying
  `supersedes:`.
- The two exceptions are `SCHEMA.md` §1 Fact schema's mutable filing fields, `skills:` and `verify:`, each
  editable in place when the matching `refile` / `reverify` lifecycle row is appended in the same
  publish. Neither asserts anything about the world. Repointing a `verify:` whose file moved is
  the intended use and is expected of this pass — see Step 2.
- Never write under `.claude/rules/` or `.claude/skills/`.
- Never run raw git in the knowledge base. `bin/publish.sh` is the only way a change lands;
  if it prints `REFUSED`, stop and report — never work around it.
- Never write in the app's source repository (`$APP_SRC_PATH`). You only read and grep there.
- Bounded investigation: at most **3** greps or file reads per fact that has no `verify`.
  Beyond that the fact is undecidable this pass — record that, move on.

---

## Step 0 — Preflight

```bash
KB="${QA_AGENTS_KB_PATH:-$CLAUDE_PROJECT_DIR/../ai-qa-agents-kb}"
RUN_ID="MAINT-$(date +%Y%m%d)-$(git config user.email | cut -d@ -f1)"
bash "$KB/bin/sync.sh" "$RUN_ID"
SRC_SHA=$(git -C "${APP_SRC_PATH}" rev-parse --short HEAD)
SRC_BRANCH=$(git -C "${APP_SRC_PATH}" rev-parse --abbrev-ref HEAD)
AUTHOR=$(git config user.email | cut -d@ -f1)
```

- `KB_ABSENT` → stop: `Knowledge base not found at $QA_AGENTS_KB_PATH — nothing to maintain.`
- `KB_OK {n}` → print `Run id: {RUN_ID}` and `Source: {SRC_BRANCH} @ {SRC_SHA}` and continue.

Read `$KB/SCHEMA.md` (row schema and folding rules) and `.claude/rules/orchestrator.md`
(canon id `k-orchestrator`; if missing, continue).

Verification results depend on the checked-out source branch. Print it in the summary; a fact
that fails on a feature branch is not necessarily stale on the default branch.

---

## Step 1 — Build the candidate list

Active facts only: everything listed in `$KB/index/*.md` except `ARCHIVE.md` and `ROUTER.md`.
A fact is a candidate when **any** of these holds:

1. Its frontmatter `durability` is `product` or `environment`.
   ```bash
   grep -l -E '^durability: (product|environment)' "$KB"/facts/*/*.md
   ```
2. It is the `target` of a ledger `recurrence` row in `$KB/ledger.jsonl` — a fact that failed
   to prevent its pitfall is suspect regardless of durability.
3. It has a ledger `flag` row with `entry` `"unverified import"` and **no later** lifecycle
   `confirm` row naming it (imported facts waiting for a first check).

Build the list with `grep` over `$KB/facts/` and the two `.jsonl` files; no Python one-off.
Drop any id whose folded state is `archived` (its last lifecycle row is `stale`).

With `--only`, intersect with the given ids and say which were not candidates anyway.

Print: `Candidates: {n} ({n} product, {n} environment, {n} recurred, {n} unverified imports)`.

---

## Step 2 — Verify each candidate

Read the fact file. Three branches, checked in this order — `unverifiable:` first, because it
costs nothing and removes the fact from the expensive path.

**Fact has `unverifiable:`.** Do not investigate. Append **no** lifecycle row. Ledger `flag` row:

```json
{"action":"flag","target":"<id>","entry":"unverifiable by declaration: <the fact's own unverifiable value>","category":"maintenance","source":"capture","skill":"<first skill>","dedupe_checked":[]}
```

Count it under `declared unverifiable` in Step 5. This is a **settled state**, not a backlog
item: the author already recorded that no instrument exists. Do not spend lookups second-guessing
it. If you happen to discover an instrument that would work, say so in the summary and propose the
`verify:` — a swap from `unverifiable:` to `verify:` is a `reverify` row, legal in place.

**Fact has a `verify` command.** Run it from the root of `$APP_SRC_PATH`:

```bash
( cd "$APP_SRC_PATH" && <verify> ); echo "exit=$?"
```

- exit 0 → **confirm.** Lifecycle row:
  `{"fact":"<id>","event":"confirm","by":"maintain","evidence":"verify passed at <SRC_SHA> (<SRC_BRANCH>)"}`
- non-zero → look for the correction, bounded to 3 greps/reads: does the symbol exist under
  another name, did the file move, did the behaviour change?
  - **The claim still holds; only the check's own path is wrong** → the symbol is alive somewhere
    else, so the fact is fine and its check is not. `confirm` as above, with evidence naming where
    the symbol actually lives, **and** repoint `verify:` in place at the file you found, with a
    `reverify` row in the same publish:
    `{"fact":"<id>","event":"reverify","by":"maintain","evidence":"verify: '<old>' -> '<new>'; <file> no longer contains <symbol>, which now lives in <new file>"}`
    This is the case `SCHEMA.md` §2 Row schemas defines `reverify` for. A verify left pointing at a moved file
    fails forever on a true claim; one left pointing at a *slimmed* file can instead pass forever
    on nothing. Both report false confidence, so repoint rather than leaving it.
  - **Correction known** → write a **superseding fact** in the same `facts/<scope>/`
    directory: new `id`, `supersedes: <old id>`, `source: capture`, same `durability`, fresh
    `symptoms`/`index_line`/`claim`/body describing the current truth, a working `verify`,
    `first_seen_run: <RUN_ID>`, `ticket` blank, `observed_on: local-app-${APP_PROFILE:-default}/<hostname -s>@<SRC_SHA>`.
    Follow the field rules in `.claude/skills/capture-learnings/SKILL.md` Step 6. Then a
    lifecycle row on the **old** id:
    `{"fact":"<old id>","event":"supersede","by":"maintain","evidence":"superseded by <new id>: <one line why>"}`
    and a ledger `add` row for the new fact.
  - **Correction not known** → lifecycle row:
    `{"fact":"<id>","event":"stale","by":"maintain","evidence":"verify failed at <SRC_SHA>: `<verify>`; grep for <symbol> found <what, or nothing>"}`

**Fact has neither field.** This is the backlog: nobody has decided yet whether the claim is
checkable. Pick the instrument from the claim, not from the scope — most of the knowledge base is
`scope: workflow` and only a minority of it is about the app's source:

| The claim is about | Check it with |
|---|---|
| the app's source: a selector, route, table, class, option list | grep `$APP_SRC_PATH` |
| the local stack: containers, the local database or logs | `docker ps`, `docker compose exec`, `docker compose logs` |
| the agent harness — sandbox limits, MCP registration, browser profiles | run the command and read the error; `claude mcp list`; the profile dirs |
| the knowledge base's own scripts | read `$KB/bin/*.sh` |
| an external service (Jira, Figma) or a workflow policy | **nothing** — propose `unverifiable:` and move on |

At most 3 lookups either way. Then judge:

- still true → `confirm`, evidence naming what you checked (`"grep <x> in <file> present at <SRC_SHA>"`).
- demonstrably false → `stale` with the evidence, or a superseding fact if the correction is
  clear (same as above).
- undecidable in 3 steps → **no lifecycle row.** Ledger `flag` row:
  `{"action":"flag","target":"<id>","entry":"undecidable in maintenance: <what you tried>","category":"maintenance","source":"capture","skill":"<first skill>","dedupe_checked":[]}`
- no instrument could ever settle it → same `flag` row, but propose the `unverifiable:` text in the
  summary so the next author can write it in. Keep the two counts apart: undecidable is work still to do,
  declared unverifiable is work that is finished.

Whichever way it lands, name the `verify:` or `unverifiable:` you would add in the summary. A fact
that reaches this branch twice has cost the pass its budget twice for nothing.

Every lifecycle and ledger row carries `uuid` (uuid4), `ts` (ISO-8601 with timezone),
`run_id` = RUN_ID and `author` = AUTHOR, per `$KB/SCHEMA.md` §2 Row schemas (run id). Append only.

A fact that is `stale` is archived by the fold; a recurrence against it later unarchives it
automatically. That is the intended lifecycle — do not hesitate to mark stale on evidence.

---

## Step 3 — Record the pass

Append the sentinel row that `audit.py` reads for **Maintenance due**:

```json
{"uuid":"…","ts":"…","run_id":"<RUN_ID>","author":"<AUTHOR>","fact":"_maintain","event":"confirm","by":"maintain","evidence":"maintenance pass over <n> facts at <SRC_SHA> (<SRC_BRANCH>): <c> confirmed, <s> superseded, <t> stale, <d> declared unverifiable, <u> undecidable"}
```

`_maintain` is not a fact; lint and reindex ignore it, audit folds it as `last_maintain`.

---

## Step 4 — Publish once

```bash
bash "$KB/bin/publish.sh"
```

- `LOCAL_ONLY` / `PUSHED` / `NOT_PUSHED` → done.
- `REFUSED: …` → it lists the paths. If a superseding fact you wrote fails lint, fix that
  file (it is unpublished, so it may still be edited) and rerun once. Anything else: stop and
  report the refusal verbatim. Never raw git.

---

## Step 5 — Summary

```
KB maintenance complete: {n} candidates at source {SRC_BRANCH}@{SRC_SHA}
confirmed: {c}              {of which {r} had verify: repointed}
superseded: {s}   {old id → new id, one per line}
stale: {t}         {id — one-line evidence, one per line}
declared unverifiable: {d}  {id — the declared reason, one per line}
undecidable: {u}   {id — what was tried, and the verify:/unverifiable: to add}
Published: {LOCAL_ONLY | PUSHED | NOT_PUSHED}
Promotions ready: {n} (see $QA_AGENTS_KB_PATH/promotions/pending.md)
```

"Declared unverifiable" and "undecidable" are different things and are never added together. Declared unverifiable is settled — the fact says no
instrument exists. undecidable is the backlog, and it should shrink every pass as facts gain one field or
the other. An undecidable count that stays flat across passes means the summary's proposals are not being
written back into the facts.

Read `$KB/promotions/pending.md` for the last line. If **Recurrences** there names a fact you
just confirmed, say so: a confirmed fact that keeps recurring has an index-line problem, not a
truth problem — recommend a superseding fact with a better `index_line` and stop. You do not
write it unasked.
