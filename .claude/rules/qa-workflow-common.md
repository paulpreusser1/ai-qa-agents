---
type: Rule
title: QA workflow canon — cross-skill
paths:
  - ".claude/skills/**"
id: k-qa-workflow-common
budget_tokens: 500
source: template
author: template
status: active
kb_facts: [credential-denial-is-final, diff-predictions-verified-not-reported, two-list-code-paths-disagree]
---

# QA workflow — canon

- **A credential denial is final.** Committed defaults, config-file passwords and seeded test
  logins are credentials too. Never route around a denial: stop and ask the user.
  Full method: fact `credential-denial-is-final`.
- **Diff predictions are verified, never reported.** Put an observed value (count, screenshot,
  response body) next to every verdict; a result that differs from the prediction is the more
  interesting finding. Full method: fact `diff-predictions-verified-not-reported`.
- **Prove the code path under test** before any verdict: the running app serves the branch, and
  the result came from the path the diff touched (e.g. search index vs direct query).
  Full method: fact `two-list-code-paths-disagree`.
- **Seed through the app**, never by direct DB writes: those skip the app's events and caches.
- **Entries in `config/app.md` "Known console noise" are never defects.**
