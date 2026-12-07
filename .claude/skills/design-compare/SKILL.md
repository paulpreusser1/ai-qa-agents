---
name: design-compare
description: Compare Figma design token values against DOM computed CSS values by token name first and raw value second, then compare Figma PNG frames against app screenshots. Produce a structured deviation report with severity annotations.
version: 1.0.0
changed: 2026-12-07
---

Pass 1 compares computed CSS against the design by **token name** first: the app's token names
mirror the Figma Style names, so most checks are "does the computed value equal the token the
design names", not "do two hexes agree". Pass 2 (screenshots) exists to **disconfirm** Pass 1
as much as to add findings: a Pass-1 finding the screenshot contradicts is dropped.

---

## Inputs

```json
{
  "figma": { },
  "dom": { },
  "sub_views": [ ],
  "frame_map": [ ],
  "tokens_path": "{output_dir}/tokens.json",
  "output_dir": ".claude/output/commands/qa-review-design/{run-folder}"
}
```

- `figma` — figma-read output: `design_tokens` (per view, with Figma Style names where the
  design uses them), `figma_pngs`, `figma_notes`, `errors`. `figma_pngs` and `design_tokens`
  are keyed by the frame's `state`; `sub_views[i].view` and `dom` use that same key.
- `dom` — dom-inspect output: per view, per element, per property
  `{ value, token, expected, matched_tokens }`, plus `border-width` and `height` on every
  element, plus probed absences, plus `boxes` (per element `{ x, y, width, height }`).
- `frame_map` — from figma-read, optional: one entry per frame. This skill reads `state`,
  `boxes` (frame-relative layer rects) and `viewport`.
- `tokens_path` — the token file written by `scripts/design-tokens.sh` from `$APP_DESIGN_TOKENS_FILE`; read it once with
  the `Read` tool. `tokens` is token → value, `by_value` is value → **list** of tokens,
  `figma_typography` is Figma typography Style → font token. If the file is absent or
  `dom.tokens_file` is `"absent"`, compare raw values and say so in Designer Notes.

---

## PNG budget

**Maximum 10 PNG reads per session: 5 Figma frames + 5 app screenshots.**

If the ticket has more views than the budget allows, prioritise views with unresolved
questions after the CSS pass — i.e. views where `dom` data was absent or incomplete,
or where the Figma notes suggest structural complexity that CSS alone cannot verify.
Note any views skipped due to budget exhaustion in the output.

---

## Comparison approach

### Pass 1 — Computed CSS vs design tokens (objective, no images)

Complete this pass for all views before loading any PNG.

For each view, element category and property:

1. **Expected token.** dom-inspect has resolved it from the Figma Style name as `token`
   (colour: lowercase, `/` → `-`, prefix `--`, full join then last segment; typography via
   `figma_typography`). Re-derive only if `token` is missing. If no token resolves, add a
   Designer Note ("Figma Style X has no app token") and compare raw values for that property.
2. **Compare the computed value to `tokens[token]`.** Equal → match. Different → deviation.
3. **Reverse lookup** only when the property has no Figma Style name: report the **full**
   `matched_tokens` list, never "the token" — `#6b7280` is both `--gray-500` and
   `--text-muted`. For sizes, only the property's own family counts (`font-size` ↔
   `--font-size-*`, spacing ↔ `--space-*`; radii have none).

**Phrasing.** Report every deviation as `value = token X (expected Y)`, e.g.
`#6b7280 = --gray-500 or --text-muted (expected --gray-700 = #374151)`. A token
mismatch is an **inference**: a hard-coded `#2563eb` and `var(--primary-600)` compute
identically, and nothing inspects the cascade. State the match and the expectation; do not
assert authorship.

Value tolerances (apply after token resolution):

- Colors arrive pre-converted to lowercase hex from dom-inspect — compare directly.
- Treat spacing and border-radius values as matching if within 1px.
- Treat font-weight as matching if the numeric values are equivalent (700 = bold).
- **Border-box padding.** Figma reports padding on the border box; the browser reports it
  inside the border. Compare the app's `padding` + `border-width`, per side, to the Figma value:
  `12px` padding on a `1px` border matches a Figma `13px`.
- **Fully round radius.** A `border-radius` ≥ `height / 2` renders as a pill or circle and
  equals any Figma "fully round" value (`999px`, `50%`, `100px` on a 24px badge).
- Flag as a deviation only if values differ outside these tolerances.

**Absence rule.** An element is absent in Pass 1 **only** when dom-inspect emitted
`{ "absent": true, "method": "screenshot", "probed": true }`. Any other `absent` entry means
the pseudo-element / shadow-root / styled-child probe did not run; treat it as **unknown** and
route the element to Pass 2. A probed absence that the Figma notes show as present is a
deviation with `method: "screenshot"`, still subject to Pass 2 below.

For each value deviation, set `method` to `computed-css` and fill `token`.

### Pass 1b — Geometry (objective, no images)

Runs when both `dom[state].boxes` and the frame's `boxes` exist, and only if
`sub_views[view].viewport` equals the frame's `viewport`; otherwise skip the view and add one
Designer Note. Match Figma layers to inspected elements by name and compare `x, y, width,
height`. Tolerance ±2px for containers and controls; for text-sized widths (headings, labels,
buttons whose width follows their text) the looser of ±4px or 5%, since Figma and the browser
rasterise fonts differently. Set `method` to `geometry` and `token` to `null`.

### Pass 2 — Screenshot vs Figma PNG (structural, one view at a time)

**Never report a Pass-1 absence that Pass 2 contradicts.** If the screenshot shows the
element, icon, underline or fill Pass 1 recorded as missing, drop the finding — do not keep
it as "unverified". A Pass-1 value deviation that is visibly wrong in the render (the button
is plainly the primary blue) goes to Designer Notes as a probe discrepancy, not a deviation.

Frames are states, not URLs: several may share one URL, and `view` is the state slug
throughout. Process views one at a time. For each view:
1. Read the Figma PNG (`figma.figma_pngs[view]`) into context.
2. Read the app screenshot for that state (`sub_views[view].screenshot`) into context.
3. Re-check every Pass-1 finding for this view against the two images; drop the ones the
   screenshot contradicts.
4. Perform the structural checks below.
5. Emit findings for this view.
6. Proceed to the next view. Do not hold both images beyond step 5.

Decrement the PNG budget by 2 for each view processed (1 Figma + 1 app).
Stop loading images when the budget is exhausted (10 reads = 5 views maximum).

**Mock-data artefacts are not deviations.** A status tab the product does not have, a counter
that disagrees with the rows drawn, sample copy, a stray badge state: these belong to the
mock, not the build. Put them under **Designer Notes**. The test: would the app need to
invent data, rather than change styling, to match the frame?

Structural checks per view:

**Structure & layout**
- Overall page layout (sidebar vs no sidebar, column count, panel widths)
- All sections and panels present — nothing missing wholesale

**Navigation & tabs**
- Tab and segment labels match exactly (wording and order)
- Tab icons match

**Table / listing views**
- Column count matches
- Every column header label matches exactly
- No extra columns in the app not in Figma
- Status/badge component type matches (pill vs dot vs icon)

**Form views**
- Every field label matches exactly
- Control types match (toggle vs checkbox, dropdown vs radio card group,
  multi-select vs searchable combobox)
- All form fields and sections present
- Search inputs present or absent as per Figma

**Copy**
- All headings, labels, placeholder text, helper text match word-for-word
- Button labels match including secondary and cancel actions
- Cross-reference against `figma.figma_notes[view]` — copy comparisons that can be
  resolved from the text notes do not require reading the PNG and do not count against
  the budget.

**Missing or extra elements**
- Elements in Figma but absent from the app (subject to the absence rule and the
  disconfirmation above)
- Elements in the app not present in Figma

For each deviation found via PNG comparison, set `method` to `screenshot`.

---

## Severity — agent judgement

Apply your own severity judgement to each deviation. Consider:
- Impact on user comprehension and usability
- Prominence of the element (primary CTA vs footer label)
- Distance from the design intent (completely wrong component vs 2px spacing difference)

Use: Critical / High / Medium / Low

---

## Deviation table

The **Token** column holds the expected token and, after a reverse lookup, the candidate
list; `—` for geometry and screenshot deviations.

| Element | Property | Expected (Figma) | Actual (app) | Token | Method | Severity |
|---------|----------|-----------------|--------------|-------|--------|----------|
| Heading | color | #374151 (Gray/Gray-700) | #6b7280 | expected `--gray-700`; actual = `--gray-500` or `--text-muted` | computed-css | Medium |
| Primary button | width | 120px | 132px | — | geometry | Low |
| Status badge | component type | Pill with label | Dot indicator | — | screenshot | Medium |

---

## Output contract

`token` is the expected token (or `null`); `matched_tokens` lists the tokens whose value
equals the actual value (may be empty or several). `method` is `computed-css`, `geometry` or
`screenshot`.

```json
{
  "deviations": [
    {
      "view": "Email",
      "element": "Heading",
      "property": "color",
      "expected": "#374151 (Figma: Gray/Gray-700)",
      "actual": "#6b7280",
      "token": "--gray-700",
      "matched_tokens": ["--gray-500", "--text-muted"],
      "method": "computed-css",
      "severity": "Medium"
    },
    {
      "view": "Email",
      "element": "Primary button",
      "property": "width",
      "expected": "120px",
      "actual": "132px",
      "token": null,
      "matched_tokens": [],
      "method": "geometry",
      "severity": "Low"
    },
    {
      "view": "Email",
      "element": "Status badge",
      "property": "component type",
      "expected": "Pill badge with text label",
      "actual": "Dot indicator with no label",
      "token": null,
      "matched_tokens": [],
      "method": "screenshot",
      "severity": "Medium"
    }
  ],
  "disconfirmed": [
    {
      "view": "Email",
      "element": "Active tab underline",
      "pass1": "absent",
      "reason": "screenshot shows the 1px primary-colour underline; painted by ::after"
    }
  ],
  "designer_notes": [
    "Figma frame 'Email' shows an 'Archived' status tab; the app has no such state (mock-data artefact)."
  ],
  "views_checked": ["Email", "SMS"],
  "views_skipped": [],
  "png_reads_used": 4,
  "no_deviations_found": false
}
```
