# Checklists design

Date: 2026-11-22. Mockups: `~/personal/figcraft/sequence.figcraft` frames 27 (page) and 28 (adding checklist, item, section).

## Intent

The user keeps work plans and long learning lists as checklists in a separate tool (tickboard, `~/personal/tickboard-mcp`, MCP `checklist`). They want one place: Sequence. Checklists become a vault-owned entity next to Slack tasks, edited by the user in the app and by Claude through Sequence's own MCP server. Tickboard is retired after the move.

Success: the user opens Sequence, clicks Checklists, sees each checklist of the open vault with its progress, ticks and adds items without the mouse, and sees at a glance what Claude changed since they last looked.

## Goals

- A Checklists page with its own rail icon (option C, chosen over a Tasks tab and over sections on the All board).
- Checklists are markdown files inside the vault ("the vault is the parent"), readable and editable as plain files.
- Add checklist, section and item directly on the page, keyboard first.
- MCP tools so Claude can read and edit checklists, replacing `mcp__checklist__*`.
- Changes Claude made since the user last opened a checklist are visible per item.

## Non-goals

- Sections inside sections (tickboard allowed any depth; one level covers the user's real lists).
- Due dates, assignees, reminders, sharing, sync to other devices beyond what the vault folder already gets.
- Linking checklists to Slack tasks or to "Mine" tasks (Mine is phase 8 of the tasks redesign, not built). The "Linked to #N" chip was dropped from the mockup for this reason.
- Building a tickboard importer into the app.

## Anti-goals

- The app rewriting lines it did not change, or losing user text that is not part of a checklist.
- Done items or Claude's ticks shouting louder than the next open item (PRODUCT.md principles 1 and 2).
- Silent overwrite when the file changed on disk (user's editor, Claude, git) between read and write.

## Constraints

- PRODUCT.md: calm; orange accent only for "needs attention"; status never by colour alone; all colours from `Theme.swift`.
- CLAUDE.md: logic in `StudioCore` with tests first; views untested; plain stacks, custom rows, no `List`/`NavigationSplitView`; update `docs/features/` and CLAUDE.md with each change; version bump per commit type.
- `mcp/` commits every write to the vault's git repo and refuses vaults that are not git repos (see `docs/features/mcp.md`).

## Approaches considered

Placement (mockups 25, 26, 27; 25 and 26 deleted after the choice):
- A. Checklists tab inside Tasks: keeps to-dos on one page, but the tab row was already full.
- B. Checklists as sections on the All board: everything at once, but one open checklist crowded the board and a 154-item list would bury it.
- **C. Own page with a rail icon (chosen):** most room for long lists, split from the task board.

Storage:
- **Markdown file in the vault (chosen):** the vault truly owns it, plain text, git and search work, Claude edits it like any vault file. Cost: concurrent edits need a re-read before write.
- Table in Sequence's SQLite (like `slack-tasks.db`) with a vault column: instant and conflict-free, but outside the vault folder and not a file.

## Design

### File format

```markdown
---
checklist: true
---
# auto deposit cron (ANN-4879)

Free text here is kept and never touched.

## per vendor, each tick
- [x] get live balance via GetBalance; skip dummy balance (empty category)
- [ ] call top-up (option A or B)

## still open
- [ ] top-up call: option A or B
```

- A checklist is any `.md` file in the open vault whose front matter has `checklist: true`. Discovery reuses the Slack-notes approach (scan `.md` files, first 4 KB for front matter), off the main thread.
- First `# ` heading is the title (file name stem when missing). `## ` headings are sections. `- [ ] ` / `- [x] ` (also `* `, `X`) lines are items, belonging to the nearest section above, or to an implicit untitled section when above any `##`.
- Indented checkbox lines (`  - [ ] x`) count as items of the same section, shown flat; their indentation is kept on write (my call). Tickboard's trees are only project → checklist → item, so nothing is lost in the move.
- Every other line is preserved byte for byte. Item text is a single line; continuation lines are kept but not shown.
- Progress = checked items / all items, per section and per checklist. A checklist with all items checked counts as done.
- New checklists are created at `<vault>/checklists/<slug>.md` (my call); the user may move them anywhere.

### Editing model

- `StudioCore` gets a `Checklist` parser (file text → title, sections, items with their line numbers) and an edit function per operation that returns new file text changing only the affected lines: toggle, add item (after an item or at section end), add section (at checklist end or after a section), rename item/section, move item (up/down, into the section above with Tab, back out with Shift-Tab), move section up/down, delete item, delete section with its items.
- Write = read the file again, check it still matches what was parsed (content hash); if not, re-parse, re-locate the target by section title + item text, apply, write. If the target is gone, show a notice and refresh; never write blind.
- The page watches open checklist files (existing watcher) and refreshes on change.
- Page edits go straight to disk, not through `DocumentSession`. When the same file is open in the editor with unsaved changes, the checklist detail is read-only with the notice "Unsaved changes in the editor. Save to edit here." (my call). The editor's existing reload-on-change covers the saved case.

### Page (frames 27, 28)

- Rail: new Checklists icon under Tasks (boxes-with-lines glyph), tooltip "Checklists". Its own page key in `AppModel` like Tasks.
- Header: "Checklists" title, "+ New checklist" button (⌘N while the page is shown).
- Left list (300 pt): "<vault> · N checklists" line; one row per active checklist (title, done/total, neutral progress bar), selected row tinted; a folded "Done N" section at the bottom holding fully checked checklists, restorable by un-ticking. Order: most recently modified first (my call).
- Detail: title, "N of M done", ⋯ (Rename, Reveal in sidebar, Open as file, Delete…); meta line "<vault> · N groups · <last change summary>".
- Sections fold (chevron); folded state per checklist in UserDefaults. Within a section, open items first, then a "✓ N done · show" row that expands the checked items (struck through, muted).
- Each open section ends with a faint "+ Add item" row; the checklist ends with "+ Add section". Typing `# name` at the start of an add row turns it into a section ("Will add section “name”" chip, "⏎ add section").
- Section header ⋯ menu: Rename section, Add item, Move up, Move down, Delete section and N items… (confirm alert; red text from the Blocked colour).
- New checklist: inline title row at the top of the left list, "⏎ create · esc cancel"; creates the file and opens it with one empty item row focused.
- Keyboard: Space tick, ↑↓ move selection, ⏎ new item below (same section), Tab into the section above, Shift-Tab back, Esc leave edit, ⌫ on an empty item deletes it. Hint line at the end of the detail.
- Paste several lines into an item or add row: one item per non-empty line; `- [ ]`/`- [x]` prefixes respected; `## x` lines become sections.
- Empty states (to mock later): no checklists in vault (dashed box, "+ New checklist", one line on the file format); empty checklist (one focused item row).
- No vault open: the page shows "Open a vault to keep checklists."

### Claude's changes

- Edit log (my call): the MCP checklist tools append a row per change to a `checklist_edits` table in the existing Sequence SQLite database (`slack-tasks.db`): vault, file path relative to vault, section, item text, old text (renames only), action (added, checked, unchecked, renamed, moved, deleted), author `claude`, time.
- Marks follow renames: when showing marks the app walks the log in order and carries an earlier mark from old text to new text (my call). Moved and deleted appear only in the meta line summary, not on items.
- Seen marker: the app stores per checklist file the time the user last opened it (UserDefaults, like `slackNoteSeenReplies`).
- Display: items Claude added or un-checked since last seen get an orange "new · Claude <ago>" chip; Claude's checks since last seen are counted in a neutral "N by Claude" chip on the done row; a folded section with any such change shows an orange "N new" chip; the meta line summarises ("Claude ticked 2 and added 1, 12 min ago"). The seen time moves forward only when the user leaves the checklist (selects another checklist, leaves the page, closes the window or quits), never on refresh. While a checklist is shown, new Claude edits appear live: the page re-reads `checklist_edits` on every file change of that checklist (the MCP writes the log row before the file, so the watcher event finds it). Marks stay until the user leaves.
- Changes not in the log (user's editor, git pull) are not attributed; the page just shows the new content.

### MCP tools (`mcp/`, `sequence-vaults`)

`list_checklists(vault?)`, `get_checklist(vault, path)`, `create_checklist(vault, title, sections?)`, `add_section`, `add_item(section, text, after?)`, `set_checked(item, checked)`, `rename_item`, `rename_section`, `move_item`, `delete_item`, `delete_section`. Items are addressed by section title + item text (plus index when duplicated). The TypeScript side implements the same parse/edit rules as `StudioCore`; shared fixture files in a test folder keep both in step (like the DDL equality check for Slack tables). Each tool writes the file, follows the existing git-commit-per-write rule, and appends to `checklist_edits`.

### Migration from tickboard

One-time, done with Claude, not shipped: read the two tickboard trees (`list_tree`), write `auto deposit cron (ANN-4879)` and `Backend roadmap (roadmap.sh)` into the `amartha-dock` vault as checklist files (tickboard's second level becomes `##` sections), compare counts (18 and 154 items), then remove the `checklist` MCP server from `~/.claude.json`.

## Left to the builder

- Exact Swift/TS type names and file layout inside `StudioCore`, `App/Checklists/`, `mcp/src/checklists.ts`.
- Whether the edit log lives in `slack-tasks.db` as a new table (schema bump with migration) or a sibling database; keep both readers in sync either way.
- Light theme values for frames 27/28 (derive from the existing light palette in `Theme.swift`).
- Debounce for the git commit per MCP write if a burst of ticks makes history noisy (raise with the user before changing the rule).
