# Markdown outline panel (Confluence-style TOC)

## Intent

Jump between sections of long markdown docs (e.g. 1500-line test runbooks) while reading. Floating outline on the right of the preview, like Confluence's page TOC.

## Goals

- Outline of h1–h3 headings, indented by level, beside the markdown preview (Read and Split modes).
- Click a heading: smooth-scroll the preview to it.
- Current section highlighted as you scroll.
- Toggle show/hide, remembered across launches.

## Non-goals

- Inline `[TOC]` marker in the markdown.
- Outline for PlantUML files, or in the sidebar file tree.
- Outline in PDF export.

## Anti-goals

- Panel covering the text it outlines.
- Outline that disagrees with the rendered headings.

## Approaches

1. **Panel inside the preview page (picked).** `markdown.js` builds it from the headings marked rendered. Exact match, no Swift↔JS round trip for scroll, small. JS is view code, not unit tested (same as the existing diagram overlay and pinch zoom).
2. SwiftUI panel fed by a tested `StudioCore` parser. Rejected: two heading parsers can disagree (code blocks, setext, duplicates), needs a two-way bridge, ~3× the work.
3. Sidebar tree under each file. Rejected: crowds the file tree, sits away from the text.

## Design

Mockup: `~/personal/figcraft/sequence.figcraft` frame **29 · Markdown outline · 1 · inside preview** (dark). Frame 30 (own panel) was the rejected alternative.

- `markdown.js`, after each `renderDoc`: collect `h1, h2, h3` in `#c`, give each a unique `id` (slug of its text, `-2`, `-3` on duplicates), rebuild a fixed `<nav id="toc">` on the right. Each entry is a link with the heading's text.
- Look (frame 29): no box; "Table of contents" label (11px, `--muted`) with a "Hide ⇥" link on the right; 1px rail (`--line`) down the left of the list; ~232px wide. h1/h2 entries 12.5px `--fg`, indented 12/24px; h3 entries 12px `--muted`, indented 38px. Long titles wrap. Active entry: accent text on an accent tint (~12%) with 6px radius. Article is centred in the space left of the outline (body right padding 280px), so it never runs under it (changed after review of the build).
- h3 entries show only under the active h2, so docs with `### Step 1–4` in every section stay short.
- Click: `preventDefault`, `scrollIntoView({behavior: 'smooth'})`. No real navigation, so `MarkdownView.Coordinator.decidePolicyFor` stays unchanged.
- Current section: `IntersectionObserver` (or scroll listener) marks the last heading above the top of the viewport; its entry gets an active style and is kept visible inside the panel.
- Hidden when fewer than 2 headings, or when the page is narrower than 900px (Split mode, small windows).
- Toggle: small button at the top right of the page. State from UserDefaults `markdownOutlineShown` (default on), written into the page as `data-outline` in `MarkdownView.page`; toggling posts through a `WKScriptMessageHandler` and Swift saves it.
- Styling in `markdown.css` using `Theme.cssVariables` only, no hex. `cssVariables` has no accent yet: add `--accent` there (dark `#F0904A`, light `#E2702A`, same as `Theme.accent`). Muted text, accent for the active entry, matching the sidebar rows.
- `@media print { #toc { display: none } }` so PDF export is unchanged.
- Re-render (Split mode typing) rebuilds the outline and keeps scroll position.

## Left to the builder

- Exact panel width, font size, spacing (match sidebar look).
- Observer vs scroll listener for the active entry.
- Docs: add an outline section to `docs/features/diagrams.md` (markdown preview lives there); bump `VERSION` minor.
- UI cannot be screenshotted here: say it is unverified.
