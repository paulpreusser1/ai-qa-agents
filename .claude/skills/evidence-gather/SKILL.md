---
name: evidence-gather
description: Harvest diagnostic evidence from the active app session after functional testing. Captures anomalies only, not a running transcript of every action.
version: 1.0.0
changed: 2026-12-07
---

Harvest diagnostic evidence from the active app session. Capture anomalies only. Runs after
functional testing, before the session is closed.

---

## Inputs

```json
{
  "output_dir": ".claude/output/commands/{command}/{run-folder}"
}
```

Reads `config/app.md` sections "Known console noise" and "Server error log" (both optional).

---

## Instructions

### Step 1 — Browser console

Using Playwright MCP console access, collect all console errors and warnings from the session.
Ignore routine network logs, third-party analytics noise, framework warnings unrelated to the
feature under test, and every message matching "Known console noise" in `config/app.md`.
Never report that noise as a defect.

### Step 2 — Network anomalies

Scan the session's network requests. Record only:
- Non-2xx responses (4xx, 5xx), except those matching "Known console noise"
- Write requests (POST/PUT/PATCH/DELETE) firing when unexpected
- Payloads sending more data than expected (e.g. a save including entities not being edited)
- Unexpectedly empty payloads or responses on requests expected to carry data

For each: method, URL, status, brief payload summary (truncate at 300 characters). Omit normal requests.

### Step 3 — Server error log

Use "Server error log" in `config/app.md`: open the page URL it names, or run the command it
gives. Collect the exceptions logged during the session. A configured log with no exceptions
gives `debug_exceptions: []`, which is evidence against silent data-loss bugs, so record it
explicitly. When the section is absent or says "none", record `"debug_exceptions": "not configured"`
(not `[]`).

---

## Output contract

```json
{
  "console_errors": [
    {
      "message": "TypeError: Cannot read property 'id' of undefined",
      "severity": "error"
    }
  ],
  "network_anomalies": [
    {
      "method": "POST",
      "url": "/api/templates/save",
      "status": 200,
      "payload_summary": "Sends all three template types; SMS and Push are empty strings"
    }
  ],
  "debug_exceptions": [
    {
      "type": "EXCEPTION",
      "message": "...",
      "timestamp": "2026-01-15T10:00:00"
    }
  ]
}
```

`debug_exceptions` is `[]` (none found) or the string `"not configured"`.
