# Onboarding Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A three-step first-run flow (frames 11–13) that, on a new Mac, registers vaults and gets Slack sync working by checking and fixing the Claude Code setup against an MCP server bundled in the app.

**Architecture:** `VaultFinder`, `SetupCheck` and `StarterTags` in `StudioCore` (tested, command runner injected). `build-app.sh` bundles `mcp/` into `Contents/Resources/mcp`. `App/Onboarding/OnboardingView.swift` replaces the choose-folder screen when no vault exists; `AppModel.onboardingStep` holds the step in memory.

**Tech Stack:** Swift / SwiftUI (CLT only, `./test.sh`), shell, Node/npm for the bundle.

**Spec:** `docs/superpowers/specs/2026-11-22-onboarding-design.md`

## Global Constraints

- Branch `feat/onboarding` from `main`. Logic in `StudioCore`, test first; views not unit tested; UI unverified.
- `./test.sh` before every commit; `VERSION` minor per app-changing commit, from 1.43.1 (first feat → 1.44.0).
- Stage by name; no `Co-Authored-By`.
- Node minimum 22.5. MCP server name `sequence-vaults`; skill folder `sync-slack-tasks`; Workbench server name `workbench`.
- Commands: add = `claude mcp add --scope user sequence-vaults -- <node> <app>/Contents/Resources/mcp/dist/index.js`; remove = `claude mcp remove --scope user sequence-vaults`; checks `claude mcp get sequence-vaults`, `claude mcp get workbench`; every `claude` call 15 s timeout, temp cwd.
- Finder roots: `~/Documents`, `~/Desktop`, `~/personal`, `~/amartha-dock`, `~/Developer`, `~/Projects`, `~/code`; keep ≥1 diagram or ≥5 notes; max 8 rows; 3 s per root.
- Starter tags: To-do (exists, always ticked), Review (`review`, reaction `eyes`, ticked), Bugs (`bugs`, reaction `bug`, unticked).

## Review Focus

1. `~/Documents` holding a huge tree: step 2 must not hang. → Task 1 test `rootPastDeadlineIsSkipped`.
2. A folder already registered as a vault: not offered again. → Task 1 test `existingVaultsAreNotOffered`.
3. Copied Claude config pointing `sequence-vaults` at a missing repo: must read Needs you, not Ready. → Task 2 test `registeredButMissingScriptNeedsYou`.
4. A real skill folder already in `~/.claude/skills`: Ready and untouched; a dangling symlink: Needs you and replaced by Fix. → Task 2 tests `realSkillFolderIsReadyAndKept`, `danglingSkillLinkIsReplaced`.
5. Node 20 installed: "too old", never Ready. → Task 2 test `nodeOlderThan22_5IsTooOld`.

---

### Task 1: VaultFinder

**Files:** Create `Sources/StudioCore/VaultFinder.swift`, `Tests/StudioCoreTests/VaultFinderTests.swift`.

**Interfaces:**
- Produces: `public struct VaultCandidate: Equatable, Sendable { url: URL; diagrams: Int; notes: Int; label: String }` (`label`: "N diagrams & notes" when both > 0, "N diagrams", "N notes"; singular "1 diagram"/"1 note"); `public enum VaultFinder { static let defaultRoots: [String] (relative to home, the seven above); static func candidates(roots: [URL], existing: Set<String>, deadline: TimeInterval = 3, limit: Int = 8) -> [VaultCandidate] }` — each root and its direct non-hidden children except `node_modules`; counts via `LibraryScanner.scan` + extensions; keep ≥1 diagram or ≥5 notes; drop paths in `existing` (standardized); sort by total desc then path; cap `limit`. A root whose scan exceeds `deadline` seconds stops and contributes nothing more.

- [ ] **Step 1: Failing tests** (temp home): `keepsFolderWithOneDiagram`, `dropsFolderWithFourNotesKeepsFive`, `sortsByCountAndCapsAtLimit` (10 qualifying children, limit 8), `existingVaultsAreNotOffered`, `skipsHiddenAndNodeModules`, `rootPastDeadlineIsSkipped` (deadline 0 → `[]`), `labelWording` ("128 diagrams & notes", "42 notes", "1 diagram").
- [ ] **Step 2: RED** — `./test.sh`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: GREEN** — `./test.sh`.
- [ ] **Step 5: Commit** — VERSION 1.44.0; `feat(vaults): find likely vault folders`.

### Task 2: SetupCheck, StarterTags, node lookup

**Files:** Create `Sources/StudioCore/SetupCheck.swift`, `Tests/StudioCoreTests/SetupCheckTests.swift`; modify `Sources/StudioCore/ToolLocator.swift` (`public static var nodeDirs: [URL]` = `/opt/homebrew/bin`, `/usr/local/bin`, `~/.volta/bin`, newest `~/.nvm/versions/node/*/bin`; `public func node() throws -> URL`, new `ToolError.nodeMissing` if the enum needs a case).

**Interfaces:**
- Produces:
  - `public enum SetupStatus: Equatable, Sendable { case ready(String), needsYou(String), couldNotCheck }`
  - `public typealias CommandRunner = @Sendable (URL, [String]) async -> (status: Int32, out: String, err: String)?` (nil = timeout or launch failure)
  - `public struct SetupCheck { init(run: @escaping CommandRunner, home: URL) }` with `func node(_ url: URL?) async -> SetupStatus` (runs `--version`, needs ≥ 22.5: ready("path · v22.11.0"), needsYou("Install Node 22.5 or newer (brew install node)") when nil, needsYou("Node v20.1.0 is too old") when older), `func workbench(claude: URL) async -> SetupStatus` (exit 0 → ready("Slack is read through Workbench"), else needsYou("Add the Workbench MCP server to Claude Code and sign in.")), `func mcpServer(claude: URL) async -> SetupStatus` (exit 0 and a `.js` path in `out` that exists → ready(<registered command line>); exit 0 but missing → needsYou("Points at a missing file"); non-zero → needsYou("Not registered")), `func skill() -> SetupStatus` (`<home>/.claude/skills/sync-slack-tasks/SKILL.md` exists → ready; dangling symlink → needsYou("Points at a missing folder"); absent → needsYou("Not installed yet")), `func linkSkill(from source: URL) throws` (creates `~/.claude/skills`, removes a dangling symlink only, creates the symlink; throws if a real folder is there), `static func mcpAddArguments(node: URL, server: URL) -> [String]`, `static func mcpRemoveArguments() -> [String]`, `static let workbenchArguments`, `static let mcpGetArguments`.
  - `public static func liveRunner(timeout: TimeInterval = 15) -> CommandRunner` (Process, temp cwd, terminates on timeout → nil).
  - `public enum StarterTags { static let review: SlackTag; static let bugs: SlackTag; static func missing(_ chosen: [SlackTag], existing: [SlackTag]) -> [SlackTag] }`.

- [ ] **Step 1: Failing tests** (fake runner returning canned results, temp home): `nodeReadyWithVersion` (`v22.11.0`), `nodeOlderThan22_5IsTooOld` (`v20.1.0` and `v22.4.9`), `nodeMissingNeedsYou`, `timeoutIsCouldNotCheck` (runner nil), `workbenchRegisteredIsReady`, `mcpReadyWhenScriptExists`, `registeredButMissingScriptNeedsYou`, `mcpNotRegisteredNeedsYou`, `mcpAddArgumentsAreExact` (`["mcp","add","--scope","user","sequence-vaults","--","/n/node","/a/index.js"]`), `realSkillFolderIsReadyAndKept`, `danglingSkillLinkIsReplaced`, `linkSkillCreatesSkillsFolder`, `starterTagsSkipExisting`.
- [ ] **Step 2: RED.** **Step 3: Implement.** **Step 4: GREEN** — `./test.sh`.
- [ ] **Step 5: Commit** — VERSION 1.45.0; `feat(slack): check and fix claude code setup`.

### Task 3: Bundle the MCP server in the app

**Files:** Modify `build-app.sh`, `docs/features/mcp.md`, `CLAUDE.md` (Commands: build bundles `mcp/`).

- [ ] **Step 1:** In `build-app.sh` after the resource copy: require `npm` and Node ≥ 22.5 (clear message, exit 1); in `mcp/`, `npm ci` if `node_modules` missing, `npm run build` if `dist/index.js` missing or older than any `src/*.ts`; stage `dist/`, `package.json`, `package-lock.json`, `skills/` into `build/mcp-stage` (fresh), `npm ci --omit=dev --ignore-scripts` there, `cp -R build/mcp-stage "$APP/Contents/Resources/mcp"`.
- [ ] **Step 2: Verify** — quit app, `./build-app.sh` → "Build complete!"; `ls build/Sequence.app/Contents/Resources/mcp/dist/index.js build/Sequence.app/Contents/Resources/mcp/skills/sync-slack-tasks/SKILL.md` exist; `node build/Sequence.app/Contents/Resources/mcp/dist/index.js </dev/null` exits without a module-not-found error; `./test.sh` passes.
- [ ] **Step 3: Commit** — VERSION 1.46.0; `build(app): bundle the mcp server and sync skill`.

### Task 4: Onboarding views

**Files:** Create `App/Onboarding/OnboardingView.swift`; modify `App/Model/AppModel.swift` (`@Published var onboardingStep: Int?`), `App/Shell/RootView.swift` (show onboarding when `VaultStore.shared.vaults.isEmpty && rootFolder == nil && !inPlayground`, or when `onboardingStep == 3`), `docs/features/vaults.md`, `docs/features/shell.md`, `CLAUDE.md` (layout `Onboarding/`), `docs/superpowers/redesign-plan.md`, `VERSION`.

**Interfaces:**
- Consumes: Task 1 `VaultFinder`, Task 2 `SetupCheck`/`StarterTags`/`ToolLocator.node()`, `AppModel.openRoot`, `chooseRoot`-style `NSOpenPanel`, `VaultStore.update { $0.add(folder:) }` / `createVault(named:)`, `SlackTaskStore.saveTag`, `AppResources.url("mcp/dist/index.js")`, `AppResources.url("mcp/skills/sync-slack-tasks")`.

- [ ] **Step 1: Step 1 view** (frame 11 copy from the spec), Get started → step 2.
- [ ] **Step 2: Step 2 view** — choice cards; finder rows load async from `VaultFinder.candidates(roots: defaultRoots mapped to home, existing: vault paths)`; first row ticked by default; Choose another folder…; Continue registers ticked folders (or creates the vault), sets `onboardingStep = 3`, opens the highest-count one.
- [ ] **Step 3: Step 3 view** — five rows (Claude Code, Node, Slack access, Sequence MCP server, Sync instructions) with chips and Retry on couldNotCheck; Fix shows the command text and runs remove (if needed) + add via the live runner, or `linkSkill`; re-check after; stderr under the row on failure; tag tiles; Skip for now / Back (`onboardingStep = 2` keeps the window in onboarding) / Finish (saves missing starter tags) → `onboardingStep = nil`, `openHome()`.
- [ ] **Step 4: Build and open**; `./test.sh` passes.
- [ ] **Step 5: Docs** per Files; tick phase 10.
- [ ] **Step 6: Commit** — VERSION 1.47.0; `feat(onboarding): three-step first run with setup fixes`.
