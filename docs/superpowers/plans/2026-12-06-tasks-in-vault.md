# Slack Tasks in the Vault Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Move Slack tasks and tags from `slack-tasks.db` into `<vault>/tasks/<tag id>.md` files (settings in front matter, one `##` block per task) that the app, MCP server and sync skill read and edit line by line.

**Architecture:** A pure text layer `TaskFile` (Swift) and its TypeScript twin `taskfile.ts` parse, render and edit one tag file, sharing fixtures in `Tests/Fixtures/tasks`. `VaultTaskStore` (Swift) and `mcp/src/slacktasks.ts` do folder-level work (tag list, numbering, upsert) on top. A one-time `TaskMigration` writes the database rows into the work vault, then drops `tasks` and `tags`.

**Tech Stack:** Swift, SwiftUI, Swift Testing, SQLite3; TypeScript on Node 22 (`node:sqlite`, `node --test`).

**Spec:** `docs/superpowers/specs/2026-12-06-tasks-in-vault-design.md`

## Global Constraints

- Folder `tasks/` at the vault root; file stem = tag id; one file per tag.
- Front matter keys, in this order: `tag`, `kind` (`board|list`), `slack_list` (`none|todo|saved`), `reactions` (comma-separated), `columns` (comma-separated), `position`, `builtin` (`true|false`).
- Task block heading `## #<number> <title>`; field lines `- link:`, `- channel: <id> #<name>`, `- thread:`, `- status:`, `- archived:`, `- tagged:`, `- synced:`, `- replies: <n> (at tag <n>, summary at <n>)`, `- last reply:`, `- reactions:`; then `> <snippet>`, `Summary: …`, `Next: …`. Any other line in a block belongs to the user and is never changed or removed.
- Task identity: tag (file) + channel id + thread ts. Swift `SlackTask.id` stays `"<tag>/<channel>/<thread>"`.
- Numbers unique per vault: max over the vault's tag files + 1.
- No git commits for task files; task tools work in non-git vaults.
- MCP default vault: `vaults.json` `lastOpened` (vault id), written by the app on vault open; error text "Open a vault in Sequence or pass vault".
- Migration target vault id `4449187C-70AF-4702-B7D4-F734FE5217D1`; backup `slack-tasks.db.bak-<yyyy-MM-dd>`; drop `tasks` and `tags` only after every file is written.
- Line edits keep each line's ending and the final-newline state, like `Checklist.apply`.
- `VERSION` 1.66.0 → 2.0.0 (storage format change). `./test.sh` and `cd mcp && npm test` before every commit.

## Review Focus

- Hand-written lines inside a task block survive a sync upsert and a status change. → Task 1 `upsertKeepsUserLines`, Task 2 same fixture.
- A block with its `- thread:` line deleted is listed as unreadable and never rewritten. → Task 1 `unreadableBlockIsLeftAlone`.
- Two windows/processes: app sets a status while the sync upserts the same file; the later write must re-read the file and keep both changes. → Task 3 `writesReReadTheFile`, Task 5 `upsertReReadsFile`.
- Migration interrupted (target vault missing, or a write fails): tables stay, nothing dropped, retried next launch. → Task 4 `missingVaultKeepsTables`, `failedWriteKeepsTables`.
- A sync of a thread that exists in two tags only touches the file of the tag it was given. → Task 5 `upsertTouchesOnlyItsTagFile`.

---

### Task 1: `TaskFile` text layer (Swift) + fixtures

**Files:** Create `Sources/StudioCore/TaskFile.swift`, `Tests/StudioCoreTests/TaskFileTests.swift`, `Tests/Fixtures/tasks/{basic,list-tag,user-lines,unreadable,duplicate,crlf}.md` each with a sibling `.json` (expected parse).

**Interfaces — Produces:**
- `public struct TaskFileContent: Equatable { public var tag: SlackTag; public var tasks: [SlackTask]; public var unreadable: [Int] }` (`unreadable` = heading line indexes of blocks shown as-is).
- `public enum TaskFile { static func parse(_ text: String, id: String) -> TaskFileContent?` (nil when the front matter has no `tag:`)`; static func render(tag: SlackTag, tasks: [SlackTask]) -> String; static func apply(_ op: TaskFileOp, to text: String) throws -> String }`
- `public enum TaskFileOp { case setStatus(channel: String, thread: String, status: String); case setArchived(channel: String, thread: String, Bool); case setTag(SlackTag); case upsert(SlackTask); case append(SlackTask) }` — `upsert` rewrites only owned lines (fields, snippet, Summary/Next when the task has a summary) of the matching block and errors `TaskFileError.notFound` when absent; `append` adds a block at the end; `setTag` rewrites the front matter only.
- Fixture JSON: `{"tag": {id,name,kind,slack_list,reactions,columns,position,builtin}, "tasks": [{number,channel_id,channel_name,thread_ts,permalink,status,archived,tagged,synced,replies,replies_at_tag,summary_replies,last_reply,reactions,snippet,summary,next_action}], "unreadable": [lines]}`.

- [ ] Tests: `parsesEveryFixture`; `renderThenParseRoundTrips` (a tag + 2 tasks, one with summary); `upsertKeepsUserLines` (`user-lines.md`: free text between fields and after `Next:` unchanged after upsert of new replies/summary); `setStatusChangesOneLine` (diff of input/output is exactly the status line); `unreadableBlockIsLeftAlone` (setStatus on another task leaves the bad block byte-identical; parse lists its heading line); `duplicateBlockFirstWins`; `keepsCrlfAndMissingFinalNewline`; `setTagRewritesOnlyFrontMatter`.
- [ ] `./test.sh` → fail; implement; → pass. Commit `feat(tasks): parse and edit tag files`.

### Task 2: `taskfile.ts` (TypeScript twin)

**Files:** Create `mcp/src/taskfile.ts`, `mcp/test/taskfile.test.ts`.

**Interfaces — Produces:** `parseTaskFile(text, id): TaskFileContent | null`, `renderTaskFile(tag, tasks): string`, `applyTaskOp(op, text): string` with JSON-shaped types matching the fixture JSON (snake_case) and ops `{op: "setStatus"|"setArchived"|"setTag"|"upsert"|"append", ...}`.

- [ ] Tests: every fixture parses to its JSON; `upsertKeepsUserLines`; `renderThenParseRoundTrips`; Swift↔TS parity: a test writes `renderTaskFile` output for a fixed input and compares with `Tests/Fixtures/tasks/rendered.md`, which Task 1's `renderMatchesSharedFixture` also checks.
- [ ] `cd mcp && npm test` → fail; implement; → pass. Commit `feat(mcp): parse and edit tag files`.

### Task 3: `VaultTaskStore` (Swift)

**Files:** Create `Sources/StudioCore/VaultTaskStore.swift`, `Tests/StudioCoreTests/VaultTaskStoreTests.swift`.

**Interfaces — Consumes:** Task 1. **Produces:** `public final class VaultTaskStore { init(root: URL); func tags() throws -> [SlackTag]` (by `position`, then id)`; func saveTag(_:) throws` (new id → new file via `SlackTagRules.slug`; existing → `setTag`)`; func deleteTag(_ id: String) throws` (moves the file to the Trash)`; func moveTag(_ id: String, to: Int) throws; func tasks(tag: String, includeArchived: Bool) throws -> [SlackTask]; func tasks(tags: [String], includeArchived: Bool) throws -> [SlackTask]; func setStatus(_:for:) throws; func setArchived(_:for:) throws; func add(_ link: SlackLink, tag: String, now: Date) throws -> SlackTaskStore.AddResult; func createBuiltins() throws` (writes `todo.md` "Queue" and `saved.md` with today's built-in settings)`; func version() -> Date?` (latest modification date of `tasks/*.md`, nil when no folder)`; var hasTasksFolder: Bool }`. Every write reads the file just before editing.

- [ ] Tests: `tagsComeFromFilesInPositionOrder`; `saveNewTagWritesSluggedFile`; `numbersAreUniqueAcrossTagFiles` (add to tag A after tag B has #7 → #8); `writesReReadTheFile` (edit file on disk between two store calls, both edits kept); `addExistingThreadReturnsExisting` (matching today's `AddResult`); `createBuiltinsWritesQueueAndSaved`; `noFolderMeansNoTags`; `unknownStatusIsKept` (a hand-typed `status: Waiting` reads back as `Waiting`; the board puts it in the first column through the existing `SlackColumns` grouping).
- [ ] `./test.sh` → fail; implement; → pass. Commit `feat(tasks): vault task store`.

### Task 4: Migration + database cleanup (Swift)

**Files:** Create `Sources/StudioCore/TaskMigration.swift`, `Tests/StudioCoreTests/TaskMigrationTests.swift`; modify `Sources/StudioCore/SlackTaskStore.swift` (task/tag API → `legacyTags()`/`legacyTasks()` used only by migration; `dropTaskTables()`; keep `checklist_edits`, `defaultPath()`), `Sources/StudioCore/VaultList.swift` (`public var lastOpened: String?`, optional in JSON).

**Interfaces — Produces:** `public enum TaskMigration { static func run(dbPath: String, vaults: VaultList, targetID: String, today: Date) -> Outcome }`, `enum Outcome: Equatable { case nothingToDo, migrated(tasks: Int, tags: Int), skipped(reason: String) }`. Writes every legacy tag (including empty ones) with `TaskFile.render`; tasks whose tag row is missing go to `<tag id>.md` with list defaults. Backup via `sqlite3_backup` before writing; drops tables last. If `tasks/` already has a file with the same name, abort with `.skipped`.

- [ ] Tests (fixture db built in a temp dir): `migratesEveryTaskAndTag` (counts, numbers, statuses, summaries, archived flag preserved); `emptyTagsGetFiles`; `orphanTasksGetTheirOwnFile`; `missingVaultKeepsTables`; `failedWriteKeepsTables` (read-only `tasks/` dir); `secondRunIsNothingToDo`; `backupFileExists`; `vaultListDecodesWithoutLastOpened`.
- [ ] `./test.sh` → fail; implement; → pass. Commit `feat(tasks): migrate tasks from the database to the vault`.

### Task 5: MCP tools on files + skill

**Files:** Modify `mcp/src/slacktasks.ts`, `mcp/src/slacktags.ts`, `mcp/src/slackdb.ts` (stop creating `tasks`/`tags`; keep `checklist_edits`), `mcp/src/vaults.ts` (`defaultVault(vaults, lastOpened)`), `mcp/src/server.ts` (tools take optional `vault`), `mcp/test/slacktasks.test.ts`, `mcp/test/slacktags.test.ts`, `mcp/test/slackdb.test.ts`, `mcp/test/server.test.ts`, `mcp/skills/sync-slack-tasks/SKILL.md`.

**Interfaces — Consumes:** Task 2. **Produces:** `listSlackTags(root)`, `getSlackTask(root, number)`, `upsertSlackTask(root, input, now)` with today's input validation, results and rules (archived → `"archived"`; `message_ts` relink to `thread_ts`; `replies_at_tag` and `number` set once; `summary_stale` as today: list = no summary, board = no summary or `summary_replies != replies`; new board task status = first column; `tagged` = date).

- [ ] Tests: port every existing upsert/get/list test to a temp vault; add `upsertTouchesOnlyItsTagFile`, `upsertReReadsFile`, `upsertKeepsUserLines`, `defaultsToLastOpenedVault`, `noVaultErrors` ("Open a vault in Sequence or pass vault"), `worksInNonGitVault`, `writesNoGitCommit`.
- [ ] Skill: tag ids unchanged; pass `vault` when the user names one.
- [ ] `cd mcp && npm test` → fail; implement; → pass. Commit `feat(mcp): read and write slack tasks in the vault`.

### Task 6: App wiring, docs, version

**Files:** Modify `App/SlackTasks/SlackTasksModel.swift` (store = `VaultTaskStore(root:)` of the open vault, rebuilt on vault change; poll `version()` instead of `dataVersion()`), `App/SlackTasks/SlackTagsEditorView.swift`, `App/SlackTasks/SlackTasksView.swift` (empty state: "This vault has no tasks yet." + button "Create Queue and Saved" → `createBuiltins()`), `App/Onboarding/OnboardingView.swift`, `App/Model/AppModel+SlackNotes.swift`, `App/Model/AppModel+Vaults.swift` (write `lastOpened` in `openRoot`), `App/SequenceApp.swift` (run `TaskMigration` once at launch off the main thread; `.skipped` → `notice`), `docs/features/slack-tasks.md`, `docs/features/mcp.md`, `docs/features/vaults.md`, `CLAUDE.md`, `VERSION` (2.0.0).

- [ ] `./test.sh`, `cd mcp && npm test`; quit app, `./build-app.sh`, open. Check by hand: tasks appear under `plantuml-flows`, `default` shows the empty state, a status change edits one line of the tag file. UI unverified otherwise.
- [ ] Commit `feat(tasks)!: store slack tasks in the vault` (VERSION 2.0.0).
