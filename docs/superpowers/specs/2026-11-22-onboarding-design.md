# Onboarding (redesign phase 10)

Mockups: `~/personal/figcraft/sequence.figcraft` frames 11 "Onboarding 1 · Welcome" (dark 2938, light 3307), 12 "Onboarding 2 · Vault" (2978 / 3347), 13 "Onboarding 3 · Slack" (3032 / 3401). Builds on phase 9 (Home, merged to `main`).

## Why

The only user is the author, setting Sequence up on a new Mac (user's answer). They know the app; onboarding's job is to get a fresh Mac back to a working setup fast: vaults registered, and Slack sync working end to end. On a fresh Mac today, sync silently fails: the Sequence MCP server is not built (`mcp/dist` is git-ignored) or registered, and the `sync-slack-tasks` skill is not linked into `~/.claude/skills`.

## Goals

- A three-step full-window flow in place of today's choose-folder screen (`RootView`, `rootFolder == nil && !inPlayground`): Welcome → Vaults → Slack (optional).
- Step 2 offers likely vault folders found in a few known places, plus Open a folder / Create a new vault.
- Step 3 checks the Slack sync setup and **fixes** what it can with one click (user decision): register the Sequence MCP server with Claude Code and link the sync skill, both pointing into the app bundle.
- Starter tags (To-do, Review, Bugs) created at Finish.

## Non-goals

- Teaching the app (no tours, tips, or feature walkthroughs beyond frame 11's three tiles).
- Signing in to Slack, Workbench, or Claude; installing Node or Claude Code.
- Full-disk scanning.
- Showing onboarding again after it is finished or skipped (except: no vaults at all brings it back, see below).

## Anti-goals

- Touching Claude config without the user seeing the exact command first.
- Overwriting a working setup: an MCP server or skill already registered (e.g. pointing at the repo as today) is shown Ready and left alone.
- A setup that depends on the repo staying where it is.

## Approaches

Screen:
- **Full-window onboarding in `RootView` (chosen).** Replaces the choose-folder screen; logic in `StudioCore`.
- Separate window: rejected, leaves an empty main window behind it.
- In-window sheet: rejected by the project rule (dialogs are native windows or alerts, never in-window sheets).

What "Fix" points Claude Code at (user picked A):
- **A. Bundle the MCP server and skill into the app (chosen).** `build-app.sh` builds `mcp/` and copies `dist/`, production `node_modules/` (`npm ci --omit=dev` into a staging folder, not the repo's own `node_modules`) and `skills/sync-slack-tasks/` into `Sequence.app/Contents/Resources/mcp/`. Self-contained; a few MB larger; Node must be installed; updating the server means rebuilding the app.
- B. Write the repo path into Info.plist at build time: rejected, breaks when the repo moves and keeps two meanings of "the server".

## Behaviour

### When it shows

- When the vault list is empty (`VaultStore.shared.vaults.isEmpty`) and the window has no root folder and is not in a playground. Only then does it replace the choose-folder screen. A window with vaults but no open folder (a ⌘N window, or a saved folder that went missing) keeps today's choose-folder screen unchanged (call made in review).
- Finishing step 2 opens the chosen vault (lands on Home, phase 9). Step 3 then shows over the same full window until Finish or Skip for now; after that the window shows Home. Onboarding state is a stored `AppModel` property for that window only, in memory: quitting during step 3 drops it (starter tags stay available through Edit tags…); another window that was also showing onboarding falls back to its normal state once a vault exists (call made in review).
- If every vault is later removed, onboarding shows again from step 1 (no extra flag needed: the trigger is "no vaults").
- Step 3 alone is reachable later from Settings > Slack (a "Check setup…" button that opens the same step 3 view in the Settings Slack page is **left to the builder**, optional; not required).

### Step 1 · Welcome (frame 11)

App icon, "Welcome to Sequence", "Diagrams, notes and the Slack threads waiting on you, in one calm place on your Mac.", three tiles (PlantUML, live · Edit and see the diagram side by side; Your tasks · Local to-dos linked to files; Slack threads · Tag with an emoji, sync on demand), step dots, Get started.

### Step 2 · Where do your diagrams live? (frame 12)

- "Step 2 of 3", title, "A vault is any folder. Sequence shows its .puml and .md files and never moves them."
- Two choice cards: **Open a folder** (use files you already have; default) and **Create a new vault** (empty folder in `~/Documents/Sequence`, name field, default "Notes").
- **Found on this Mac** (under Open a folder): candidates from `VaultFinder` (StudioCore). Roots: `~/Documents`, `~/Desktop`, `~/personal`, `~/amartha-dock`, `~/Developer`, `~/Projects`, `~/code` (missing ones skipped). Candidates: each root itself and each direct child folder, skipping hidden folders and `node_modules`. A candidate is kept when its tree (via `LibraryScanner.scan`, which already skips hidden files and only counts supported files) holds at least one `.puml`/`.plantuml`/`.pu`/`.wsd` file, or at least 5 `.md` files. Each row: path with `~`, count text ("128 diagrams & notes", "42 notes", "17 diagrams"), a checkbox. Sorted by file count, descending, at most 8 rows. Scanning runs off the main thread with a time cap of 3 s per root (rows appear as found; a root that hits the cap is skipped). Already registered vaults are not listed.
- Several rows may be ticked; each becomes a vault (`VaultStore` add). "Choose another folder…" opens the existing `NSOpenPanel` and adds its pick as a ticked row.
- Continue is enabled when at least one row is ticked (Open a folder) or the name is non-empty (Create). Continue registers the vaults, opens the first (the highest-count ticked row, or the new vault) and moves to step 3. Back returns to step 1.

### Step 3 · Track Slack threads as tasks (frame 13, optional)

- "Step 3 of 3 · optional", title, "React to a thread with an emoji and press Sync. Claude Code reads it and writes the task here."
- **Checking your setup** rows, each with a status chip (✓ Ready green / Needs you warm / spinner while checking), checked when the step appears, off the main thread, by `SetupCheck` (StudioCore, with a runner that can be faked in tests):
  1. **Claude Code** — `ToolLocator(searchDirs: ToolLocator.claudeDirs).claude()`; detail = its path. Needs you: "Install Claude Code and sign in" with a link to its install page. No fix button.
  2. **Node** — `ToolLocator` lookup of `node` in the same dirs, then `node --version` must be at least 22.5 (the server uses `node:sqlite`); detail = path and version. Needs you: "Install Node 22.5 or newer (brew install node)", or "Node <v> is too old" (call made in review). No fix button. (Not in the mockup; required for the bundled server.) `build-app.sh` checks the same minimum.
  3. **Slack access** — `claude mcp get workbench` exit 0. Detail "Slack is read through Workbench". Needs you: "Add the Workbench MCP server to Claude Code and sign in." No fix button (credentials).
  4. **Sequence MCP server** — `claude mcp get sequence-vaults` exit 0 **and** the registered command's script path exists on disk (parsed from the command's output). Detail: the registered command. Registered but pointing at a missing file (e.g. a copied config naming an absent repo) is Needs you with "Points at a missing file"; its Fix shows and runs `claude mcp remove --scope user sequence-vaults` then the add command below. A registration whose file exists is Ready and left alone (call made in review: a broken setup is not a working one). Needs you → **Fix** button: shows the exact command in the row (`claude mcp add --scope user sequence-vaults -- <node path> <app>/Contents/Resources/mcp/dist/index.js`) and runs it on click; re-checks after. Disabled until Claude Code and Node are Ready.
  5. **Sync instructions** — `~/.claude/skills/sync-slack-tasks` resolves to a folder with `SKILL.md`. A dangling symlink is Needs you ("Points at a missing folder") and its Fix replaces the symlink; a real folder or a working symlink is Ready and left alone (call made in review). Needs you → **Fix**: shows `ln -s <app>/Contents/Resources/mcp/skills/sync-slack-tasks ~/.claude/skills/sync-slack-tasks`, creates `~/.claude/skills` if missing and the symlink on click (done in Swift with `FileManager.createSymbolicLink`, not a shell); re-checks after.
- A failed fix shows the command's stderr under the row; the row stays Needs you.
- Every `claude` command runs with a 15 s timeout in a temp working directory (as `SlackSync` does), so project-scope servers do not count. A timeout or launch failure shows **Couldn't check** (neutral chip) with a Retry link, not Needs you (call made in review).
- **Start with these tags**: To-do (built-in, ticked, cannot be unticked — it always exists), Review (👀 `eyes` reaction, ticked by default), Bugs (🐛 `bug` reaction, unticked). Finish creates the ticked custom tags as board tags through the existing `SlackTaskStore.saveTag` (skipping any whose id already exists).
- Buttons: **Skip for now** (no tags created, onboarding ends), **Back** (to step 2; vaults already registered stay), **Finish** (creates tags, ends). Finish does not require all checks Ready.

## Logic in StudioCore (test first)

- `VaultFinder.candidates(roots: [URL], existing: Set<String>, deadline per root) -> [VaultCandidate]` with `VaultCandidate { url, diagrams: Int, notes: Int, label: String }` and the keep/sort/limit rules above. Tests use temp folders.
- `SetupCheck` with an injected command runner (`(URL, [String]) async -> (status: Int32, out: String, err: String)`): `claudeStatus`, `nodeStatus` (with the 22.5 minimum), `workbenchStatus`, `mcpStatus` (registered + script exists), `skillStatus(home:)` (dangling symlink case), `mcpAddCommand(node:, server:)` and `mcpRemoveCommand()` (exact argv), `linkSkill(from:, home:)`. Statuses: ready(detail), needsYou(reason), couldNotCheck. Tests fake the runner and use a temp home.
- `StarterTags` definitions (ids `review`, `bugs`, names, reactions) and `missing(existing:)`.

## Build

`build-app.sh`: `npm ci` + `npm run build` in `mcp/` when `dist/` is missing or older than `src/`; stage `dist/`, `package.json`, `package-lock.json`, `skills/` into `build/mcp-stage`, run `npm ci --omit=dev` there, copy the stage to `Contents/Resources/mcp/`. Node is needed to build; the script fails with a clear message when `npm` is missing.

## Docs

`docs/features/vaults.md` (onboarding, step 2), `docs/features/slack-tasks.md` or `mcp.md` (step 3 checks, bundled server, registration command), `CLAUDE.md` (layout: `App/Onboarding/`; build: bundled `mcp/`), redesign plan tick. VERSION minor per app commit.

## Left to the builder

- View decomposition under `App/Onboarding/`, step transitions (no animation required), exact spacing per frames 11–13 with `Theme` tokens.
- The Claude Code install link text.
- Whether "Check setup…" in Settings > Slack is added (optional).
