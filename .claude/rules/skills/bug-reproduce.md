---
type: Rule
title: bug-reproduce canon
description: Reproduction mistakes that send the developer to the wrong code or file an environment fault as a bug
resource: .claude/skills/bug-reproduce/SKILL.md
tags: [qa-workflow, bug-reproduce, canon]
timestamp: 2026-12-07T00:00:00Z
paths:
  - ".claude/skills/bug-reproduce/**"
id: k-bug-reproduce
budget_tokens: 1200
source: template
author: template
status: active
kb_facts: [branch-switch-stale-build-state]
---

# bug-reproduce — canon

- **The environment branch on a bug ticket is the app's source branch, never this repo's.** Read
  it with `git -C "${APP_SRC_PATH}" branch --show-current` and report it as
  ``Local - branch: `<branch>` (app)``. This repo's branch sends the developer to the wrong code.
- **An error that first appears right after a branch switch or pull is stale build, dependency
  or cache state** until `config/app.md` "After a branch switch" has run and the error survives a
  retest. Reproduced in that state, it is an environment fault, not a bug. Full method: fact
  `branch-switch-stale-build-state`.
