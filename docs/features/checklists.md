# Checklists

- A checklist is any `.md` file whose front matter has `checklist: true` (`Checklist.isChecklist`, built on `SlackNote.frontMatter`; CRLF is normalised first). New ones go to `<vault>/checklists/<slug>.md`; `Checklist.slug` is the Slack-note slug (`SlackNote.slug`, fallback `checklist`).
- `Checklist.parse(text, fileStem:)` returns `Checklist` (title, sections, `done`/`total`/`isDone`). Title is the first `# ` heading, else the file stem. `## ` lines open a `ChecklistSection`; items above the first `##` form an implicit section (`title == nil`), kept only when it has items.
- Item lines match `^(\s*)([-*]) \[( |x|X)\] (.*)$`, indented ones included, and belong to the nearest section. `ChecklistItem.line` and `ChecklistSection.line` are 0-based line indexes (lines split on `\n`, trailing `\r` dropped). Lines inside front matter or ``` fences are never items or sections. Other lines are ignored by the parser.
- Fixtures: `Tests/Fixtures/checklists/*.md` with a sibling `*.json` holding the expected parse (`{"title", "sections": [{"title": null|"..", "items": [{"text", "checked", "line"}]}]}`). `ChecklistTests.parsesEveryFixture` checks every pair; the MCP TypeScript port reads the same files.

## Edit operations

`Checklist.apply(op, to: text) throws -> String` (`ChecklistEdit.swift`) returns the new file text; it reuses the parser's line splitting, front-matter skip and fence rule (`Checklist.classify`). Untouched lines are kept as they were; each existing line keeps its own ending (`\n` or `\r\n`, so mixed files stay as they were) and a missing final newline is preserved. Inserted lines use the file's dominant ending: `\r\n` when more than half of its newlines are `\r\n`, else `\n`. `Checklist.create(title:sections:)` builds a new file: `---\nchecklist: true\n---\n# <title>\n\n` plus `## <s>\n\n` per section.

Op JSON (shared with the TypeScript port): an object with an `"op"` tag plus named fields. `ref` is `{"section": string|null, "item": string, "occurrence": int}` (`section` null = the implicit group above the first `##`; `occurrence` 0 = first item with that trimmed text in the section). `direction` is `up|down|intoAbove|outToNext`.

| op | fields |
| --- | --- |
| `setChecked` | `ref`, `checked` |
| `addItem` | `section` (string\|null), `text`, `after` (ref\|null) |
| `addSection` | `title`, `after` (section title\|null; null = end of file) |
| `renameItem` | `ref`, `to` |
| `renameSection` | `section`, `to` |
| `renameTitle` | `title` |
| `moveItem` | `ref`, `direction` |
| `moveSection` | `section`, `direction` |
| `deleteItem` | `ref` |
| `deleteSection` | `section` |

- Item and section text is flattened: split on newlines, parts trimmed, empties dropped, joined with a space. Section titles are compared trimmed.
- `addItem`: after an item goes right after that item and its continuation, copying its indent and bullet; otherwise at the end of the section's last item (right after the heading when it has none; for the implicit group, after the `# ` title line or the front matter). New line is `- [ ] text`.
- `addSection`: inserted after the last non-blank line of `after` (or of the file), preceded by a blank line; a blank line follows when the next line is not blank.
- `renameTitle` replaces the first `# ` line, or inserts `# title` after the front matter. `renameSection` to an existing title is `sectionExists`.
- `moveItem`: `up`/`down` swap with the neighbouring item in the same section; `intoAbove` goes to the end of the previous group (the implicit group only when it has items), `outToNext` to the start of the next group. Continuation lines travel with the item. Moves at an edge, and `moveSection` with `intoAbove`/`outToNext`, return the text unchanged. `moveSection` swaps whole groups, heading through last non-blank line.
- `deleteItem` removes the item and its continuation. `deleteSection` removes the heading and its items with their continuations; other lines (free text, blanks) stay.
- Continuation = following non-blank, non-item lines indented deeper than the item.
- `addItem` with `after` requires `after.section` to equal `section` (both trimmed, null equals null); otherwise it is `notFound`.
- Empty or whitespace-only titles (after flattening) in `addSection`, `renameSection` and `renameTitle` throw `emptyTitle`.
- Errors (`ChecklistError.message`, the exact text): `Section "x" not found`, `Item "x" not found in section "y"` (`Item "x" not found` for the implicit group), `Section "x" already exists`, `Title is empty`, `After item is in section "a" but section is "b"` (`(none)` stands for a null section).
- Fixtures: `Tests/Fixtures/checklists/edits.json`, an array of `{"name", "input", "op", "expected"}` or `{"name", "input", "op", "error": "<message>"}`. `ChecklistEditTests.appliesEveryCase` runs them all.

## Store, discovery and edit log

- `ChecklistStore` (`ChecklistStore.swift`): `index(root:)` scans the vault with `LibraryScanner.scan(showClaudeFiles: true)` and reads only the first 4096 bytes of each `.md` to test `Checklist.isChecklist`; checklists are then read in full and parsed (`ChecklistEntry`: url, vault-relative `relPath`, checklist, mtime), newest first. `apply(op, at:)` re-reads the file, applies the op and writes atomically only when the text changed; a throw (`notFound`, or `ChecklistStoreError.notUTF8` for a file that is not valid UTF-8) leaves bytes and mtime untouched; `index` skips non-UTF-8 files so user text is never replaced by U+FFFD. `create(title:root:)` writes `checklists/<slug>.md`, adding `-2`, `-3` on a clash. `edit(at:_:)` is the same write path for any text change (`apply` uses it), so a multi-line paste lands in one write or not at all.
- Edit log: table `checklist_edits` in the Slack tasks SQLite database (`SlackTaskStore.checklistEditsDDL`, `CREATE TABLE IF NOT EXISTS` on every open after `upgrade()`, no `user_version` change). The MCP server writes it; the app only reads (`checklistEdits(vault:path:since:)`, oldest first, rows strictly after `since`).

| column | meaning |
| --- | --- |
| `id` | autoincrement |
| `vault` | vault UUID string |
| `path` | vault-relative file path |
| `section` | section title, NULL for the implicit group |
| `item` | item text, NULL for section ops |
| `old_text` | previous text on renames (section title when `item` is NULL) |
| `action` | `added`, `checked`, `unchecked`, `renamed`, `moved`, `deleted` |
| `author` | `claude` for MCP writes; other authors are ignored by marks |
| `time` | ISO 8601 UTC, fractional seconds (JS `toISOString()`); rows without fractions also parse |

## Marks

Rename rows (the MCP server writes them this way): a section rename has `section` = NEW title, `item` NULL, `old_text` = OLD title; an item rename has `section`, `item` = NEW text, `old_text` = OLD text.

`ChecklistMarks.compute(rows, checklist:, now:)` reads only `author == "claude"` rows. `added`/`unchecked` set a "new" mark on the item; `checked` clears it and adds the item to Claude's ticked set; `unchecked` removes it from that set. An item `renamed` carries its mark and ticked state to the new text; a section `renamed` carries all marks and ticked items of that section. Marks for items no longer in the checklist are dropped; `claudeChecks[section or ""]` counts ticked items that still exist and are still checked, so a later user untick, rename-away or delete stops counting. `newPerSection` counts marks per section. `summary` reads like "Claude ticked 2 and added 1, 12m ago" (parts in order ticked, added, unticked, renamed, moved, deleted, counted from log rows; latest row time; English `en_US` formatter). The `since` cut-off is applied by the caller through `checklistEdits`, not by `compute`.
- MCP port: `mcp/src/checklists.ts` re-implements parse and edit in TypeScript and runs the same fixtures (`*.md`/`*.json` and `edits.json`) in `mcp/test/checklists.test.ts`, so Swift and MCP edits give identical text and error messages.
- MCP tools (`mcp/src/checklisttools.ts`, see `mcp.md`) write the log: `vault` = `Vault.id`, `path` vault-relative with `/`. Rows: `set_checked` checked/unchecked (skipped when the item already has that state, as is any op that leaves the text unchanged); `add_item` added (`item` = flattened text); `add_section` added, `delete_section` deleted, `move_section` moved (`item` NULL); `rename_item`/`rename_section` follow the rename convention above; `rename_checklist` renamed with `section` and `item` NULL and `old_text` the old title; `create_checklist` added with `section` and `item` NULL. The row is inserted before the file is written so the app's file watcher finds it.

## Page

`App/Checklists/`: `ChecklistsView` (page shell, left list, new checklist row), `ChecklistDetailView` (one checklist and its editing), `ChecklistRows` (item row, checkbox, inline edit row, add row, ⋯ menu), `ChecklistsModel` (data). The rail's Checklists icon (`list.bullet.rectangle`, under Slack tasks) calls `AppModel.openChecklists()`, which sets `showChecklists` and refreshes once; every other page switch clears it. `AppModel.checklists` is one `ChecklistsModel` per window; the folder watcher (`folderChanged`) re-indexes it while the page shows. Indexing (`ChecklistStore.index`) runs off the main thread; a newer refresh wins. One refresh per event: page open refreshes, the watcher refreshes, and an edit only patches `entries` from the checklist `ChecklistStore.edit` returns (no extra scan).

- Layout (frames 27, 28): "Checklists" title with "+ New checklist" on the right, then a 300 pt left list and the detail, both rounded `columnBackground` panes. Left list: "<vault> · N checklists", one row per active checklist (title, done/total, 3 pt progress bar in `segmentText` on `cardBorderHover`; selected row `chipFill`, hover `hoverRow`), newest first, then a "Done N" fold (in memory, starts folded) holding fully checked checklists; un-ticking one moves it back. The selection is kept across refreshes; when it is gone the newest active checklist is shown.
- New checklist: the button (or ⌘N, a view shortcut while the page shows) puts an inline title row at the top of the list, "⏎ create · esc cancel". ⏎ calls `ChecklistStore.create`, selects the file and opens it with one empty item row focused (`ChecklistsModel.startDraft`); an empty title cancels.
- Detail: title, "N of M done", ⋯ (Rename → inline title field, `renameTitle`; Reveal in sidebar → `AppModel.revealInSidebar`, which shows the file tree with the file's folders expanded and its folder focused; Open as file; Delete… → confirm, then the file moves to the Trash), meta "<vault> · N groups" (Claude's summary joins it in Task 8). Each `##` section has a chevron header with done/total and a ⋯ menu: Rename section, Add item, Move up, Move down (disabled at the edges), "Delete section and N items…" (confirm alert). Folding is saved in UserDefaults `checklistFolded` (`[String: [String]]`, key `<vaultID>/<relPath>`, `""` = implicit group, not persisted without an active vault). Within a section: open items, then "✓ N done · show" which expands the checked items (struck through, muted; the row then says "hide", in memory), then a faint "+ Add item" row. The checklist ends with "+ Add section" and the hint line "Space tick · ↑↓ move · ⏎ new item · Tab into section above · ⇧Tab back · ⌫ delete empty". An empty checklist shows "+ Add item" for the implicit group. Item rows show their own ⋯ on hover or selection: Rename, Add item (below), Move up, Move down, Delete… (confirm). Destructive menu entries use the Blocked red (`Theme.statusColors("Blocked").text`); the ⋯ menus are a small popover so that colour can apply.
- Selection: when a checklist is shown the cursor starts on the first visible open item, so Space works at once. Clicking a row, a section header or a done row keeps the keyboard on the list; the selected row is tinted only while the list has focus, so lost focus is visible.
- List keys (nothing being edited): Space tick, ↑↓ move across visible items, ⏎ opens an empty item row below the selection (same section), Tab moves the item to the end of the group above (`.intoAbove`), ⇧Tab to the start of the next group (`.outToNext`); the cursor follows the item. ⌫ deletes the selected item when its text is empty.
- Edit rows (outlined field): double-click an item or the title, or a menu's Rename, edits in place. ⏎ saves; on item rows it then opens the next empty row below ("⏎ next item"). Esc leaves without saving. ⌫ in an empty field deletes the item only when its stored text is empty; otherwise (a new row, or an existing item whose text was cleared) it just leaves the row and the item keeps its old text. Tab / ⇧Tab on a new empty row moves it to the group above / below; on an item being renamed it saves and moves the item. A one-line new item row starting with `# name` (or `## name`) shows "Will add section “name”" and "⏎ add section", and ⏎ adds that section after the current one (after the implicit group means end of file) with an empty row in it. "+ Add section" takes a plain name.
- Paste: text with line breaks in an item or add row is written at once with `Checklist.paste` (`ChecklistPaste.swift`): `ChecklistPaste.lines` gives one item per non-empty line, `- [ ]`/`- [x]` (also `*`, `X`) set the checked state, `## x` lines become sections and the following items go in them; a lone `# x` is item text. Items go after the row's anchor in order. In a rename row the first line renames the item and the rest follow it; in "+ Add section" the lines go after the last group (a leading `## x` starts the new section). `ChecklistPaste.sectionName` is nil for multi-line text, so a block starting with a heading is split, never one section. The whole paste is one `ChecklistStore.edit`: any error (e.g. an existing section name) leaves the file untouched and shows in `notice`. Paste is caught before the field editor: while an edit row is focused, a local key monitor (`NSEvent.addLocalMonitorForEvents`) reads ⌘V text from `NSPasteboard`; multi-line text is appended to the field and written as above, one-line text pastes normally. A newline that still reaches the field (Edit > Paste from the menu) triggers the same path; if that write fails the newline is replaced by a space so later keystrokes do not retry. The detail reads its checklist live from `ChecklistsModel.entries`, so the monitor never acts on an older parse.
- Writes: every edit goes through `ChecklistsModel.edit`/`apply` → `ChecklistStore.edit` (re-reads the file, finds items by `ItemRef` from `ChecklistSection.ref(_:)`: trimmed text plus occurrence among same-text items). A thrown error leaves the file untouched and shows in the window's `notice` banner.
- Read-only: when the editor has this file open with unsaved edits, the detail shows "Unsaved changes in the editor. Save to edit here."; boxes, keys, add rows and edit menus are off (Reveal, Open as file and Delete stay).
- No vault: "Open a vault to keep checklists." No checklists: one line on the file format (placeholder until the empty state is mocked); "+ New checklist" still works.
- Not yet: Claude marks (Task 8; `ChecklistsModel.marks` is reserved).
- Colours are existing `Theme` tokens; no new ones. Mockup checkbox stroke `#7A7A84` and item text `#E4E4E8` map to `iconMuted` and `strongText`; edit row outline `outlineStroke`.
