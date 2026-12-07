---
type: Rule
title: Orchestrator canon
description: Rules only the command orchestrator can honour — they shape prompts, baselines and Jira writes before any subagent runs
resource: commands
tags: [qa-workflow, orchestrator, canon]
timestamp: 2026-12-07T00:00:00Z
paths:
  - "commands/*.md"
id: k-orchestrator
budget_tokens: 1200
source: template
author: template
status: active
kb_facts: [credential-denial-is-final, fresh-session-login-fails, retest-checkout-behind-remote, branch-switch-stale-build-state]
---

# Orchestrator — canon

Read explicitly in preflight by every command. Scoped to `commands/*.md` (named files, not a
directory glob) so it does not auto-attach into subagents or the run's own output folder. Rules a
subagent can act on itself live in `qa-workflow-common.md`.

- **Jira replaces the whole `labels` array on edit.** To add the label (`labels.ai_assisted` in
  `config/jira.config.json`), re-fetch `labels` with `getJiraIssue` right before the edit, merge,
  write the merged array, and check the response still carries every earlier label. Labels read
  in an earlier step are stale; an empty-looking array deletes them all.
- **Measure the independent baseline yourself, before spawning any test agent, and hand it over
  as a file.** Source it from the app API or the list's own on-screen total, never the raw
  database, and scope it to the list's default filters (`config/app.md` "Lists and counts").
  Confirm one total against the screen first. A test agent that finds it needs a baseline
  mid-run improvises a route to it.
- **Brief every subagent that may touch credentials, in its prompt:** no reading the credential
  env vars into a tool call, no writing them to a file or passing them to `fill` or `curl`, no
  reading `.claude/.auth/app-storage.<profile>.json`, and a denial is final: stop and report.
  Full method: fact `credential-denial-is-final`.
- **Login belongs to app-navigate** (canon `k-app-navigate`). Forbid the login script by its
  condition ("not against a signed-in browser"), never absolutely, or a subagent that inherits a
  dead session has no way back. Cookies loaded into a browser context are lost on
  `browser_close`; the storage-state file is read only at launch. Full method: fact
  `fresh-session-login-fails`.
- **Before a retest, fetch and confirm the source branch is not behind its remote**
  (`git -C "${APP_SRC_PATH}" status -sb` after a fetch). Branch-name and `HEAD` checks pass on a
  stale tree. Full method: fact `retest-checkout-behind-remote`.
- **The app misbehaving right after a branch switch or pull is an environment fault until
  proven otherwise.** Run `config/app.md` "After a branch switch", retest, and check
  `index/orchestrator.md` before filing a defect or aborting. Full method: fact
  `branch-switch-stale-build-state`.
- **The command's upload list is the complete set of deliverables;** every other run file is
  scratch. Set each artifact's length in its brief ("roughly N lines"): a subagent matches the
  register of the brief it was given.
