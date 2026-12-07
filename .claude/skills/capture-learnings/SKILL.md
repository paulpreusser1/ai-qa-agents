---
name: capture-learnings
description: Turn the friction hit during a workflow run into durable facts in the knowledge base, and log what recurred. Runs at the end of qa-review, qa-review-design, bug-report and bug-fix.
version: 1.0.0
changed: 2026-12-07
---

Capture what this run learned about the *workflow* and the app's codebase — not about product defects — and write it
where the next run will read it: the knowledge base at `$QA_AGENTS_KB_PATH`.

You have the full run in context. **Do not re-read the report or any run artifact.** This
skill runs in the main agent for exactly that reason: a subagent would have to re-read
everything you already have.

**Hard rule — never write under `.claude/rules/` or `.claude/skills/`.** Canon is
human-curated; this skill writes facts and rows in the knowledge base only. Nothing in a run
promotes to canon — not this skill and not the calling command. Setting `nominate_canon: true`
is the whole of a run's part in it; the user promotes later from `promotions/pending.md`.

**The one rule:** write the check, not the incident. A note that names a date, a ticket or a
single run is wrong and must not be written.

| Write this | Never write this |
|---|---|
| "Playwright MCP is the only client that loads the app's storage-state — never reach for chrome-devtools" | "the browser failed to launch on 5 Aug" |
| "The app has a single test account; role-gated cases cannot be tested — mark them blocked-env" | "couldn't test scenario 4" |

## Inputs

The calling command passes:

```json
{
  "run_id": "PROJ-123-20260101-jdoe",
  "output_dir": ".claude/output/commands/qa-review/PROJ-123-20260101",
  "canon_loaded": ["k-functional-test", "k-qa-workflow-common"],
  "facts_read": ["<fact-id>"]
}
```

`output_dir` is the run folder; the drafted row files live there (Step 7). `run_id` goes into every row and every fact you write. `canon_loaded` and `facts_read` feed
Step 5: a pitfall that recurred although its fact was in `facts_read` is a wording problem; one
that recurred although the fact was never read is an index-line problem. Say which in the
summary.

Resolve the knowledge base once:

```bash
KB="${QA_AGENTS_KB_PATH:-$CLAUDE_PROJECT_DIR/../ai-qa-agents-kb}"
```

If `$KB/index/ROUTER.md` does not exist the run was `KB_ABSENT`. Do Steps 1–3 anyway, then
return the one-line output at the bottom with `Published: KB_ABSENT` and stop. Write nothing.

---

## Step 1 — Identify friction

List every point where the workflow cost effort: a tool that did not behave as expected, a
constraint discovered late, a step you had to do differently from what the skill described.

## Step 2 — Exclude product defects

Anything under `Issues Found` or `Acceptance Criteria: Failed` is a product bug and belongs in
Jira. It is **never** a learning.

Anything about missing test data is already covered by the blocked-data procedure in
`.claude/skills/functional-test/SKILL.md`. Do not record it.

## Step 3 — Apply the gate

Per item: *"Can this be written as one instruction an agent could follow on the next run?"*
If not, discard it silently.

## Step 4 — Route each survivor

| Signal | Destination |
|---|---|
| About how a workflow skill, tool or the local environment behaves | fact file `$KB/facts/workflow/<id>.md`, `scope: workflow` |
| About the app's codebase (a class, query, route, table, template) | fact file `$KB/facts/codebase/<id>.md`, `scope: codebase` |
| About a credential, a `~` path, or the user personally | auto memory — **not** the knowledge base |

Every survivor that is not memory-class becomes a fact candidate. There is no cap and no
"common file": the `skills` list on the fact decides which shards it appears in. List every
skill that acts on it (names from `$KB/bin/skills.txt`). When in doubt between one skill and
several, list several — a fact in an extra shard costs one index line; a fact missing from the
shard that needed it costs a recurrence.

For each candidate draft the `index_line` now (the rule in Step 6). You need it for Step 5.

## Step 5 — Dedupe against the index, then check recurrence

For every skill named in the run, read `$KB/index/<skill>.md`. Read `$KB/index/ARCHIVE.md`
too. This is the whole lookup — do not open fact files to dedupe, the index line is what the
next agent will match against, so it is what you match against now.

Per candidate, compare its draft `index_line` with every line in those shards. A match is a
line describing the same pitfall, not the same words. Record every id you compared it against
in `dedupe_checked` for that candidate's ledger row.

| Match result | Do |
|---|---|
| No match | keep the candidate for Step 6 |
| Match with an active fact **and** the pitfall happened anyway this run | do **not** write a new fact. Append a ledger `recurrence` row with `target` = the matched id (Step 7). Note whether that id is in `facts_read` |
| Match with an active fact, and the pitfall did **not** happen — you only re-learned the same thing | drop the candidate; ledger `drop` row with the matched id as `target` |
| Match with a fact listed in `ARCHIVE.md` | append a lifecycle `unarchive` row for that id **and** a ledger `recurrence` row. No new fact |
| Match, but the existing fact is **wrong** or incomplete in a way that misled this run | write a new fact in Step 6 with `supersedes: <matched id>`. Never edit the old file |

Within-run duplicates: compare your own candidates against each other and merge before
writing. Two facts with near-identical index lines will trip the reindex duplicate warning.

Recurrence is the measurement. Never suppress it.

## Step 6 — Write each fact

One file per fact, created once, never edited afterwards. Follow `$KB/SCHEMA.md` §1 Fact schema
exactly. Fill every field like this:

```yaml
---
id: <slug>                       # ^[a-z0-9][a-z0-9-]*$, ≤40 chars, filename stem, never reused
scope: workflow                  # or codebase — must match the directory
skills: [functional-test, test-plan-generate]   # every skill that acts on it, from bin/skills.txt
index_line: "<what the next agent will SEE, one sentence>"   # REQUIRED — see rule below
symptoms:
  - "<seen before the cause was known, ≤60 chars>"
  - "<at least one carries a literal token: an element, an error string, a path, a key>"
claim: "<the durable truth in one sentence>"
author: <local part of `git config user.email`>
observed_on: local-app-${APP_PROFILE:-default}/<hostname -s>@<git -C "${APP_SRC_PATH}" rev-parse --short HEAD>
ticket: <TICKET from run_id>     # ticket_confidence: high — it is this run's ticket
first_seen_run: <run_id>
source: capture
durability: permanent | product | environment
verify: ""                       # a `grep -q <symbol> <file>` relative to the root of $APP_SRC_PATH, only when you know both
unverifiable: ""                 # set this INSTEAD when no command could ever settle the claim
supersedes: null                 # or the id of the fact this corrects
nominate_canon: false            # true only under the rule below
---
# <Title — the claim, as a heading>

<Body. No length cap. The full method: what was seen, what it meant, what to do next time,
with the exact selectors, URLs, commands and counts that make it reproducible.>

## Source

- Run `<run_id>`; step / scenario where it surfaced
- Related facts read this run: <ids from facts_read, or "none">
```

**`index_line` rule.** The reviewer of the knowledge base and every future agent read only
`<id> | <index_line>`. Rendered that way it must be ≤100 characters — a hard reindex failure
otherwise. Phrase it as the *symptom* a future agent will see before it knows the cause, not
the remedy. Compute the length before writing:

```bash
bash scripts/kb-fields.sh index-len "<id>" "<index_line>"
```

It prints `<n> OK` or `<n> TOO LONG` and exits 1 when over the cap. Never reach for
`python3` here — the helper exists so the allow-list can name a narrow script instead of
an interpreter, and an interpreter one-liner also walks past the canon guard.

**`symptoms` rule.** One or more, each ≤60 characters, each describing what was seen before
the cause was known. At least one contains a literal greppable token (a quoted string, an
identifier with `_`/`-`/`.` or camelCase, a number, a path fragment). None uses fix
vocabulary — lint warns on `fix`, `should`, `must`, `always`, `never`, `instead`, `use `,
`solution`, `workaround`. Quoted error text that happens to contain one of those words is
acceptable; say so in the body.

**`durability`.** `permanent` — a property of the workflow or the tools that will not change
with an app release. `product` — an app behaviour a code change could alter (selectors, URL
keys, option lists, badge semantics). `environment` — a property of this local setup (sandbox,
containers, search-index state, credentials count). `product` and `environment` facts are
re-verified by `/kb-maintain`; give them a `verify` when you can.

**`verify` / `unverifiable`.** Set **one** of the two. They are one decision with two outcomes,
and lint errors if both are filled.

Write `verify` when the fact names a file **and** a symbol in it. The command runs from the root of
`$APP_SRC_PATH`, exit 0 means still true, e.g.
`grep -q "applyDefaultScope" src/lists/ProjectListQuery.ts`. It does not have to
be a codebase grep — `docker ps`, `docker compose exec`, `claude mcp list` or a read of
`$KB/bin/*.sh` all count. Never guess a path.

Write `unverifiable` when no command could settle it — a workflow policy, a claim about an
external service like Jira or Figma, a transient failure. Name **the instrument
needed and why it is out of reach**, not merely that checking is hard:

    unverifiable: "needs a write to a real Jira ticket to observe the accepted field shape"
    unverifiable: "workflow policy about batch sizing; no world-state to measure"

**Never satisfy `verify` by grepping our own skills, rules or command files.** Such a check
passes for as long as the sentence stays written, so it reports confidence in our documentation
rather than in the world, and `/kb-maintain` prints `✔ confirmed` on a claim nobody has tested.

Leaving both empty is permitted and warns. It means the decision has not been made yet, and the
fact will cost `/kb-maintain` its full lookup budget every pass until someone fills one in.

**`supersedes`.** Set when this fact corrects an existing one (Step 5, last row). The old fact
file is never touched; reindex archives it from the pointer.

**`nominate_canon`.** `true` only when the pitfall is *unrecoverable and silent*: had the fact
not existed, the run would have reported a **wrong verdict** with **no error surfaced** to
anyone. A tool that fails loudly, a step that costs time but self-corrects, a constraint the
agent noticed — all `false`. The audit turns nominations into a promotion proposal for the
user; you never edit canon.

Never put a credential, a `~` path, or the user's name into a fact.

## Step 7 — Log every action

Every outcome of Steps 5–6 becomes one JSON row, schema `$KB/SCHEMA.md` §2 Row schemas. You draft the
rows in a scratch file and hand them to the helper; it validates and appends. You never write
to `$KB/ledger.jsonl` or `$KB/lifecycle.jsonl` yourself.

**7a — Mint the generated fields** with the helper:

```bash
bash scripts/kb-fields.sh uuid   # the row uuid, one per row
bash scripts/kb-fields.sh ts     # ISO-8601 with the timezone offset colonised
```

**7b — Draft the rows.** Use the Write tool to create `{output_dir}/ledger-rows.jsonl`, one
JSON object per line. Ledger rows (`action`) and lifecycle rows (`event`) can be mixed; the
helper routes each by its key.

A ledger row:

```json
{"uuid":"…","ts":"…","run_id":"<run_id>","author":"<author>","action":"add","target":"facts/workflow/<id>.md","entry":"<claim>","category":"<tooling|auth|navigation|data|method|codebase|…>","source":"capture","skill":"<first skill>","dedupe_checked":["<id>","<id>"]}
```

**7c — Append.** Run exactly this:

```bash
bash scripts/kb-fields.sh ledger-append "{output_dir}/ledger-rows.jsonl"
```

Its last line is `appended <n> ledger, <m> lifecycle` — the counts for the Output block. It
validates every row against §2 Row schemas before writing any; one bad row and it prints
`refused, nothing appended` with the line number and reason. Fix that line and run it again.
It also refuses when `$QA_AGENTS_KB_PATH` is unset or is not a knowledge base — the
`KB_ABSENT` case.

If the Write tool is refused for `{output_dir}`, pipe the rows through stdin with `-`:

```bash
bash scripts/kb-fields.sh ledger-append - <<'EOF'
{"uuid":"…","ts":"…","run_id":"…","author":"…","action":"none","target":"","entry":"none","category":"","source":"capture","skill":"jira-read","dedupe_checked":[]}
{"uuid":"…","ts":"…","run_id":"…","author":"…","fact":"<id>","event":"unarchive","by":"audit","evidence":"recurred in <run_id>"}
EOF
```

One row per outcome:

| `action` | when | `target` |
|---|---|---|
| `add` | a fact file was written | `facts/<scope>/<id>.md` |
| `recurrence` | Step 5 matched an active or archived fact and the pitfall happened anyway | the matched fact id |
| `drop` | Step 5 matched and nothing new was learned, or Step 3 discarded a near-miss worth recording | the matched id, or `""` |
| `park` | a codebase observation you could not turn into a fact yet (no reproducible check) | `""`, with the observation in `entry` |
| `none` | a skill ran this run and produced no learning at all — **one row per such skill**, `skill` set, `entry` `"none"` | `""` |
| `flag` | something the user must look at that is not a fact (e.g. a canon entry that contradicted what happened) | the file or id concerned |

`dedupe_checked` lists every id the candidate was compared against; `[]` for `none` rows.

When Step 5 matched an archived fact, add a lifecycle row to the same scratch file; the helper
routes it to `$KB/lifecycle.jsonl`:

```json
{"uuid":"…","ts":"…","run_id":"<run_id>","author":"<author>","fact":"<id>","event":"unarchive","by":"audit","evidence":"recurred in <run_id>"}
```

No other lifecycle rows are written here. A `promote` row is never written during a run at
all — it records the user's own paste into `.claude/rules/`, so it belongs to whoever does
that; `confirm`/`stale` rows belong to `/kb-maintain`.

The ledger and lifecycle files are append-only. Never rewrite or reorder an existing line,
and never open them with an editor or a redirect — `ledger-append` is the only write path.

## Step 8 — Publish once

After **all** facts and rows are written, run exactly once:

```bash
bash "$KB/bin/publish.sh"
```

It reindexes, lints, audits, commits and (when a remote exists) pushes. Read its last line:

- `LOCAL_ONLY`, `PUSHED`, `NOT_PUSHED`, `NOTHING_TO_PUBLISH` — done; report that word.
- `REFUSED: …` (exit 3) — it lists the offending paths. Fix **your own** files (a fact you
  wrote that fails lint, a row that is malformed) and run it once more. If it still refuses, or
  the offending path is not yours, **stop and report the refusal verbatim**. Never use raw
  git, never edit an existing fact, never touch `.gitignore`.
- `publish: … failed` (exit 2) — reindex or lint rejected something. The message names the
  file and rule; fix your file and rerun once. Otherwise stop and report.

Do not run `reindex.py` yourself; publish does it.

---

## Output

Return these values to the calling command for its completion summary. Counts come from your
own Step 7 rows; the publish word from Step 8; the promotions count from the number of blocks
under **Promote** in `$KB/promotions/pending.md` (regenerated by publish).

```
📚 Learnings: {n} facts, {n} recurrences, {n} none
🔁 Published: {LOCAL_ONLY | PUSHED | NOT_PUSHED | NOTHING_TO_PUBLISH}
⭐ Promotions ready: {n} (see $QA_AGENTS_KB_PATH/promotions/pending.md)
🩺 KB maintenance due
```

Print the 🩺 line only when **Maintenance due** in `pending.md` lists something. For each
recurrence add one line: `↩ {id} recurred — {was in facts_read: wording problem | not read:
index-line problem}`.

If the knowledge base was absent, return exactly:
`📚 Learnings: {n} candidates not written — KB_ABSENT` and nothing else.

**Never stay silent.** Silence is indistinguishable from this skill not running.

**Never write under `.claude/rules/` or `.claude/skills/`.**
