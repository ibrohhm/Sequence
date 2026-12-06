# Sidebar Bookmarks Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Pin files per vault in a "Bookmarks" sidebar section above Recent.

**Architecture:** `Bookmarks` (StudioCore) is a value type holding ordered paths with toggle, remap and remove. `AppModel` keeps one per vault, loads it with the vault, saves to UserDefaults `bookmarks`, and remaps it in `rename`/`move`/`delete`. `SidebarView` shows the section and the context-menu item.

**Tech Stack:** Swift, SwiftUI, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-06-bookmarks-design.md`

## Global Constraints

- Menu copy: "Add Bookmark" / "Remove Bookmark", files only. Section label "Bookmarks".
- UserDefaults key `bookmarks`: `[vault root path: [file path]]`, standardized paths.
- Order = order bookmarked; no cap; open file still shown; bookmarked files excluded from Recent.
- `./test.sh` before commit; `VERSION` 1.64.0 → 1.65.0; update `docs/features/sidebar.md`.

## Review Focus

- Renaming a parent folder of a bookmarked file keeps the bookmark. → Task 1 `remapFollowsFolderRename`.
- Deleting a folder drops every bookmark inside it. → Task 1 `removeDropsFilesUnderFolder`.
- A file deleted or moved outside the app does not show a dead row. → Task 1 `shownSkipsMissingFiles`.
- Switching vault shows that vault's bookmarks only. → Task 2 loads on open root (manual check).
- Toggling twice returns to not bookmarked, no duplicates. → Task 1 `toggleAddsOnceAndRemoves`.

---

### Task 1: `Bookmarks`

**Files:** Create `Sources/StudioCore/Bookmarks.swift`; Test `Tests/StudioCoreTests/BookmarksTests.swift`

**Interfaces — Produces:**
- `public struct Bookmarks: Equatable { public private(set) var paths: [String]; init(paths: [String] = []) }`
- `func contains(_ path: String) -> Bool`
- `mutating func toggle(_ path: String)` — append if absent, else remove.
- `mutating func remap(from old: String, to new: String)` — exact match or `old + "/"` prefix rewritten (use `LibraryOperations.relocated`).
- `mutating func remove(under path: String)` — drop exact match and anything under `path + "/"`.
- `func shown(among existing: Set<String>) -> [String]`

- [ ] Tests: `toggleAddsOnceAndRemoves` (toggle a, b, a → `["/v/b.md"]`; toggle a again → `["/v/b.md", "/v/a.md"]`); `remapFollowsFileRename`; `remapFollowsFolderRename` (`/v/d/a.md` with `/v/d`→`/v/e` → `/v/e/a.md`, `/v/dx/b.md` untouched); `removeDropsFilesUnderFolder` (same prefix trap `/v/dx`); `shownSkipsMissingFiles`.
- [ ] `./test.sh` → fails (no type). Implement. → passes.

### Task 2: App wiring, sidebar, docs

**Files:** Modify `App/Model/AppModel.swift` (stored `@Published var bookmarks = Bookmarks()`), `App/Model/AppModel+Vaults.swift` (load in open root next to `recent`; `savedBookmarks`, `toggleBookmark(_ url: URL)`, `saveBookmarks()`), `App/Model/AppModel+Files.swift` (`rename`/`move` remap, `delete` remove, then save), `App/Sidebar/SidebarView.swift`, `docs/features/sidebar.md`, `VERSION`.

- [ ] Sidebar: when query empty, "Bookmarks" section (same `TreeRow` + `menu(for:)`, 14pt gap after) before Recent; `recentFiles` also excludes bookmarked paths; menu for files: `Button(model.bookmarks.contains(path) ? "Remove Bookmark" : "Add Bookmark")` above "Copy Name".
- [ ] Docs + VERSION 1.65.0; `./test.sh`; quit, `./build-app.sh`, open. UI unverified.
