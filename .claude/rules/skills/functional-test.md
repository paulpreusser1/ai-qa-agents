---
type: Rule
title: functional-test canon
description: Pitfalls whose absence produces a silent false verdict or an outward-facing destructive action during scenario execution
resource: .claude/skills/functional-test/SKILL.md
tags: [qa-workflow, functional-test, canon]
timestamp: 2026-12-07T00:00:00Z
paths:
  - ".claude/skills/functional-test/**"
id: k-functional-test
budget_tokens: 1200
source: template
author: template
status: active
kb_facts: [zero-rows-need-positive-control, overlay-intercepts-pointer]
---

# functional-test — canon

- **A zero-row or negated result proves nothing on its own.** State the list's row count with
  every negative result, assert `N_positive < N_all` and `N_negated > 0`, and add a positive
  control (a value known to match) on the same list. `N_negated == N_all − N_positive` is
  necessary, not sufficient: a filter that drops its term still closes the sum. When the positive
  is genuinely 0, check it is not `N_all`. Full method: fact `zero-rows-need-positive-control`.
- **Confirm the URL or query actually changed before reading any count, and never read a count
  from a summary badge** ("All 120"): badges may ignore the active search. Count rows or read the
  list's own result count (`config/app.md` "Lists and counts").
- **A click that times out on a visible, enabled control, or a submit that sends no request, is
  an overlay until shown otherwise.** Read the covering element from the timeout log, answer or
  dismiss it, retry. Full method: fact `overlay-intercepts-pointer`.
- **Check dialogs with outward-facing defaults before saving** (share with everyone, notify
  users): uncheck what the scenario does not need. A careless save reaches real people and leaves
  no trace in the run. Known cases: `config/app.md` "UI quirks".
- **Never submit malformed or oversized payloads to shared account state** (user preferences,
  saved views). A bad stored value can lock the shared test account out for every later run.
  Respect `config/app.md` "Do not touch".
