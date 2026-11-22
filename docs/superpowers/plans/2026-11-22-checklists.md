# Checklists Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Checklists page (own rail icon) that lists and edits checklist markdown files in the open vault, keyboard first, with MCP tools for Claude and per-item marks for Claude's changes since the user last looked.

**Architecture:** `StudioCore` parses checklist files and applies each edit as a pure text → text function that touches only the affected lines; the same rules are ported to `mcp/src/checklists.ts` and both are pinned by shared fixtures. Every edit (app or MCP) re-reads the file and locates its target by section title + item text + occurrence, so a stale view never writes blind. Claude's edits are logged in a new `checklist_edits` table in `slack-tasks.db`; the app folds that log into marks.

**Tech Stack:** Swift / SwiftUI (CLT only, `./test.sh`), TypeScript MCP (`node --test`, `node:sqlite`).

**Spec:** `docs/superpowers/specs/2026-11-22-checklists-design.md`

## Global Constraints

- Branch `feat/checklists` from `main`. Logic in `StudioCore`, test first. Views not unit tested; UI unverified (say so).
- `./test.sh` (and `cd mcp && npm test` for MCP tasks) before every commit. Stage by name. No `Co-Authored-By`.
- VERSION starts 1.50.1. Each `feat` commit bumps minor: Task 1 → 1.51.0, Task 2 → 1.52.0, … Task 8 → 1.58.0.
- A checklist = `.md` file with front matter `checklist: true` (read with `SlackNote.frontMatter`, first 4096 bytes). New files at `<vault>/checklists/<slug>.md`, slug rule same as `SlackNote` (lowercase a–z/0–9 runs joined by `-`, ≤50 chars, fallback `checklist`).
- Item line regex: `^(\s*)([-*]) \[( |x|X)\] (.*)$`. Section: `^## (.+)$`. Title: first `^# (.+)$`. Lines inside ``` fences and inside front matter are never items/sections.
- Every non-target line is preserved byte for byte, including line endings (`\n` or `\r\n`, detected from the file) and missing trailing newline.
- Item continuation = following non-blank lines indented deeper than the item that are not item lines; they move and delete with their item.
- Colours only from `Theme.swift`; orange only for Claude "new" marks; done/struck items muted.
- UserDefaults: `checklistSeen` `[String: Double]` (time since 1970), `checklistFolded` `[String: [String]]` (section titles, `""` = implicit section). Both keyed `<vaultID>/<relPath>`.
- Copy: "Checklists", "+ New checklist", "<vault> · N checklists", "Done N", "N of M done", "<vault> · N groups · <summary>", "✓ N done · show", "+ Add item", "+ Add section", "Will add section “name”", "⏎ add section", "⏎ create · esc cancel", "Unsaved changes in the editor. Save to edit here.", "Open a vault to keep checklists.", "new · Claude <ago>", "N by Claude", "N new", "Delete section and N items…", "Space tick · ↑↓ move · ⏎ new item · Tab into section above · ⇧Tab back · ⌫ delete empty".

## Review Focus

1. Checkbox lines inside a ``` code block are not items and are never rewritten. Pinned by Task 1 fixture `fenced-code`.
2. Two items with the same text in one section: ticking the second ticks only the second. Pinned by Task 2 case `toggle-duplicate-second`.
3. File changed on disk so the target is gone (Claude renamed the item) → error, file untouched. Pinned by Task 3 test `missingTargetLeavesFileUntouched`.
4. CRLF file and file without trailing newline: adding an item keeps the file's ending style. Pinned by Task 2 cases `add-item-crlf`, `add-item-no-trailing-newline`.
5. Rename or add with a newline in the text (paste) never splits into a broken line: `addItem`/`renameItem` text is trimmed and inner newlines become spaces (multi-line paste is split by the view before calling). Pinned by Task 2 case `rename-flattens-newlines`.

---

### Task 1: Checklist parser + shared fixtures

**Files:** Create `Sources/StudioCore/Checklist.swift`, `Tests/StudioCoreTests/ChecklistTests.swift`, `Tests/Fixtures/checklists/*.md` with sibling `*.json` (expected parse).

**Interfaces:**
- Produces:
  - `public struct ChecklistItem: Equatable, Sendable { text: String; checked: Bool; line: Int /* 0-based */ }`
  - `public struct ChecklistSection: Equatable, Sendable { title: String? /* nil = implicit */; line: Int?; items: [ChecklistItem]; done: Int; total: Int }`
  - `public struct Checklist: Equatable, Sendable { title: String; sections: [ChecklistSection]; done: Int; total: Int; isDone: Bool /* total > 0 && done == total */ }`
  - `static func isChecklist(_ text: String) -> Bool` (front matter `checklist` == `true`).
  - `static func parse(_ text: String, fileStem: String) -> Checklist`. Implicit section is included only when it has items.
  - `static func slug(_ title: String) -> String`.
- Fixture JSON shape (used by Task 5 too): `{"title": "...", "sections": [{"title": null|"...", "items": [{"text": "...", "checked": bool, "line": n}]}]}`.

- [ ] **Step 1: Fixtures**: `basic` (spec example), `implicit-section`, `no-title` (title = stem), `indented-and-star` (`  * [X] a` is an item of the same section), `fenced-code`, `continuation`, `crlf`, `not-checklist` (no front matter; `isChecklist` false).
- [ ] **Step 2: Failing tests**: `parsesEveryFixture` (loops the folder via `#filePath`), `progressCountsPerSectionAndTotal`, `allCheckedIsDone`, `emptyChecklistIsNotDone`, `isChecklistNeedsTrue` (`checklist: false` → false), `slugFallsBack`.
- [ ] **Step 3: RED** `./test.sh`: compile errors for `Checklist`.
- [ ] **Step 4: Implement.**
- [ ] **Step 5: GREEN** `./test.sh`.
- [ ] **Step 6: Commit** VERSION 1.51.0, `feat(checklists): parse checklist files`.

### Task 2: Edit operations + shared edit cases

**Files:** Create `Sources/StudioCore/ChecklistEdit.swift`, `Tests/StudioCoreTests/ChecklistEditTests.swift`, `Tests/Fixtures/checklists/edits.json`.

**Interfaces:**
- Consumes Task 1.
- Produces:
  - `public struct ItemRef: Codable, Equatable, Sendable { section: String?; item: String; occurrence: Int /* 0 = first with that text in section */ }`
  - `public enum MoveDirection: String, Codable { case up, down, intoAbove, outToNext }` (`intoAbove` = to end of previous section; `outToNext` = to start of next section; up/down never cross sections, no-op at edges).
  - `public enum ChecklistOp: Codable, Equatable, Sendable` with JSON tag `op`: `setChecked(ItemRef, Bool)`, `addItem(section: String?, text: String, after: ItemRef?)` (nil after = section end, right after heading when empty), `addSection(title: String, after: String??)` (nil = end of file), `renameItem(ItemRef, to: String)`, `renameSection(String, to: String)`, `renameTitle(String)` (replaces the first `# ` line, or inserts one after front matter), `moveItem(ItemRef, MoveDirection)`, `moveSection(String, MoveDirection)`, `deleteItem(ItemRef)`, `deleteSection(String)` (removes heading, its items and their continuations; keeps other lines).
  - `public enum ChecklistError: Error, Equatable { case notFound(String), sectionExists(String) }`
  - `extension Checklist { static func apply(_ op: ChecklistOp, to text: String) throws -> String }`
  - `static func create(title: String, sections: [String]) -> String` → `---\nchecklist: true\n---\n# <title>\n\n` plus `## s\n\n` per section.
- `edits.json`: `[{"name", "input", "op", "expected"}]` or `"error"` instead of `expected`.

- [ ] **Step 1: Cases** (at least): `toggle-on`, `toggle-off`, `toggle-duplicate-second`, `add-item-after`, `add-item-section-end`, `add-item-empty-section`, `add-item-crlf`, `add-item-no-trailing-newline`, `add-section-end`, `add-section-after`, `add-section-exists` (error), `rename-item`, `rename-flattens-newlines`, `rename-section`, `rename-title`, `rename-title-missing-inserts`, `move-up`, `move-up-at-top-noop`, `move-into-above`, `move-out-to-next`, `move-section-down`, `delete-item-with-continuation`, `delete-section-keeps-free-text`, `toggle-missing` (error), `star-and-indent-kept` (toggle keeps `  * [x]`).
- [ ] **Step 2: Failing tests**: `appliesEveryCase` (decodes `edits.json`), `createMakesParsableChecklist`, `untouchedLinesIdentical` (diff of a toggle changes exactly one line).
- [ ] **Step 3: RED**, **Step 4: Implement**, **Step 5: GREEN** `./test.sh`.
- [ ] **Step 6: Commit** VERSION 1.52.0, `feat(checklists): edit checklist text`.

### Task 3: File store, discovery, edit log, marks

**Files:** Create `Sources/StudioCore/ChecklistStore.swift`, `Sources/StudioCore/ChecklistMarks.swift`, tests `ChecklistStoreTests.swift`, `ChecklistMarksTests.swift`. Modify `Sources/StudioCore/SlackTaskStore.swift` (add table + read/append), `Tests/StudioCoreTests/SlackTaskStoreTests.swift`.

**Interfaces:**
- Consumes Tasks 1–2.
- Produces:
  - `public struct ChecklistEntry: Equatable, Sendable { url: URL; relPath: String; checklist: Checklist; modified: Date }`
  - `enum ChecklistStore { static func index(root: URL) -> [ChecklistEntry] }` (via `LibraryScanner.scan(root, showClaudeFiles: true)`, newest first) ; `static func apply(_ op: ChecklistOp, at url: URL) throws -> Checklist` (re-reads, applies, writes atomically only if text changed, returns new parse; throws untouched on `notFound`); `static func create(title: String, root: URL) throws -> URL` (`checklists/<slug>.md`, `-2`, `-3` suffix on clash).
  - `SlackTaskStore.checklistEditsDDL` (static let, exact text below), created with `IF NOT EXISTS` on every open after `upgrade()` (no `user_version` bump).
    ```sql
    CREATE TABLE IF NOT EXISTS checklist_edits (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        vault TEXT NOT NULL,
        path TEXT NOT NULL,
        section TEXT,
        item TEXT,
        old_text TEXT,
        action TEXT NOT NULL,
        author TEXT NOT NULL,
        time TEXT NOT NULL
    )
    ```
    `vault` = vault UUID string; `path` vault-relative; `item` NULL for section ops; `action` ∈ added, checked, unchecked, renamed, moved, deleted; `time` ISO 8601 UTC with fractional seconds.
  - `public struct ChecklistEditRow: Equatable, Sendable { section: String?; item: String?; oldText: String?; action: String; author: String; time: Date }`; `SlackTaskStore.checklistEdits(vault: String, path: String, since: Date) throws -> [ChecklistEditRow]` (ordered by id); `appendChecklistEdit(vault:path:row:)` (tests only use it; MCP is the real writer).
  - `public struct ChecklistMarks: Equatable { newItems: [ItemKey: Date]; claudeChecks: [String: Int] /* section title or "" */; newPerSection: [String: Int]; summary: String? }` with `ItemKey { section: String?; text: String }`; `static func compute(_ rows: [ChecklistEditRow], checklist: Checklist, now: Date) -> ChecklistMarks`. Only `author == "claude"`. Added/unchecked → new mark; checked → count (and clears a new mark from unchecked); renamed (item) carries a mark old → new text; renamed (section, item nil) carries all marks of that section; marks for items no longer in `checklist` dropped. Summary like "Claude ticked 2 and added 1, 12 min ago" (parts in order ticked, added, unticked, renamed, moved, deleted; time = latest row, `RelativeDateTimeFormatter` abbreviated style is fine).

- [ ] **Step 1: Failing tests**: `indexFindsOnlyChecklistsNewestFirst`, `indexSkipsHiddenFolders`, `applyWritesOnlyChangedLine`, `missingTargetLeavesFileUntouched` (file bytes and mtime unchanged), `applyFindsItemAfterExternalEdit` (other line changed on disk between index and apply), `createAvoidsClash`, `editsTableCreatedOnOldDatabase` (v6 file), `editsFilteredBySinceAndPath`, marks: `addedIsNew`, `checkedCountsNotNew`, `renameCarriesMark`, `sectionRenameCarriesMarks`, `userEditsIgnored`, `summaryText`.
- [ ] **Step 2: RED**, **Step 3: Implement**, **Step 4: GREEN** `./test.sh`.
- [ ] **Step 5: Commit** VERSION 1.53.0, `feat(checklists): store checklists and read claude edits`.

### Task 4: MCP parser/edits + edit log

**Files:** Create `mcp/src/checklists.ts`, `mcp/test/checklists.test.ts`. Modify `mcp/src/slackdb.ts` (export `CHECKLIST_EDITS_DDL`, run it in `openDb`), `mcp/test/slackdb.test.ts`.

**Interfaces:**
- Produces: `parseChecklist(text, fileStem)`, `isChecklist(text)`, `applyOp(op, text): string` (throws `VaultError` with the same messages as the Swift `notFound`/`sectionExists`), `createChecklistText(title, sections)`; op objects use the exact `edits.json` JSON shape.
- `CHECKLIST_EDITS_DDL` must equal `SlackTaskStore.checklistEditsDDL` text.

- [ ] **Step 1: Failing tests**: `parses every Swift fixture` (reads `../Tests/Fixtures/checklists`), `applies every edits.json case`, `checklist_edits DDL matches Swift` (regex on `static let checklistEditsDDL = """…"""`), `openDb creates checklist_edits on a v6 database`.
- [ ] **Step 2: RED** `cd mcp && npm test`. **Step 3: Implement.** **Step 4: GREEN** `npm test` and `./test.sh`.
- [ ] **Step 5: Commit** VERSION 1.54.0, `feat(mcp): parse and edit checklists`.

### Task 5: MCP checklist tools

**Files:** Create `mcp/src/checklisttools.ts` (or extend `checklists.ts` if small), `mcp/test/checklisttools.test.ts`. Modify `mcp/src/server.ts`, `docs/features/mcp.md`, `mcp/skills/` only if the skill lists tools.

**Interfaces:**
- Tools (all take optional `vault`): `list_checklists` → `[{path, title, done, total}]`; `get_checklist(path)` → parse; `create_checklist(title, sections?)`; `add_section(path, title, after?)`; `add_item(path, section?, text, after?, occurrence?)`; `set_checked(path, section?, item, checked, occurrence?)`; `rename_item(path, section?, item, to, occurrence?)`; `rename_section(path, section, to)`; `move_item(path, section?, item, direction, occurrence?)`; `move_section(path, section, direction)`; `rename_checklist(path, title)`; `delete_item(...)`; `delete_section(path, section)`.
- Each write: `requireRepo` → `withVaultLock` → re-read → `applyOp` → insert `checklist_edits` row (author `claude`) → write file → `commitFile` with `mcp: <verb> <rel>`. Log row before file (spec: watcher must find it). If `applyOp` throws, no row, no write. `set_checked` that changes nothing logs nothing.

- [ ] **Step 1: Failing tests** (temp git vault, temp DB via env): `set_checked writes file, logs row, commits`, `missing item errors without log or write`, `create_checklist puts file under checklists/`, `list_checklists ignores non-checklist md`, `rename_item logs old_text`.
- [ ] **Step 2: RED**, **Step 3: Implement**, **Step 4: GREEN** `npm test`.
- [ ] **Step 5: Commit** VERSION 1.55.0, `feat(mcp): checklist tools`.

### Task 6: Checklists page (read + tick)

**Files:** Create `App/Checklists/ChecklistsModel.swift`, `App/Checklists/ChecklistsView.swift`, `App/Checklists/ChecklistDetailView.swift`, `docs/features/checklists.md`. Modify `App/Model/AppModel.swift` (`@Published var showChecklists`, `openChecklists()`, reset in every place that clears `showTasks`/`showFlows`/`showHome`), `App/Shell/ChromeButtons.swift` (rail icon under Slack tasks, symbol `list.bullet.rectangle`, help "Checklists"; Files button `selected` check includes it), `App/Shell/RootView.swift`, `App/Theme.swift` (any new colours, both palettes, from frames 27/28), CLAUDE.md (layout + feature doc list).

**Interfaces:**
- `ChecklistsModel: ObservableObject` — `entries: [ChecklistEntry]`, `selected: String?` (relPath), `marks: ChecklistMarks`, `refresh(root:)` off main thread, `apply(_ op:)` via `ChecklistStore.apply` (on `notFound`: set `model.notice`, refresh). Refresh on the existing `AppModel` watcher callback.
- Layout per spec "Page": header, 300 pt left list with folded "Done N", detail with title / "N of M done" / meta / sections (chevron fold persisted in `checklistFolded`) / open items then "✓ N done · show" row. Space or click on box ticks. No vault → "Open a vault to keep checklists." If `AppModel` has the same file open with unsaved changes → read-only with the notice copy.

- [ ] **Step 1: Implement.** **Step 2:** `./test.sh` green, `./build-app.sh`, relaunch per CLAUDE.md. **Step 3: Commit** VERSION 1.56.0, `feat(checklists): checklists page`. Report UI unverified.

### Task 7: Keyboard editing

**Files:** Modify `App/Checklists/*`, `docs/features/checklists.md`.

**Interfaces:** Uses `ChecklistOp` only. Adds: "+ Add item" / "+ Add section" rows (`# name` prefix → section chip), inline rename (double-click or ⏎ on selection), item/section ⋯ menus (Rename, Add item, Move up/down, Delete… with confirm alert, red from Blocked colour), detail ⋯ (Rename via `renameTitle`, Reveal in sidebar, Open as file, Delete… moves file to Trash), "+ New checklist" inline row + ⌘N while page shown, keys per spec, paste splitting (one item per non-empty line, `- [ ]`/`- [x]` respected, `## x` → section), hint line.

- [ ] **Step 1: Implement.** **Step 2:** tests green, build, relaunch. **Step 3: Commit** VERSION 1.57.0, `feat(checklists): edit checklists from the page`.

### Task 8: Claude marks

**Files:** Modify `App/Checklists/*`, `docs/features/checklists.md`.

**Interfaces:** On select: read `checklistSeen[key]` (default distant past), `SlackTaskStore.checklistEdits(vault:path:since:)`, `ChecklistMarks.compute`. Re-read on every watcher event for the shown file. Save seen = now only when leaving (select other, leave page, window close, quit — `NSApplication.willTerminateNotification`). Chips per spec "Display".

- [ ] **Step 1: Implement.** **Step 2:** tests, build, relaunch. **Step 3: Commit** VERSION 1.58.0, `feat(checklists): show claude's changes`.

### Task 9: Tickboard migration (with the user, not shipped)

- [ ] Rebuild app so MCP tools exist; `list_tree` on tickboard; `create_checklist` + `add_item` into `amartha-dock` for `auto deposit cron (ANN-4879)` and `Backend roadmap (roadmap.sh)`; compare counts (18 and 154). Ask the user before removing the `checklist` server from `~/.claude.json`.
