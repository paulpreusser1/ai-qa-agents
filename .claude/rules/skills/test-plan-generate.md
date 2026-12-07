---
type: Rule
title: test-plan-generate canon
description: The planning assumption that turns a whole run into false passes
resource: .claude/skills/test-plan-generate/SKILL.md
tags: [qa-workflow, test-plan-generate, canon]
timestamp: 2026-12-07T00:00:00Z
paths:
  - ".claude/skills/test-plan-generate/**"
id: k-test-plan-generate
budget_tokens: 1200
source: template
author: template
status: active
kb_facts: [zero-rows-need-positive-control, reused-plan-predates-ticket-edits]
---

# test-plan-generate — canon

- **Before pinning scenarios to a list or page, confirm it holds enough local rows to
  discriminate.** A list with 0–2 rows passes every filter scenario. Name a data-rich list on the
  same code path, or make seeding a hard gate. Full method: fact
  `zero-rows-need-positive-control`.
- **A reused plan is checked against the ticket first.** Compare the plan's date with the
  ticket's last update; if the ticket is newer, re-read the acceptance criteria and comments and
  mark the scenarios that changed. Full method: fact `reused-plan-predates-ticket-edits`.
