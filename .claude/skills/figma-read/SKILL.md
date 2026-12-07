---
name: figma-read
description: Read Figma design data for all frames linked in a ticket. Extract design token values, build a frame map of app views, and download PNG exports for visual comparison.
version: 1.0.0
changed: 2026-12-07
---

Read Figma design data for all frames linked in a ticket. Extract design token values with
their Style names, build a frame map of UI states, and download PNG exports for visual
comparison.

---

## Inputs

```json
{
  "ticket": { },
  "output_dir": ".claude/output/commands/qa-review-design/{run-folder}"
}
```

---

## Reading a `get_figma_data` response

Six sections, fixed order: `NAME / GLOBAL_VARS / ELEMENTS / COMPONENTS / COMPONENT_SETS / NODES`.

- `GLOBAL_VARS` — every alias `NODES` uses (`Primary/Primary-600`, `Body/M-14px/Medium`,
  `layout_*`) resolves here to a literal. Style-bound paints are keyed by their Style name;
  only unnamed paints get `fill_<hash>`. The Style name is what dom-inspect maps to a
  design token, so record it next to each value in `design_tokens`.
- `ELEMENTS` — bodies of the `EL-<hash>` templates that `NODES` abbreviates as
  `template=EL-…`. A node showing only a template reference has its box model here.
- `COMPONENTS` — component-instance names; `NODES` — the frame tree (text, instances, fills,
  strokes, radii, layout, `absoluteBoundingBox`).

A full-page frame overruns the tool output cap and the payload is written to a file under the
session's `tool-results/` directory. That result is the normal input, not an error: locate the
section offsets, then `Read` only the spans you need.

The oversized-output message names the saved file; copy that path into `FILE` first.

```bash
FILE="<path of the tool-results file named in the oversized output>"
grep -n '^GLOBAL_VARS:\|^ELEMENTS:\|^COMPONENTS:\|^COMPONENT_SETS:\|^NODES:' "$FILE"
grep -A8 -E '^(Headings/H2|Primary/Primary-100|Gray/Gray-900):' "$FILE"   # only the aliases NODES references
```

Every call re-emits the whole `GLOBAL_VARS` block, so prefer few targeted calls over many
small ones.

---

## Instructions

### Step 1 — Discover frames

For each Figma URL in `ticket.figma_urls`:
- Call `get_figma_data` with `depth=2` once, on the linked node, to enumerate child frames
  and their ids. Fetch each frame by node id afterwards; never re-request the whole section.
- **Frames are UI states, not URLs.** Several frames share one app route (panel empty, modal
  open, row selected, toast shown) and often share one frame name. Give each frame a
  kebab-case `state` slug from its name plus its place in the flow (`templates-empty`,
  `edit-template-modal`) and an `index` from its x-order on the canvas (1-based). `state`
  is the view key everywhere downstream; keying by raw frame name would overwrite the PNGs
  and notes of every frame that shares a name.
- **Flow arrows are the state graph.** IMAGE-SVG (or text) nodes named like `Button --> Modal`
  sit between consecutive frames; the left side is the user action that reaches the frame on
  the right. Derive `reached_by` from them (`"click Edit"`), `null` when no arrow
  points at the frame.
- `url_or_view` — the app route or view label. Child frame names beat parent section labels;
  when a name is ambiguous, cross-reference `ticket.pages_in_scope` and
  `ticket.acceptance_criteria`.
- `viewport` — the frame's `absoluteBoundingBox` width/height rounded to integers, fallback
  `1440×900` when absent. `origin` — its x/y.

### Step 2 — Extract design token values

For each frame, from `NODES` resolved through `GLOBAL_VARS`:
- Fill colours (hex) — backgrounds, text, borders, icons
- Typography — font-family, font-size, font-weight, line-height, letter-spacing
- Border radius; padding and gap where present
- `components` — component-instance names in the frame (`Card`, `ListItem`)
- `boxes` — `absoluteBoundingBox` of the layers that matter (component instances and the
  text/containers the acceptance criteria name), with the frame `origin` subtracted so they
  are frame-relative. Not every node.

Record the Style name with every value (`"Primary/Primary-600": "#2563eb"`). Canary: count
Style-named keys against `fill_*` keys per frame. If most paints are `fill_*`, add
`"<state>: N of M paints unnamed — file no longer uses named Styles"` to `errors`; token-name
matching downstream then degrades to raw values and the reader should know why.

### Step 3 — Download PNG exports and write structural notes

- One `download_figma_images` call for all frames; save each to
  `{output_dir}/screenshots/figma/NN-<state>.png` (`01-templates-empty.png`).
- **Do NOT use the Read tool to view the saved PNG.** PNGs are reserved for the per-view
  visual comparison pass in design-compare, where they are loaded one at a time.
- From the `get_figma_data` response already in hand, write structural notes to
  `{output_dir}/figma-notes/NN-<state>.md`: text nodes (labels, headings, button text,
  column headers, placeholders, helper text), component instance names (these reveal control
  types — toggle vs checkbox, pill badge vs dot indicator), and top-level layout (sidebar,
  column count, panel structure). design-compare uses these for copy and structure checks
  without loading the image.

### Step 4 — Handle errors gracefully

If the Figma MCP returns an error (document not shared, node not found, token expired):
- Note the error in `errors`
- Continue with whatever frames were successfully read
- Do not abort the entire review for a single failed frame

---

## Output contract

```json
{
  "frame_map": [
    {
      "index": 1,
      "state": "templates-empty",
      "frame_name": "<Figma frame name>",
      "reached_by": "<user action that reaches this state, from the flow arrows or notes, or null>",
      "url_or_view": "<app route or view label, or null>",
      "viewport": { "width": 1440, "height": 900 },
      "origin": { "x": 0, "y": 0 },
      "png": "{output_dir}/screenshots/figma/01-templates-empty.png",
      "components": ["Card", "ListItem"],
      "boxes": { "<layer name>": { "x": 0, "y": 0, "width": 0, "height": 0 } }
    }
  ],
  "figma_pngs": { "templates-empty": "{output_dir}/screenshots/figma/01-templates-empty.png" },
  "design_tokens": { "templates-empty": { "Primary/Primary-600": "#2563eb", "Body/M-14px/Medium": "500 14px/20px Inter" } },
  "figma_notes": { "templates-empty": "{output_dir}/figma-notes/01-templates-empty.md" },
  "errors": []
}
```
