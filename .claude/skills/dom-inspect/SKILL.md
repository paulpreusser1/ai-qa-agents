---
name: dom-inspect
description: Extract computed CSS property values from key elements in each app view using the playwright MCP, resolve them to design-token names, and probe pseudo-elements and shadow roots before declaring anything absent. Output feeds design-compare.
version: 1.0.0
changed: 2026-12-07
---

Extract computed CSS values from key elements in each app view with the `playwright` MCP
(`mcp__playwright__*`) and resolve each value to the design token it matches, so
design-compare can compare by token **name** first and raw value second.

Playwright is the only browser client that holds the authenticated app session (launched
with `--storage-state`). Any other browser MCP lands on the sign-in page, where every
element reads as absent.

---

## Inputs

```json
{
  "sub_views": [ ],
  "design_tokens": { },
  "frame_map": [ ],
  "tokens_path": "{output_dir}/tokens.json",
  "output_dir": ".claude/output/commands/qa-review-design/{run-folder}"
}
```

- `sub_views` — from app-navigate: one entry per app view, with its URL or reach path and
  the screenshot already taken for it.
- `frame_map` — from figma-read, optional: one entry per Figma frame. This skill reads
  `state` (the view key, equal to `sub_views[i].view`), `components` (Figma component names
  instanced in the frame) and `viewport`.
- `design_tokens` — from figma-read: per-view map of Figma properties to resolved values,
  with the Figma Style name where the design uses one (`Primary/Primary-600 = #2563eb`,
  `Body/M-14px`).
- `tokens_path` — the token file written by `scripts/design-tokens.sh` from `$APP_DESIGN_TOKENS_FILE`. Read it once with
  the `Read` tool before the first view:

```json
{
  "source": "src/styles/tokens.css",
  "generated": "<ISO-8601>",
  "tokens":     { "--primary-600": "#2563eb", "--gray-700": "#374151", "--font-size-m": "14px" },
  "by_value":   { "#6b7280": ["--gray-500", "--text-muted"] },
  "figma_typography": { "Body/M-14px": "--font-size-m" }
}
```

  `tokens` is token → value (colours lowercase 6-digit hex). `by_value` is value → **list**
  of tokens; several values may be shared (e.g. `#6b7280`), so a value alone
  never identifies one token. `figma_typography` maps Figma typography Styles to font tokens (from the optional `config/figma-typography.tsv`; `{}` when absent).
  If the file is missing (`design-tokens.sh` exit 4, `TOKENS_ABSENT`), emit `"tokens_file": "absent"`, skip Step 4, and still emit raw
  values.

---

## Instructions

### Step 1 — Identify elements to inspect

Inspect every category in the generic list below that the view contains. When `frame_map` is
present, add one element per entry in the frame's `components` list, plus the headings, labels
and containers the acceptance criteria name. The components extend the list; they never
replace it — a modal's width, a panel's shadow or a plain label's colour is not a component
instance and would otherwise go unchecked. Use the `design_tokens` from figma-read to know
which properties to prioritise.

- **Primary action button** — background-color, border-radius, font-weight, font-size,
  color, border
- **Secondary/tertiary buttons** — background-color, border, border-radius, color
- **Page/section heading** — font-family, font-size, font-weight, color, line-height
- **Body text / labels** — font-family, font-size, font-weight, color
- **Card, panel or modal container** — background-color, border-radius, padding, border,
  box-shadow, width
- **Form inputs (text, textarea, select)** — border-color, border-radius, background-color,
  font-size, padding
- **Badge or status indicator** — background-color, border-radius, font-size, font-weight
- **Sidebar (if present)** — background-color, width
- **Table header row** — font-weight, font-size, color, background-color

Targeting is class-first: map the Figma component name to the app's component class (`Card` →
`.card`, `ListItem` → `.list-item`) and confirm it exists in the style location named in
`config/app.md` "Styles and design tokens"; fall back to ARIA role or
visible text. Never target by a generated or hashed class.

**Always emit `border-width` and `height` for every element.** design-compare needs them:
Figma reports padding on the border box, so the app's padding is only judgeable together with its
border, and "fully round" is only recognisable against the element's height.

### Step 2 — Extract computed values

For each view, drive the browser to the view (app-navigate has confirmed the route), then
call `mcp__playwright__browser_evaluate` **once per view** with a function that collects every
element category in one pass, passing `filename: "{output_dir}/dom/{view}.json"` so the dump
goes to disk, not into context. Read the file with the `Read` tool and build the output from
it.

Example evaluate function for one category (extend it to return all categories for the view):

```js
() => {
  const pick = (el) => {
    if (!el) return null;
    const s = getComputedStyle(el);
    return {
      'background-color': s.backgroundColor,
      'border-radius': s.borderRadius,
      'border-width': s.borderWidth,
      'height': s.height,
      'font-weight': s.fontWeight,
      'font-size': s.fontSize,
      'color': s.color,
      'padding': s.padding
    };
  };
  const primary = document.querySelector('[role="button"]')
    || Array.from(document.querySelectorAll('button'))
         .find(b => /save|create|add/i.test(b.textContent.trim()));
  return { primary_button: pick(primary) /* , heading: pick(...), card: pick(...) */ };
}
```

Post-process every value before storing:
- Convert `rgb()` / `rgba()` with alpha 1 to **lowercase 6-digit hex** — the only form
  compared.
- Keep `px` units as computed. Do not round.

If a screenshot is needed (for example to confirm an absence in Step 3), call
`mcp__playwright__browser_take_screenshot` with `scale: "css"` — the parameter is required,
and CSS scale keeps measurements comparable with the Figma frame. Save under
`{output_dir}/screenshots/` with the view name in the filename.

### Step 2b — Geometry

The page must still be at the frame's `viewport` (app-navigate resized it); rects taken at
another size are not comparable to the Figma boxes. Once per view, call
`mcp__playwright__browser_snapshot` with `boxes: true` and
`filename: "{output_dir}/dom/{view}-boxes.txt"` — every node then carries
`[box=x,y,width,height]`, viewport-relative CSS px. Read the file, take the rects of the
elements inspected in Step 2 and emit them as the view's `boxes` (see Output contract). Do not
round.

### Step 3 — Probe before declaring absence

Apps often paint chrome outside the element's own box: a check icon on a selected tile or an
active-tab underline is `::after`, a status dot is a `span::after`, and a custom element (web
component) paints its tinted box inside its shadow root while the host computes
`background: transparent`. `querySelector` plus `getComputedStyle(el)` reports
all of these absent while they are on screen.

So before any element or property is recorded as `{ "absent": true }`, run all three checks,
**targeted at the element in question** — never a whole-page `querySelectorAll('*')` walk:

```js
// 1. pseudo-elements — both of them, on the element AND on its styled child
const a = getComputedStyle(el, '::after'), b = getComputedStyle(el, '::before');
// a.content !== 'none' means something is painted. Then read backgroundColor,
// width, height, borderRadius, position, left, top off THAT object.

// 2. shadow root — the host box is usually transparent and unstyled
el.shadowRoot && [...el.shadowRoot.querySelectorAll('*')]
  .filter(e => e.getBoundingClientRect().width > 0)

// 3. the styled child — the visual box is often one level in from the
//    element the text or the input sits on
```

Cue: an element that computes transparent background, `0px` radius and `0px` padding but
occupies real space on screen is styled in one of those three places.

When a probe finds the styling, record those values as the element's values and add
`"probe": "::after"` (or `"shadowRoot"`, `"styled-child"`).

If all three probes find nothing, the absence is a **candidate**. Confirm it against the
view's screenshot (`sub_views[view].screenshot`, or take one) and emit it as
`{ "absent": true, "method": "screenshot", "probed": true }`. design-compare discards any
absence without that marker.

### Step 4 — Resolve values to token names

For each property of each inspected element:

**Forward map first** — when figma-read recorded a Figma Style name for the property:
- Colour Styles: lowercase, `/` → `-`, prefix `--`. Try the full join
  (`Gray/Gray-700` → `--gray-700`); if that token is not in `tokens`, try the segment
  after the last `/` (`Primary/Primary-600` → `--primary-600`).
- Typography Styles: look up `figma_typography` (`Body/M-14px` → `--font-size-m`).
- Record the result as `token` and `tokens[token]` as `expected`. If nothing resolves, set
  `token: null` and put the Style name in `figma_style` so design-compare can report the gap.

**Reverse lookup second** — for computed values with no Figma Style name, look the value up
in `by_value` and record the **full list** as `matched_tokens`; `#6b7280` is both
`--gray-500` and `--text-muted`. Filter sizes by the property's token family:
`font-size` keeps `--font-size-*`, `padding`/`margin`/`gap` keep `--space-*` (`14px` may be in
both). There is no radius family, so `border-radius` gets `[]`.

A token match is an **inference**, not proof: a literal `#2563eb` and `var(--primary-600)`
compute identically, and nothing here inspects the cascade. Say what the value matches and
what was expected; leave authorship open.

---

## Output contract

Per view, per element, per property: `value` (computed, colours as lowercase hex), `token`
(forward-mapped, or `null`), `expected` (`tokens[token]`), `matched_tokens` (from
`by_value`, may be empty). `border-width` and `height` on every element. Absences carry
`method: "screenshot"` and `probed: true` or are not emitted. Per view, `boxes` holds
`{ x, y, width, height }` for each inspected element, viewport-relative CSS px (Step 2b);
omit the key when no snapshot was taken.

```json
{
  "tokens_file": "present",
  "Email": {
    "primary_button": {
      "background-color": { "value": "#2563eb", "token": "--primary-600", "expected": "#2563eb", "matched_tokens": ["--primary-600"] },
      "font-size": { "value": "14px", "token": "--font-size-m", "expected": "14px", "matched_tokens": ["--font-size-m"] },
      "border-radius": { "value": "4px", "token": null, "expected": null, "matched_tokens": [] },
      "border-width": { "value": "0px", "token": null, "expected": null, "matched_tokens": [] },
      "height": { "value": "32px", "token": null, "expected": null, "matched_tokens": [] }
    },
    "heading": {
      "color": { "value": "#6b7280", "token": "--gray-700", "expected": "#374151", "matched_tokens": ["--gray-500", "--text-muted"] },
      "border-width": { "value": "0px", "token": null, "expected": null, "matched_tokens": [] },
      "height": { "value": "24px", "token": null, "expected": null, "matched_tokens": [] }
    },
    "active_tab_underline": {
      "probe": "::after",
      "background-color": { "value": "#2563eb", "token": "--primary-600", "expected": "#2563eb", "matched_tokens": ["--primary-600"] },
      "border-width": { "value": "0px", "token": null, "expected": null, "matched_tokens": [] },
      "height": { "value": "1px", "token": null, "expected": null, "matched_tokens": [] }
    },
    "sidebar": { "absent": true, "method": "screenshot", "probed": true },
    "boxes": {
      "primary_button": { "x": 1288, "y": 76, "width": 120, "height": 32 }
    }
  }
}
```
