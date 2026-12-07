---
type: Rule
title: app-navigate canon
description: The app-session mistakes that are silent and cost the whole run
resource: .claude/skills/app-navigate/SKILL.md
tags: [qa-workflow, app-navigate, canon]
timestamp: 2026-12-07T00:00:00Z
paths:
  - ".claude/skills/app-navigate/**"
id: k-app-navigate
budget_tokens: 1200
source: template
author: template
status: active
kb_facts: [fresh-session-login-fails, credential-denial-is-final, overlay-intercepts-pointer]
---

# app-navigate — canon

- **Check the page before authenticating anything.** Navigate to `$APP_BASE_URL` first and judge
  login state by page content against the signed-out signal in `config/app.md` "Login", never by
  `document.cookie` (session cookies are usually `httpOnly`, so it reads empty while signed in).
  If the app loads, do nothing more: `scripts/app-login.sh` opens a separate session, and an app
  that allows one session per user signs the browser out.
- **Log in once, only when signed out, then check the page again.** The script's `OK` means
  HTTP 200 plus a cookie, and a login page served again also answers 200; only the page check
  after the login proves success. Still signed out: retry once, then stop and ask the user.
  `APP_LOGIN_MODE=manual`: stop and ask the user to save the storage state (the script prints
  how). A missing or stale `app-storage.<profile>.json`, or one from another `APP_PROFILE`, looks
  the same. Full method: fact `fresh-session-login-fails`.
- **Every direct route to the app credentials is denied:** reading `APP_USERNAME` /
  `APP_PASSWORD` into a tool call, writing them to a file, passing them to `fill` or `curl`,
  reading `.claude/.auth/app-storage.${APP_PROFILE:-default}.json`. A denial is final; use only
  the recovery in SKILL.md Step 1. Full method: fact `credential-denial-is-final`.
- **A click that times out on a visible, enabled element is blocked by an overlay** (a
  confirmation dialog, a late toast, a survey). The timeout log names the covering element:
  dismiss it and retry before judging the control. Full method: fact
  `overlay-intercepts-pointer`.
