# Slack Notes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Clicking a Slack task opens or creates the user's own markdown note for that thread in the open vault, and a "From Slack" bar above the note shows thread facts and new replies since the note was last opened.

**Architecture:** `SlackNote` in `StudioCore` handles front matter, naming, contents, the vault index and the new-replies rule; it is tested. `SlackTasksModel` holds the index for the open vault. `AppModel.openSlackNote(for:)` finds or creates the note and opens it. `SlackNoteBar` sits above the markdown view.

**Tech Stack:** Swift / SwiftUI (CLT only, `./test.sh`).

**Spec:** `docs/superpowers/specs/2026-11-22-slack-notes-design.md`

## Global Constraints

- Branch `feat/slack-notes` from `main`. Logic in `StudioCore`, test first. Views are not unit tested, and the UI is unverified.
- `./test.sh` before every commit. `VERSION` gets a minor bump per app-changing commit, starting from 1.47.1, so the first feat is 1.48.0. Stage files by name. No `Co-Authored-By`.
- No Slack DB schema change (stays v6). No Claude call.
- Front matter keys `slack`, `task`, `replies`. Folder `slack-notes`. Slug: lowercase a–z/0–9 runs joined by `-`, at most 50 characters. Title fallback "Slack thread".
- UserDefaults `slackNoteSeenReplies`: a `[String: Int]` keyed `<channelID>/<threadTS>`.
- Copy: notice "Open a vault to keep notes."; bar "From Slack", "Task #N", "N new", "since you last opened this note", "Open thread ↗"; card icon help "Has a note".

## Review Focus

1. A note renamed or moved to another folder is still found. Pinned by Task 1 test `indexFindsRenamedAndMovedNote`.
2. A link with `?thread_ts=` (a reply link) matches its thread's root. Pinned by Task 1 test `replyLinkMatchesThreadRoot`.
3. A note body that contains `---` lines lower down (markdown rules) does not break front matter parsing. Pinned by Task 1 test `frontMatterStopsAtFirstClosingFence`.
4. A title with only emoji or punctuation still gives a valid file name. Pinned by Task 1 test `slugFallsBackWhenEmpty`.
5. A task whose replies count is unknown shows no "new" chip, never a negative count. Pinned by Task 1 test `newRepliesNeverNegativeOrUnknown`.

---

### Task 1: SlackNote logic

**Files:** Create `Sources/StudioCore/SlackNote.swift` and `Tests/StudioCoreTests/SlackNoteTests.swift`.

**Interfaces:**
- Produces: `public enum SlackNote` with these members:
  - `static let folder = "slack-notes"`.
  - `static func frontMatter(_ text: String) -> [String: String]`. Reads only when the first line is `---`, up to the next `---`. It takes `key: value` lines, trimmed, and splits on the first `:`.
  - `static func key(channelID: String, threadTS: String) -> String` returns `"\(channelID)/\(threadTS)"`.
  - `static func key(forNote text: String) -> String?`. It reads front matter `slack`, applies `SlackLink.parse`, and returns `key(channelID:, threadTS: link.rootTS)`.
  - `static func key(for task: SlackTask) -> String`.
  - `static func title(for task: SlackTask) -> String`. Takes `summary`, else the first non-empty line of `snippet`, else "Slack thread"; trimmed, one line.
  - `static func fileName(title: String, number: Int?) -> String` returns `"<n>-<slug>.md"`, or `"<slug>.md"` when the number is nil. An empty slug becomes `"slack-thread"`.
  - `static func contents(for task: SlackTask) -> String`. Returns `---\nslack: <permalink>\ntask: <n>\nreplies: <r>\n---\n# <title>\n\n`, leaving out the `task` and `replies` lines when they are nil.
  - `static func baseline(seen: Int?, frontMatterReplies: String?) -> Int?`.
  - `static func newReplies(baseline: Int?, taskReplies: Int?) -> Int?`. Returns nil unless both are known; otherwise `max(0, task − baseline)`.
  - `static func index(root: URL) -> [String: URL]`. Walks every `.md` file via `LibraryScanner.scan(root, showClaudeFiles: true)`. Reads at most the first 4096 bytes of each file. When two files have the same key, the newer modification date wins.

- [ ] **Step 1: Failing tests** (temp folders; a `SlackTask` built with the memberwise or existing test helper):
  - `frontMatterReadsKeys`
  - `frontMatterStopsAtFirstClosingFence`
  - `noFrontMatterIsEmpty` (first line not `---`)
  - `replyLinkMatchesThreadRoot` (a `?thread_ts=1794536057.965929` link gives the root key)
  - `titlePrefersSummaryThenSnippetLine`
  - `fileNameSlug`: "BRI VA refund window!" with number 14 gives `14-bri-va-refund-window.md`
  - `slugCutAt50`
  - `slugFallsBackWhenEmpty`: "🔥!!" with nil number gives `slack-thread.md`
  - `contentsHasExactFrontMatter`
  - `contentsOmitsUnknownNumberAndReplies`
  - `baselinePrefersSeen`
  - `newRepliesNeverNegativeOrUnknown`
  - `indexFindsRenamedAndMovedNote`
  - `indexIgnoresHiddenFoldersAndBrokenLinks`
  - `indexPicksNewestWhenTwoClaimOneThread`
- [ ] **Step 2: RED** with `./test.sh`. Expected: compile errors for the missing `SlackNote`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: GREEN** with `./test.sh`. Expected: everything passes.
- [ ] **Step 5: Commit** with VERSION 1.48.0 and the message `feat(slack): find and name slack notes`.

### Task 2: Click a task to open its note

**Files:** Modify `App/SlackTasks/SlackTasksModel.swift` (`@Published private(set) var noteIndex: [String: URL]`, `func refreshNotes(root: URL?) async`), `App/Model/AppModel.swift` (`func openSlackNote(for task: SlackTask, index: SlackTasksModel)` or the same on an `AppModel+SlackNotes.swift` extension), `App/SlackTasks/SlackTasksView.swift` (tap on `TaskCard`, list cards and archived rows; `note.text` icon in each footer when `noteIndex[SlackNote.key(for:)] != nil`), `docs/features/slack-tasks.md`, `VERSION`.

**Interfaces:**
- Consumes everything from Task 1.
- `openSlackNote` does the following, in order:
  1. With no `rootFolder`, it sets `notice = "Open a vault to keep notes."` and returns.
  2. It rebuilds the index off the main thread (`Task.detached { SlackNote.index(root:) }`).
  3. If a note exists, it calls `select(url)`.
  4. Otherwise it creates `slack-notes/` and writes `SlackNote.contents` to `LibraryOperations.uniqueName(fileName, in: folder)`, then rescans the tree (the existing rescan call), calls `select(url)`, and sets `mode = .editPreview`.
  5. Finally it refreshes the model's `noteIndex`.
- `SlackTasksView` calls `refreshNotes(root: model.rootFolder)` in `.task` when it appears.

- [ ] **Step 1:** Add the index state and refresh to `SlackTasksModel`.
- [ ] **Step 2:** Add `openSlackNote`. On a write failure, set `notice` to the error's text.
- [ ] **Step 3:** Wire `.onTapGesture` on the card body (keep `.draggable`), list cards and archived rows; add the footer icon with `.help("Has a note")`.
- [ ] **Step 4:** Build and open: quit the app, run `./build-app.sh` and expect "Build complete!", then `open build/Sequence.app`. `./test.sh` must pass.
- [ ] **Step 5:** Docs: add card click, the note icon and the note file to `slack-tasks.md`.
- [ ] **Step 6: Commit** with VERSION 1.49.0 and the message `feat(slack): open a note from a task`.

### Task 3: From Slack bar

**Files:** Create `App/Markdown/SlackNoteBar.swift`. Modify `App/Markdown/MarkdownPane.swift` or the place where `MainView` shows markdown in `.view` and `.editPreview`; `AppModel` (`@Published var slackNoteInfo: SlackNoteInfo?`, computed when a `.md` file opens); `docs/features/slack-tasks.md`, `docs/features/diagrams.md` (markdown view note), `docs/superpowers/redesign-plan.md` (tick 11 with "own notes, not Claude summaries; no frame 17 dialog"), `VERSION`.

**Interfaces:**
- `SlackNoteInfo { permalink: String; channel: String?; number: Int?; newReplies: Int? }` is an app-side struct.
- When a `.md` file opens, the model does the following:
  1. It runs `SlackNote.key(forNote:)` on the session text.
  2. If there is a key, it looks the task up through a fresh `SlackTaskStore()` with `tasks(tags: <all tag ids>, includeArchived: true)`, matching `SlackNote.key(for:)` and preferring the highest `number`.
  3. It computes `newReplies` from `baseline(seen: defaults[key], frontMatterReplies: fm["replies"])`.
  4. It then saves the task's current `replies` as `slackNoteSeenReplies[key]`.
  5. With no task, it shows only "From Slack" and Open thread.
- The bar is not shown in `.edit`. Open thread runs `NSWorkspace.shared.open(URL(string: permalink))`.

- [ ] **Step 1:** Add `SlackNoteInfo` and its computation on open.
- [ ] **Step 2:** Add `SlackNoteBar` per frame 18, using `Theme` tokens (the "N new" chip in the attention tint), above markdown in Read and Split.
- [ ] **Step 3:** Build and open (as in Task 2 Step 4); `./test.sh` passes.
- [ ] **Step 4:** Docs and the redesign plan tick.
- [ ] **Step 5: Commit** with VERSION 1.50.0 and the message `feat(slack): show the slack bar on notes`.
