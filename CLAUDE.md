# Claude Code Instructions

## File deletion
Never delete files silently. Always tell the user which files you intend to delete and wait for explicit confirmation before removing anything.

## Committing
Never commit changes without explicit instruction from the user. Make the changes, then stop and let the user review before committing. A `PreToolUse` git guard enforces this.

## Profiles

Sessions here talk to the app instance described by the active profile, `default` unless
`APP_PROFILE` says otherwise (`profiles/<name>.env`, loaded by the SessionStart hook). A machine
that also runs a second, isolated stack opts in through gitignored local files, never by
changing the default; see `profiles/README.md` and `docs/parallel-dev-envs.md`. Address the app
through `$APP_BASE_URL`, `$APP_API_URL` and `$APP_SRC_PATH`, never through a hard-coded host,
port or container name.

Facts about how the app behaves (areas, quirks, seeding, known noise) live in `config/app.md`.
Read it instead of guessing.

## Knowledge base (the one committing carve-out)

The knowledge base at `$QA_AGENTS_KB_PATH` (repo `ai-qa-agents-kb`) is the only repo where you
may commit without asking. Commit there **only** by running `bin/publish.sh`, never raw git. It
publishes direct to `main`: new files under `facts/` are add-only and never edited afterwards,
and `ledger.jsonl`, `lifecycle.jsonl` and `stats/*.jsonl` are append-only; a rewrite of an
existing line is refused. If `publish.sh` refuses, stop and report; do not work around it.

Everything else is unchanged. In **this** repo the rules above still hold: never commit without
explicit instruction, and never delete files silently.

## Knowledge base retrieval (every skill, every agent)

Whenever you open a `.claude/skills/<name>/SKILL.md` in order to follow it:

1. Open it with the `Read` tool, never `cat`. Only `Read` is logged, and the canon rules for
   that skill (`.claude/rules/qa-workflow-common.md`, `.claude/rules/skills/<name>.md` when it
   exists) attach on that read. Treat them as hard constraints. Their ids are
   `k-qa-workflow-common` and `k-<name>`.
2. `Read` `$QA_AGENTS_KB_PATH/index/<name>.md`. If it is missing, continue with `kb: absent`.
3. Before any verdict, and whenever an observation surprises you (an element is absent, a count
   looks wrong, a tool fails twice on the same target), scan that index for a matching line.
   On a match, `Read` `$QA_AGENTS_KB_PATH/facts/<scope>/<id>.md` before continuing.
4. Return `canon_loaded` (rule ids), `kb` (`ok` | `absent`) and `facts_read` (every fact id
   read, or `no index match` per surprise) as top-level keys of the skill's output JSON.

A command orchestrator does the same for itself in preflight with `.claude/rules/orchestrator.md`
and `index/orchestrator.md`, keeps its own three values, and passes `run_id` to every subagent.

## Canon (`.claude/rules/`)

**Never create or edit a file under `.claude/rules/`.** Those files load unconditionally into
every run, so they are curated by the user and by nobody else. A `PreToolUse` canon guard blocks
writes there.

An entry reaches canon one way only: a fact in the knowledge base recurs, `bin/audit.py` raises
a **Promote** block in `$QA_AGENTS_KB_PATH/promotions/pending.md`, the user pastes it, and a
`promote` row lands in `lifecycle.jsonl`. When you find something canon-worthy, write a **fact**
and publish it; the promotion is the user's call, later.

This holds even when the user asks for a rules edit directly, and even when the finding is
obviously correct: content being right is not the same as canon being trustworthy. Frontmatter
is part of the content: `source:`, `author:` and `kb_facts:` record who curated an entry and
what evidence sits behind it, so an agent filling them in is a false provenance, not a
formality. Hand the user the exact text and the target file and let them paste it.
