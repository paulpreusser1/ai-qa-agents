---
name: bug-evidence
description: Harvest technical evidence from the app session immediately after a bug has been reproduced. Runs only when reproducible is true or "partial".
version: 1.0.0
changed: 2026-12-07
---

Harvest technical evidence from the app session immediately after a bug has been reproduced.
This skill runs only when `reproducible: true` or `reproducible: "partial"`.

---

## Inputs

Received from the `bug-report` coordinator:

```json
{
  "intake": { },
  "reproduce": { },
  "area_url": "$APP_BASE_URL...",
  "output_dir": ".claude/output/commands/bug-report/{run-folder}"
}
```

The app browser session from the reproduce skill should still be open. Do not navigate
away from the current state before harvesting evidence.

---

## Instructions

### Step 1 — Browser console

Using chrome-devtools MCP, collect all console errors and warnings generated during
the reproduction session.

For any error with a stack trace, resolve the source-mapped original file and line number.
Include the resolved location in the output, not just the minified reference.

Ignore: routine network request logs, third-party analytics noise, and every message listed
in `config/app.md` "Known console noise" (if the file or section is absent, ignore nothing
beyond routine request logs).

### Step 2 — Network requests

Using chrome-devtools MCP, scan network requests made during the reproduction steps.
Do **not** capture all requests — only flag and record requests that are anomalous:

- Non-2xx responses (4xx, 5xx)
- Requests firing when they should not (e.g. a write triggered by a read-only action)
- Payloads sending more data than expected (e.g. save including entities not being edited)
- Unexpectedly empty payloads or responses on a request expected to carry data

For each flagged request, capture: method, URL, status code, and a brief summary of
the payload and response body (truncate at 300 characters). Omit all normal requests.

### Step 3 — Server error log

Look up `config/app.md` "Server error log": a page in the app (navigate to it), a command
(run it, scoped to the reproduction time window), or "none".

Collect the exceptions logged during the reproduction session. Use the timestamp range from
the reproduce skill to scope which entries are relevant.

If no exceptions are found, record that explicitly. It is meaningful evidence for silent
data loss bugs. If the section is absent or says "none", record `debug_exceptions: "not configured"`
(not `[]`) and set `no_exceptions_found: false`.

### Step 4 — Final screenshot

Take a full-page screenshot of the current app state (`fullPage: true`) and save to
`{output_dir}/screenshots/evidence/final-state.png`. This captures the UI as it stands
after the bug was triggered.

### Step 5 — Bug highlight screenshot

Create a single annotated screenshot that visually marks the exact symptom of the bug.
This image will be attached to the Jira ticket as the primary visual evidence.

Identify the element that shows the bug symptom in the current page state. Use
JavaScript injection to apply a padded red outline and a fixed-position white-on-red
label describing the symptom (5–10 words, factual — not a hypothesis). Use
`getBoundingClientRect()` to anchor the label above the element, and clamp it so it
never overflows the viewport edges. Call `scrollIntoView` to centre the element before
taking the screenshot. Take a viewport screenshot and save to
`{output_dir}/screenshots/evidence/bug-highlight.png`. Clean up the overlay immediately after.

If no single element clearly represents the bug (e.g. a missing element), highlight
the container where it should appear and label accordingly.

---

## Output contract

```json
{
  "console_errors": [
    {
      "message": "TypeError: Cannot read property 'id' of undefined",
      "source_file": "src/components/TemplateEditor.tsx",
      "source_line": 142,
      "severity": "error"
    }
  ],
  "network_failures": [
    {
      "method": "POST",
      "url": "/api/templates/save",
      "status": 200,
      "payload_summary": "Sends payload with all three template types; SMS and Push are empty strings",
      "response_summary": "Returns 200 with empty body"
    }
  ],
  "debug_exceptions": [
    {
      "type": "EXCEPTION",
      "message": "...",
      "timestamp": "2026-01-15T14:23:01"
    }
  ],
  "no_exceptions_found": false,
  "screenshots": [
    "{output_dir}/screenshots/evidence/final-state.png"
  ],
  "bug_highlight_screenshot": "{output_dir}/screenshots/evidence/bug-highlight.png"
}
```

---

## Rules

- Do not navigate away from the reproduced state before harvesting console and network data —
  navigating resets the console and network panel history.
- If chrome-devtools MCP is unavailable, note it and use playwright MCP console access
  as fallback. Flag the degraded evidence quality in the output.
- If the server error log is inaccessible, note it — do not silently omit it.
- Do not filter out "minor" errors at your own discretion — include all console errors
  and non-2xx responses. The RCA skill decides what is relevant.
- Keep payload and response summaries factual — no interpretation here. Save that for RCA.
