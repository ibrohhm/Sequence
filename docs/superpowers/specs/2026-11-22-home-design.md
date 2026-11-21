# Home page + empty vault (redesign phase 9)

Mockups: `~/personal/figcraft/sequence.figcraft` frames 07 "Home" (dark 1814, light 2274) and 14 "Home · empty vault" (dark 3102, light 3471). Built on `main`; phase 8a (Mine tasks) lives unmerged on `feat/mine-tasks` and is **not** a dependency.

## Why

`PRODUCT.md`: the user opens Sequence between tasks to read or edit a diagram and to check what waits on them in Slack; success is that nothing waiting on them goes unnoticed. Today the app opens straight into the last file, and what needs attention is one click away on Tasks. Home is the landing page that answers both at a glance: where was I, and what needs me. The user wants Home usable without Mine tasks.

## Goals

- A Home page in the detail panel, reached from a new Home icon at the top of the icon rail.
- Sequence lands on Home at every launch and every vault switch (user decision). The last file is no longer reopened automatically; it is one click away in Continue.
- Show, for the open vault: a greeting, stats, quick actions, Continue (recent files), Recently edited (by file modified time), a Tasks panel built from Slack cards, and a vault switcher.
- An empty-vault variant (frame 14) with templates and first steps.

## Non-goals

- Mine tasks anywhere on Home (added after 8a merges: the Mine row, "1 overdue", the empty vault's typed-task field).
- Real rendered thumbnails.
- "All recent →" as a new page (it focuses the sidebar's Recent section; see below).
- Changing the Tasks page itself.

## Anti-goals

- Home slowing the editor: no PlantUML renders on Home, no full-vault rescans beyond the tree the app already holds plus file modification dates.
- A second source of truth for recents or vaults: reuse `AppModel.recent` (`RecentFiles`), `AppModel.tree`, `VaultStore`.

## Approaches

- **Home as a detail-panel page, like Tasks (chosen).** `AppModel.showHome`, rail icon, `App/Home/HomeView.swift`, logic in `StudioCore`. Matches how Tasks and Flows already work; the sidebar stays (frame 07 shows it).
- Home as its own window: rejected, breaks the one-window, rail-driven layout.
- Home inside the sidebar: rejected, no room for Continue cards and the Tasks panel.

## Behaviour

### Navigation

- New published flag `showHome` in `AppModel.swift` (stored properties live there). `openHome()` closes a playground, clears `showTasks`/`showFlows`, sets `showHome`. `select(_:)`, `openTasks()`, `openFlows()`, `openPlayground` clear `showHome`. `beginNew` does **not** clear it, so Home stays while the name field shows in the sidebar; creating the file selects it, which closes Home (call made in review: with no session open, clearing Home would show the empty "Select a file" panel). `RootView` shows `HomeView` in the detail panel while `showHome`.
- Rail: Home (house icon) above Files, selected while `showHome`.
- Launch: the restore path in `AppModel.init` keeps opening the last root folder but no longer selects `lastFile`; it opens Home instead. `lastFile` stays written (harmless, and Continue already covers it). `openRoot` itself sets `showHome`, so every way of opening a vault lands on Home: launch, the vault chips, the sidebar vault menu, the choose-folder panel and Settings' new vault (call made in review). A window with no vault keeps today's choose-folder screen.

### Home (frame 07), vault has files

- **Header:** greeting by local hour — "Good morning" (05–11), "Good afternoon" (12–17), "Good evening" (18–04). Stats line: `<vault name>  ·  <N> diagrams & notes  ·  <M> tasks need you` (the tasks part only when M > 0; "1 task needs you" for 1). N = `LibraryScanner.fileCount(tree)`.
- **Jump to file or search notes ⌘P** field (top right): a button that calls the existing `jumpToFile()`.
- **Quick actions** (4 cards): New diagram, New note → `beginNew(.file)` in the vault root with the name field prefilled `untitled.puml` / `untitled.md` (builder: extend `NewItem` with an optional initial name); Diagram playground, Markdown playground → `openPlayground(kind:)`.
- **Continue:** up to 3 cards from `RecentFiles.shown(excluding: nil, among: <existing files>, limit: 3)`: placeholder art (diagram: lane boxes with lines; markdown: grey text bars, as drawn in the frame), file name without extension, `folder · <relative modified time>`. Click opens the file. "All recent →" shows the sidebar and scrolls/focuses its Recent section (builder: if the sidebar has no focus hook for Recent, just show the sidebar). Fewer than 3 recents → fewer cards; none → the section shows "Files you open show up here."
- **Recently edited:** the 4 files in the vault with the newest modification date (not limited to recents), each row: type glyph (◇ diagram, ≡ markdown), file name, folder (muted), relative time right-aligned. Click opens. Modification dates are read off the main thread when Home appears and when the tree changes.
- **Tasks panel** (right column, "Tasks" + "Open Tasks →" which calls `openTasks()`):
  - Data from a `SlackTasksModel` owned by `HomeView` (it already polls `PRAGMA data_version` while started); started on appear, stopped on disappear. Home needs every tag's cards, board and list: the model gains a mode that loads all tags (`store.tasks(tags: all tag ids, ...)`) instead of today's page-based load (call made in review).
  - **Active** card = not archived and not in Done. Every count, signal and Next up below uses active cards only (call made in review).
  - **Next up** card (accent border): the active board-tag card with the most `newReplies`; ties and no-new-replies fall back to the card quiet longest (`quietDays`); when no active card has new replies or is quiet, the card is hidden even if cards exist (call made in review). Shows "Next up", the tag (emoji + name) top right, `→ next action` (or the title when no next action), the title/summary line, chips "N new"/"quiet Nd", `#number · channel · age`, Open ↗ (permalink).
  - One row per tag, board tags first sorted by name ignoring case (as the Tasks page), then list tags in page order: emoji glyph + name, active count, attention chip: "N new" = new replies summed over the tag's active cards (same as `SlackBoard.newReplies`), else "quiet Nd" = the longest quiet among them; list tags only ever show "N new" (call made in review), sync icon button (spinner while syncing; disabled offline per phase 7). Row click opens Tasks on that tag's page (board tags → Tasks page, list tags → their page).
  - "Sync all Slack tags" outlined button.
  - **"N tasks need you"** (header stat) = active board-tag cards with `newReplies` or `quietDays` set. Pure function in `StudioCore`.
- **Vaults:** chips for each vault (selected = open vault) → `switchVault`; "+ New vault" dashed chip → `openSettings(tab: .vaults)`.

### Empty vault (frame 14): vault open, `fileCount(tree) == 0`

- Header "Welcome, your vault is ready", line `<vault name>  ·  empty folder  ·  <path with ~>`.
- **Start from a template** (4 cards, same placeholder art): Sequence diagram, Service flow, Incident notes, Blank note. Click writes a file into the vault root (`sequence-diagram.puml`, `service-flow.puml`, `incident-notes.md`, `untitled.md`; unique numeric suffix if taken, via `LibraryOperations`), rescans, opens it in Edit mode. Template bodies are bundled resources (`App/Resources/Templates/`), read with `AppResources`; content left to the builder (a valid minimal diagram for each `.puml`; headings Timeline / Cause / Follow-ups for incident notes; empty for blank).
- **Continue:** dashed box, file icon, "No files yet", "Files you open or edit show up here. Pick a template above, or drop .puml and .md files into the folder.", buttons New diagram (filled) and Open in Finder (outlined, `NSWorkspace.activateFileViewerSelecting`).
- **Tasks:** until Mine exists, the field reads "Paste a Slack link…" and adds to the To-do tag (same `SlackLinkInput` validation as the Tasks page); hint "Nothing due." Then the **Slack is not set up yet** card ("React to a Slack thread with an emoji and it shows up in Tasks with its next action.", Set up Slack → `openSettings(tab: .slack)`) while no Slack card exists at all (archived included).
- Once any Slack card exists, the empty-vault Tasks column is the full Tasks panel from frame 07 (Next up, tag rows, Sync all) and the header stat shows "N tasks need you" too; the paste field and "Slack is not set up yet" card show only while no Slack card exists (call made in review).
- The Home layout without the vault chips (frame 14 has none) — vault switching stays in the sidebar.

## Logic in StudioCore (test first)

- `HomeBoard` (new file): `needsYou(_ tasks: [SlackTask], boardTags: Set<String>, now: Date) -> Int`; `nextUp(_ tasks:, boardTags:, now:) -> SlackTask?`; `tagSignal(_ tasks:, tag: SlackTag, now:) -> String?` ("N new" preferred over "quiet Nd"; list tags never quiet); all on active cards (not archived, not Done); `greeting(hour: Int) -> String`; `recentlyEdited(_ files: [(url: URL, modified: Date)], limit: Int) -> [URL]` (newest first, ties by path).
- Template naming uses the existing unique-name helper in `LibraryOperations` (or adds one there, tested).

## Docs

`docs/features/shell.md` (Home, rail, launch behaviour), `docs/features/sidebar.md` if Recent focus changes, `CLAUDE.md` layout line (`App/Home/`), redesign plan tick. VERSION: `feat` = minor per commit that changes the app. Merging with `feat/mine-tasks` later will conflict in `VERSION` and docs; resolve by taking the higher version plus one.

## Left to the builder

- Exact view decomposition, placeholder-art drawing, spacing per frames 07/14 using `Theme` tokens (no hex in views).
- How modification dates are gathered (a `FileManager` attribute read per file from `tree`, off main).
- Template file contents.
