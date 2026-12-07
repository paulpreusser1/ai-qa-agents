---
name: app-navigate
description: Log in to the app and navigate to the feature area described in a ticket. Enumerate all navigable sub-views without taking unnecessary screenshots.
version: 1.0.0
changed: 2026-12-07
---

Log in to the app and navigate to the feature area described in the ticket. Enumerate
all navigable sub-views without taking unnecessary screenshots, or, when a Figma frame
map is passed, visit exactly the states it lists.

App-specific facts (signed-out signal, blocked requests, UI quirks) come from `config/app.md`.
Sections are optional; a missing file or section means the generic default. If the file is
missing, print once `config/app.md missing — using generic defaults (copy config/app.md.example)`.

---

## Inputs

```json
{
  "ticket": { },
  "output_dir": ".claude/output/commands/{command}/{run-folder}",
  "frame_map": [ ]
}
```

- `frame_map` — optional; figma-read's `frame_map` (one entry per Figma frame: `index`,
  `state`, `url_or_view`, `reached_by`, `viewport`). When present, Step 2a and the
  frame-map branch of Step 3 apply. `/qa-review` passes none.

---

## Instructions

### Step 1 — Login

- BASE_URL = `$APP_BASE_URL` (set by the active profile). If unset, return
  `{ "error": "APP_BASE_URL is not set — copy profiles/default.env.example to profiles/default.env." }`.
- Navigate to BASE_URL with Playwright MCP **before authenticating anything**. Judge login
  state by page content, not `document.cookie` (session cookies are usually `httpOnly`).
  Signed out = the signal in `config/app.md` "Login"; default: URL contains `login` or the
  page shows a password field. If the app loads signed in, skip to Step 1b.
- **Only if the browser is signed out**, run `bash scripts/app-login.sh` from the repository
  root (`cd` there first; working directories reset between calls).
  - Never run it while the browser is signed in: it opens a separate session, and an app that
    allows one session per user (see "Login") then signs the browser out.
  - Exit 3 (`APP_LOGIN_MODE=manual`): return `{ "error": "Manual login required — run the
    hint printed by scripts/app-login.sh once to save the storage state, then re-run." }`.
  - Other non-zero exit: return `{ "error": "App login failed — check APP_USERNAME / APP_PASSWORD
    in ~/.claude.env (or ~/.claude.env.<APP_PROFILE>) and that BASE_URL is up." }`. Do not retry.
  - If the permission classifier denies it, return `{ "error": "App login script denied —
    ask the user to add \"Bash(bash scripts/app-login.sh)\" to .claude/settings.json
    permissions.allow." }`. Try no other route to the credentials.
- Push the refreshed session into the running browser context. Do **not** read
  `.claude/.auth/app-storage.${APP_PROFILE:-default}.json` yourself (blocked by the
  credential-leakage classifier). Pass the **path** to Playwright and let it read inside its
  own process, via `browser_run_code_unsafe`:
  ```js
  async (page) => {
    const browser = page.context().browser();
    const tmp = await browser.newContext({
      storageState: '<ABS_REPO_PATH>/.claude/.auth/app-storage.<APP_PROFILE>.json'
    });
    const cookies = await tmp.cookies();
    await tmp.close();
    await page.context().addCookies(cookies);
    await page.goto('<BASE_URL>');
    return { synced: cookies.length, names: cookies.map(c => c.name), title: await page.title() };
  }
  ```
  Return counts and cookie **names** only, never a value.
- Re-check login state. If still signed out, retry login-plus-sync **once**; then return
  `{ "error": "App session not established — the login script ran and storageState was synced, but the app still shows the sign-in page." }`.
  Never stand up a local server to serve a cookie, and never type credentials into the login form.

### Step 1b — Block requests and dismiss startup modals

**Preventive.** Once after login, via `browser_run_code_unsafe`, abort each glob listed in
`config/app.md` "Requests to block" (none listed = skip):

```js
async (page) => {
  for (const glob of ['<glob from app.md>']) await page.context().route(glob, route => route.abort());
}
```

It persists across navigations in the session.

**Reactive.** After each navigation (including the first), check the DOM for visible modals or
overlays and close them (close button, dismiss button, backdrop) before continuing. Take no
screenshot until the view is clear.

### Step 2 — Navigate to feature area

- Use `ticket.affected_module` and `ticket.pages_in_scope` for the starting URL; `config/app.md`
  "Areas and URLs" maps area names to URLs.
- Take **one screenshot** on arrival, saved to `{output_dir}/screenshots/initial-view.png`.
- Then call `take_snapshot` and read the DOM text for obvious rendering issues (overlap,
  clipping, error states on load). Record them as initial observations.
- **Do NOT read saved PNGs back with the Read tool.** They are for the human reviewer and Jira
  artifacts. Exception: only when the DOM snapshot is inconclusive about a suspected visual defect.

### Step 2a — Match the viewport to the frame (only with `frame_map`)

Before the first screenshot of each view, `browser_resize` to that entry's `viewport` (skip if
already that size) and record the size in the `sub_views` entry. Apply it to the Step 2 screenshot
too, using the first entry. A screenshot at another size is not comparable to the frame.

### Step 3 — Enumerate sub-views

Controls that resist a plain click (segmented controls built from hidden inputs, chips needing
extra keypresses) are listed in `config/app.md` "UI quirks". Follow them.

**With `frame_map`:** skip the enumeration. Visit each entry in `index` order: go to
`url_or_view`, perform `reached_by`, wait for the state to settle, take **one** screenshot to
`{output_dir}/screenshots/app/NN-<state>.png` with `scale: "css"`. Record
`{ "view": state, "url", "reached_by", "viewport", "screenshot" }` in `sub_views`. If a state
cannot be reached, add `"Navigation to <state> failed: <error>"` to initial_observations, omit
its screenshot, continue. Every frame needs its own screenshot, so no URL-map shortcut here.

**Without `frame_map`:**

- Click every tab, segmented control, sidebar link and "New / Create" entry point in the
  feature area.
- If a sub-view errors (404, redirect loop, auth failure), add
  `"Navigation to {label} failed: {error}"` to initial_observations, skip its screenshot, continue.
- For each sub-view that loads:
  a. Take **one screenshot** on initial load to `{output_dir}/screenshots/{view-name}.png`.
  b. Call `take_snapshot` and check the DOM text for obvious rendering issues only. No detailed
     visual comparison here; do not read back the PNG.
  c. Note the URL (or tab/radio label if no distinct URL).
  d. Record `{ "label": "...", "url": "...", "screenshot": "..." }`.
- No screenshots during later functional steps, only on initial load of each new view.

---

## Output contract

```json
{
  "logged_in": true,
  "base_url": "<resolved APP_BASE_URL>",
  "sub_views": [
    {
      "label": "Email",
      "url": "<base_url>/settings/notifications",
      "screenshot": ".claude/output/.../screenshots/email.png"
    }
  ],
  "initial_observations": ["Menu appears clipped on left sidebar at 1280px width"]
}
```

With `frame_map`, `sub_views` has one entry per frame, in `index` order, keyed by `state`:

```json
{
  "logged_in": true,
  "base_url": "<resolved APP_BASE_URL>",
  "sub_views": [
    {
      "view": "templates-empty",
      "url": "<base_url>/settings/notifications?tab=email",
      "reached_by": "<action from frame_map, or null>",
      "viewport": { "width": 1440, "height": 900 },
      "screenshot": "{output_dir}/screenshots/app/01-templates-empty.png"
    }
  ],
  "initial_observations": []
}
```
