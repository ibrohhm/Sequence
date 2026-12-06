# Markdown Outline Panel Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Confluence-style "On this page" outline floating at the right of the markdown preview, for jumping between sections while reading.

**Architecture:** Pure outline logic (slugs, active heading, which h3s show) in a new browser script `App/Resources/outline.js`, tested with `node --test`. `markdown.js` uses it after each render to build `<nav id="toc">`, track the active section on scroll and handle clicks. Show/hide state lives in UserDefaults; Swift writes it into the page and a script message handler saves toggles.

**Tech Stack:** Plain JS in WKWebView, CSS, SwiftUI/WebKit (`MarkdownView`), Node 22+ built-in test runner.

**Spec:** `docs/superpowers/specs/2026-12-06-markdown-outline-design.md` (mockup: `~/personal/figcraft/sequence.figcraft` frame 29)

## Global Constraints

- Colours only through `Theme.cssVariables`; no hex in `markdown.css`, `markdown.js` or `MarkdownView`.
- Markdown preview keeps escaping raw HTML; entry text is set with `textContent`, never `innerHTML`.
- Headings h1–h3 only; outline hidden when fewer than 2 headings or page narrower than 700px.
- Outline never prints (PDF export unchanged).
- UserDefaults key `markdownOutlineShown`, default `true`.
- A new resource file must be added to the `cp` line in `build-app.sh`.
- Run `./test.sh` before every commit. Stage files by name. No `Co-Authored-By`.
- Version: the feature commit bumps `VERSION` 1.58.3 → 1.59.0.

## Review Focus

1. Duplicate headings (`### Step 1` in every section): each gets a unique id and a click jumps to the right one. Test in Task 1.
2. Headings that slug to nothing (`### !!!`, emoji only): id falls back to `section`, still unique. Test in Task 1.
3. h3 before any h1/h2 (doc starting with `###`): always visible, never orphaned. Test in Task 1.
4. Scrolled above the first heading: nothing active, no h3s shown. Test in Task 1.
5. Split mode typing re-renders every keystroke: outline rebuilds and the active entry is recomputed right after render, not only on the next scroll. Manual check in Task 2.

---

### Task 1: Outline logic

**Files:**
- Create: `App/Resources/outline.js`
- Create: `Tests/js/outline.test.cjs`
- Modify: `test.sh` (run `node --test Tests/js` before `swift test`)
- Modify: `CLAUDE.md` (Commands: `./test.sh` also runs the JS tests; needs Node)

**Interfaces:**
- Produces global `Outline` (browser) / `module.exports` (node), with:
  - `Outline.slug(text: string) -> string`
  - `Outline.build(headings: {level: 1|2|3, text: string}[]) -> {level, text, id}[]`
  - `Outline.activeIndex(tops: number[], offset: number) -> number` (−1 when none)
  - `Outline.visible(entries: {level}[], active: number) -> boolean[]`

- [ ] **Step 1: Write the failing tests** in `Tests/js/outline.test.cjs` (`node:test`, `node:assert/strict`, `require('../../App/Resources/outline.js')`):

```js
test('slug lowercases and dashes', () => assert.equal(O.slug('Section 3: Modal Repayment (Agent)'), 'section-3-modal-repayment-agent'));
test('slug keeps non-latin letters', () => assert.equal(O.slug('Langkah Ü 1'), 'langkah-ü-1'));
test('slug of symbols is section', () => assert.equal(O.slug('!!! 🚀'), 'section'));
test('build makes duplicate ids unique', () => assert.deepEqual(
  O.build([{level:2,text:'A'},{level:3,text:'Step 1'},{level:2,text:'B'},{level:3,text:'Step 1'},{level:3,text:'!!!'},{level:3,text:'?'}]).map(e => e.id),
  ['a','step-1','b','step-1-2','section','section-2']));
test('activeIndex is last heading at or above offset', () => assert.equal(O.activeIndex([-300, -10, 80, 400], 80), 2));
test('activeIndex is -1 above first heading', () => assert.equal(O.activeIndex([120, 400], 80), -1));
const doc = [{level:1},{level:2},{level:3},{level:3},{level:2},{level:3}];
test('h3 shows only under active h2', () => assert.deepEqual(O.visible(doc, 4), [true,true,false,false,true,true]));
test('active h3 keeps its siblings', () => assert.deepEqual(O.visible(doc, 3), [true,true,true,true,true,false]));
test('no active hides all h3', () => assert.deepEqual(O.visible(doc, -1), [true,true,false,false,true,false]));
test('h3 before any h1/h2 always shows', () => assert.deepEqual(O.visible([{level:3},{level:2},{level:3}], -1), [true,true,false]));
```

- [ ] **Step 2: Run** `node --test Tests/js` — Expected: FAIL, `Cannot find module`.

- [ ] **Step 3: Implement `App/Resources/outline.js`**: one `const Outline = {...}` object, ending `if (typeof module === 'object') module.exports = Outline;`. `slug`: lowercase, replace runs of anything not `[\p{L}\p{N}]` (flag `u`) with `-`, trim dashes, empty → `section`. `build`: suffix `-2`, `-3`… on ids already used. `visible`: an h3's parent is the nearest earlier entry with level < 3; it shows when it has no parent, or its parent is the active entry's own parent-or-self (h1/h2 active → itself; h3 active → its parent).

- [ ] **Step 4: Run** `node --test Tests/js` — Expected: 10 pass.

- [ ] **Step 5: Wire into `test.sh`**: `node --test Tests/js || exit 1` before the `exec swift test` line. Update `CLAUDE.md` Commands line for `./test.sh`. Run `./test.sh` — Expected: node tests pass, then swift suites pass.

- [ ] **Step 6: Commit** (no `VERSION` bump: the app does not load `outline.js` yet)

```bash
git add App/Resources/outline.js Tests/js/outline.test.cjs test.sh CLAUDE.md
git commit -m "test(markdown): add outline helpers with node tests"
```

### Task 2: Outline panel in the preview

**Files:**
- Modify: `App/Resources/markdown.js` (`renderDoc` and new outline code)
- Modify: `App/Resources/markdown.css`
- Modify: `App/Theme.swift` (`cssVariables`)
- Modify: `App/Markdown/MarkdownView.swift` (`page`, `makeNSView`, `Coordinator`)
- Modify: `build-app.sh` (add `App/Resources/outline.js` to the `cp` line)
- Modify: `docs/features/diagrams.md`, `VERSION`

**Interfaces:**
- Consumes: `Outline.build`, `Outline.activeIndex`, `Outline.visible` (Task 1).
- Produces: JS → Swift message `window.webkit.messageHandlers.outline.postMessage(shown: Bool)`; `<html data-outline="on|off">`.

- [ ] **Step 1: Theme accent.** In `Theme.cssVariables` add `--accent:#e2702a;` to light and `--accent:#f0904a;` to dark (same values as `Theme.accent`).

- [ ] **Step 2: Page.** In `MarkdownView.page` add `data-outline="\(shown ? "on" : "off")"` to `<html>`, where `shown = UserDefaults.standard.object(forKey: "markdownOutlineShown") as? Bool ?? true`; inline `AppResources.text("outline.js")` in its own `<script>` before `markdown.js`. Add `outline.js` to `build-app.sh` `cp`.

- [ ] **Step 3: Save toggles.** `Coordinator` adopts `WKScriptMessageHandler`; `userContentController(_:didReceive:)` writes `message.body as? Bool` to `markdownOutlineShown`. Register in `makeNSView`: `view.configuration.userContentController.add(context.coordinator, name: "outline")`.

- [ ] **Step 4: Build the nav in `markdown.js`.** After `renderDoc` sets `#c`: collect `#c h1, #c h2, #c h3`, `Outline.build` them, set each heading's `id`, rebuild `<nav id="toc">` (created once, appended to `body`): head row with label "On this page" and a `button#tochide` "Hide ⇥", then one `<a href="#id" class="l1|l2|l3">` per entry, text via `textContent`. Add a `button#tocshow` "On this page" (created once) for the hidden state. Set `html.has-toc` when entries ≥ 2. Then run the active update immediately (Review Focus 5).

- [ ] **Step 5: Active + clicks + toggle in `markdown.js`.** Scroll listener throttled with `requestAnimationFrame`: `Outline.activeIndex(heading tops from getBoundingClientRect, 80)`, set `a.active` on that entry, `a.hidden` from `Outline.visible`, then `active.scrollIntoView({block: 'nearest'})` inside the nav. Click on `#toc a`: `preventDefault`, heading `scrollIntoView({behavior: 'smooth', block: 'start'})`. `#tochide` / `#tocshow`: set `document.documentElement.dataset.outline` to `off` / `on` and `window.webkit?.messageHandlers?.outline?.postMessage(false|true)` (the PDF exporter's web view has no handler).

- [ ] **Step 6: Style in `markdown.css`** (frame 29):
  - `#toc`: fixed, `top:24px; right:24px; width:232px; max-height:calc(100vh - 48px); overflow:auto; z-index:5` (below `#ov`'s 10); hidden unless `html.has-toc[data-outline="on"]`.
  - head: 11px `--muted`, label left, hide button right (no border, `--muted`).
  - list: `border-left:1px solid var(--line)`; entries `display:block; padding:4px 8px 4px 12px; border-radius:6px; color:var(--fg); text-decoration:none; font-size:12.5px`; `.l2` left padding 24px; `.l3` 38px, 12px, `--muted`; `.active` `color:var(--accent); background:color-mix(in srgb, var(--accent) 12%, transparent); font-weight:500`.
  - `html.has-toc[data-outline="on"] article { margin:0 280px 0 40px; }`.
  - `#tocshow`: fixed top-right, shown only when `html.has-toc[data-outline="off"]`; same look as `.expand` (border `--line`, `--bg`).
  - `@media (max-width:699px)`: hide `#toc` and `#tocshow`, article margin back to `0 auto`.
  - Print: `html.print #toc, html.print #tocshow { display:none !important; }` and add `margin:0` to `html.print article`.

- [ ] **Step 7: Docs + version.** In `docs/features/diagrams.md` add a "Markdown outline" bullet (what shows, h3 rule, hide state key, width cutoff, not printed, files `outline.js`/`markdown.js`/`markdown.css`, tests `Tests/js`); add `outline.js` to the `App/Resources` bullet. `VERSION` → `1.59.0`.

- [ ] **Step 8: Verify.** `./test.sh` — Expected: all pass. Then `osascript -e 'quit app "Sequence"'`, wait for exit, `./build-app.sh`, `open build/Sequence.app`. UI can't be screenshotted here, so report this checklist as unverified for the user to check on `~/amartha-dock/plantuml-flows/payment-api/test-procedure-payment-widget.md`:
  - Read mode: outline at right; clicking "Section 6" scrolls there; active entry follows scroll; Section 1's `Step 1` click lands in Section 1, Section 2's in Section 2.
  - Split mode (narrow): outline hidden; typing a new `## X` then widening shows it.
  - Hide → "On this page" button; relaunch app keeps hidden; show again.
  - Light and dark theme colours.
  - Export PDF: no outline, article not shifted.
  - A note with one heading: no outline, article centred.

- [ ] **Step 9: Commit**

```bash
git add App/Resources/markdown.js App/Resources/markdown.css App/Theme.swift App/Markdown/MarkdownView.swift build-app.sh docs/features/diagrams.md VERSION
git commit -m "feat(markdown): add on this page outline to preview"
```
