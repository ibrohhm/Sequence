import Foundation
import SQLite3
import Testing
@testable import StudioCore

/// A temp folder holding a fixture database and one registered vault; removed when the test ends.
private final class Fixture {
    let root: URL
    let dbPath: String
    let vaultURL: URL
    var vaults = VaultList()
    let vault: Vault

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("migration-\(UUID().uuidString)").resolvingSymlinksInPath()
        vaultURL = root.appendingPathComponent("work", isDirectory: true)
        try FileManager.default.createDirectory(at: vaultURL, withIntermediateDirectories: true)
        dbPath = root.appendingPathComponent("slack-tasks.db").path
        vault = vaults.add(folder: vaultURL)
        LegacySlackSchema.create(at: dbPath)
        _ = try SlackTaskStore(path: dbPath)
    }

    deinit {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tasksURL.path)
        try? FileManager.default.removeItem(at: root)
    }

    var tasksURL: URL { vaultURL.appendingPathComponent("tasks", isDirectory: true) }

    func exec(_ sql: String) {
        var db: OpaquePointer?
        sqlite3_open(dbPath, &db)
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 5000)
        let result = sqlite3_exec(db, sql, nil, nil, nil)
        precondition(result == SQLITE_OK, String(cString: sqlite3_errmsg(db)))
    }

    func count(_ sql: String, path: String? = nil) -> Int? {
        var db: OpaquePointer?
        sqlite3_open(path ?? dbPath, &db)
        defer { sqlite3_close(db) }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return Int(sqlite3_column_int64(statement, 0))
    }

    func file(_ id: String) -> TaskFileContent? {
        (try? String(contentsOf: tasksURL.appendingPathComponent("\(id).md"), encoding: .utf8)).flatMap { TaskFile.parse($0, id: id) }
    }

    func files() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: tasksURL.path)) ?? []).sorted()
    }

    /// Two custom tags (one empty) and four tasks across three tags, as the real database holds them.
    func seed() {
        exec("""
        INSERT INTO tags (id, name, kind, slack_list, reactions, columns, position, builtin) VALUES
        ('ticket-oncall', 'Ticket Oncall', 'board', 'none', '["ticket"]', '["Todo","In progress","Blocked","Done"]', 2, 0),
        ('multiplier', 'Multiplier', 'list', 'none', '["chart"]', '[]', 3, 0);
        INSERT INTO tasks (tag, channel_id, thread_ts, permalink, channel_name, snippet, replies, replies_at_tag, last_reply, tagged, synced,
                           summary, next_action, summary_replies, status, archived, number, reactions) VALUES
        ('todo', 'C01', '1733480000.123400', 'https://x.slack.com/archives/C01/p1733480000123400', 'payments', 'Refund stuck e-wallet payment',
         12, 9, '2026-12-05T07:55:00Z', '2026-12-01', '2026-12-05T08:00:00Z', 'Waiting on the vendor', 'Ping ops', 11, 'In progress', 0, 1, '["loading"]'),
        ('todo', 'C01', '1733480001.000100', 'https://x.slack.com/archives/C01/p1733480001000100', 'payments', 'Old incident',
         NULL, NULL, NULL, '2026-11-01', NULL, NULL, NULL, NULL, 'Done', 1, 2, NULL),
        ('saved', 'C02', '1733480002.000200', 'https://x.slack.com/archives/C02/p1733480002000200', 'general', 'Read later',
         3, NULL, '2026-12-02T01:00:00Z', '2026-12-02', '2026-12-03T00:00:00Z', 'A long thread', NULL, NULL, '', 0, 7, NULL),
        ('ticket-oncall', 'C03', '1733480003.000300', 'https://x.slack.com/archives/C03/p1733480003000300', NULL, 'Line one\nLine two',
         5, 2, NULL, '2026-12-03', NULL, NULL, NULL, NULL, 'Blocked', 0, 4, '["ticket","eyes"]');
        """)
    }

    func run(targetID: String? = nil, today: Date) -> TaskMigration.Outcome {
        TaskMigration.run(dbPath: dbPath, vaults: vaults, targetID: targetID ?? vault.id.uuidString, today: today)
    }

    var taskRows: Int? { count("SELECT COUNT(*) FROM tasks") }
}

@Suite struct TaskMigrationTests {
    let today = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 12))!

    @Test func migratesEveryTaskAndTag() throws {
        let fx = try Fixture()
        fx.seed()
        #expect(fx.run(today: today) == .migrated(tasks: 4, tags: 4))
        #expect(fx.files() == ["multiplier.md", "saved.md", "ticket-oncall.md", "todo.md"])

        let todo = try #require(fx.file("todo"))
        #expect(todo.tag == SlackTag(id: "todo", name: "To-do", kind: .board, slackList: .todo, reactions: ["loading", "loading1"],
                                     columns: SlackColumns.all, position: 0, builtin: true))
        #expect(todo.tasks.map(\.number) == [1, 2])
        let first = todo.tasks[0]
        #expect(first.status == "In progress")
        #expect(first.archived == false)
        #expect(first.summary == "Waiting on the vendor")
        #expect(first.nextAction == "Ping ops")
        #expect(first.replies == 12 && first.repliesAtTag == 9 && first.summaryReplies == 11)
        #expect(first.channelName == "payments")
        #expect(first.reactions == ["loading"])
        #expect(first.lastReply == ISO8601DateFormatter().date(from: "2026-12-05T07:55:00Z"))
        #expect(todo.tasks[1].status == "Done")
        #expect(todo.tasks[1].archived == true)

        let saved = try #require(fx.file("saved"))
        #expect(saved.tasks.map(\.number) == [7])
        #expect(saved.tasks[0].status == "")
        #expect(saved.tasks[0].summary == "A long thread")

        let oncall = try #require(fx.file("ticket-oncall"))
        #expect(oncall.tag.name == "Ticket Oncall")
        #expect(oncall.tasks[0].snippet == "Line one\nLine two")
        #expect(oncall.tasks[0].status == "Blocked")

        #expect(fx.count("SELECT COUNT(*) FROM sqlite_master WHERE name IN ('tasks', 'tags')") == 0)
        #expect(fx.count("SELECT COUNT(*) FROM sqlite_master WHERE name = 'checklist_edits'") == 1)
    }

    @Test func emptyTagsGetFiles() throws {
        let fx = try Fixture()
        fx.seed()
        _ = fx.run(today: today)
        let multiplier = try #require(fx.file("multiplier"))
        #expect(multiplier.tasks.isEmpty)
        #expect(multiplier.tag == SlackTag(id: "multiplier", name: "Multiplier", kind: .list, slackList: .none, reactions: ["chart"],
                                           columns: [], position: 3, builtin: false))
    }

    @Test func orphanTasksGetTheirOwnFile() throws {
        let fx = try Fixture()
        fx.seed()
        fx.exec("""
        INSERT INTO tasks (tag, channel_id, thread_ts, permalink, tagged, status, number)
        VALUES ('ghost', 'C09', '1733480009.000900', 'https://x.slack.com/archives/C09/p1733480009000900', '2026-12-04', 'Todo', 9)
        """)
        #expect(fx.run(today: today) == .migrated(tasks: 5, tags: 5))
        let ghost = try #require(fx.file("ghost"))
        #expect(ghost.tag == SlackTag(id: "ghost", name: "ghost", kind: .list, slackList: .none, reactions: [], columns: [], position: 4, builtin: false))
        #expect(ghost.tasks.map(\.threadTS) == ["1733480009.000900"])
        #expect(ghost.tasks[0].status == "Todo")
    }

    @Test func unnumberedTasksGetNextNumbersOldestTaggedFirst() {
        func task(_ thread: String, tagged: String, number: Int?) -> SlackTask {
            SlackTask(tag: "todo", channelID: "C01", threadTS: thread, permalink: "", channelName: nil, snippet: nil, replies: nil, repliesAtTag: nil,
                      lastReply: nil, tagged: tagged, synced: nil, status: "", archived: false, number: number)
        }
        let result = TaskMigration.numbered([task("a", tagged: "2026-12-03", number: nil), task("b", tagged: "2026-12-01", number: 5),
                                             task("c", tagged: "2026-12-02", number: nil)])
        #expect(result.map(\.number) == [7, 5, 6])
    }

    @Test func missingVaultKeepsTables() throws {
        let fx = try Fixture()
        fx.seed()
        guard case .skipped = fx.run(targetID: UUID().uuidString, today: today) else { Issue.record("expected skipped"); return }
        #expect(fx.taskRows == 4)

        try FileManager.default.removeItem(at: fx.vaultURL)
        guard case .skipped = fx.run(today: today) else { Issue.record("expected skipped"); return }
        #expect(fx.taskRows == 4)
        #expect(!FileManager.default.fileExists(atPath: fx.vaultURL.path))
    }

    @Test func failedWriteKeepsTables() throws {
        let fx = try Fixture()
        fx.seed()
        try FileManager.default.createDirectory(at: fx.tasksURL, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: fx.tasksURL.path)
        guard case .skipped = fx.run(today: today) else { Issue.record("expected skipped"); return }
        #expect(fx.taskRows == 4)
        #expect(fx.count("SELECT COUNT(*) FROM tags") == 4)
        #expect(fx.files().isEmpty)
    }

    @Test func existingFileAbortsAndIsLeftAlone() throws {
        let fx = try Fixture()
        fx.seed()
        try FileManager.default.createDirectory(at: fx.tasksURL, withIntermediateDirectories: true)
        let mine = fx.tasksURL.appendingPathComponent("todo.md")
        try "my own notes\n".write(to: mine, atomically: true, encoding: .utf8)
        guard case .skipped(let reason) = fx.run(today: today) else { Issue.record("expected skipped"); return }
        #expect(reason.contains("todo.md"))
        #expect(try String(contentsOf: mine, encoding: .utf8) == "my own notes\n")
        #expect(fx.files() == ["todo.md"])
        #expect(fx.taskRows == 4)
    }

    @Test func lossyRowAbortsWithoutDropping() throws {
        let fx = try Fixture()
        fx.seed()
        fx.exec("""
        INSERT INTO tasks (tag, channel_id, thread_ts, permalink, tagged, status, number, replies, replies_at_tag)
        VALUES ('saved', 'C05', '1733480005.000500', 'https://x.slack.com/archives/C05/p1733480005000500', '2026-12-04', '', 8, NULL, 3)
        """)
        guard case .skipped(let reason) = fx.run(today: today) else { Issue.record("expected skipped"); return }
        #expect(reason.contains("repliesAtTag"))
        #expect(fx.taskRows == 5)
        #expect(!FileManager.default.fileExists(atPath: fx.tasksURL.path), "the folder this run made is removed with its files")
    }

    @Test func multiLineSummaryAbortsWithoutDropping() throws {
        let fx = try Fixture()
        fx.seed()
        fx.exec("UPDATE tasks SET summary = 'First line' || char(10) || 'second line' WHERE thread_ts = '1733480000.123400'")
        guard case .skipped(let reason) = fx.run(today: today) else { Issue.record("expected skipped"); return }
        #expect(reason.contains("summary"))
        #expect(fx.taskRows == 4)
    }

    @Test func failureKeepsFilesItDidNotWrite() throws {
        let fx = try Fixture()
        fx.seed()
        fx.exec("UPDATE tasks SET next_action = 'Orphan next', summary = NULL WHERE thread_ts = '1733480000.123400'")
        try FileManager.default.createDirectory(at: fx.tasksURL, withIntermediateDirectories: true)
        let other = fx.tasksURL.appendingPathComponent("notes.md")
        try "keep me\n".write(to: other, atomically: true, encoding: .utf8)
        guard case .skipped = fx.run(today: today) else { Issue.record("expected skipped"); return }
        #expect(fx.files() == ["notes.md"])
        #expect(fx.taskRows == 4)
    }

    @Test func concurrentWriteBeforeDropKeepsTables() throws {
        let fx = try Fixture()
        fx.seed()
        let outcome = TaskMigration.run(dbPath: fx.dbPath, vaults: fx.vaults, targetID: fx.vault.id.uuidString, today: today) {
            fx.exec("""
            INSERT INTO tasks (tag, channel_id, thread_ts, permalink, tagged, status, number)
            VALUES ('saved', 'C06', '1733480006.000600', 'https://x.slack.com/archives/C06/p1733480006000600', '2026-12-06', '', 20)
            """)
        }
        guard case .skipped(let reason) = outcome else { Issue.record("expected skipped, got \(outcome)"); return }
        #expect(reason.contains("changed"))
        #expect(fx.taskRows == 5)
        #expect(fx.count("SELECT COUNT(*) FROM tags") == 4)
        #expect(!FileManager.default.fileExists(atPath: fx.tasksURL.path))
    }

    @Test func secondRunIsNothingToDo() throws {
        let fx = try Fixture()
        fx.seed()
        #expect(fx.run(today: today) == .migrated(tasks: 4, tags: 4))
        #expect(fx.run(today: today) == .nothingToDo)
        #expect(fx.files().count == 4)
    }

    @Test func missingDatabaseIsNothingToDo() throws {
        let fx = try Fixture()
        try FileManager.default.removeItem(atPath: fx.dbPath)
        #expect(fx.run(today: today) == .nothingToDo)
        #expect(!FileManager.default.fileExists(atPath: fx.dbPath))
    }

    @Test func databaseWithoutTaskTablesIsNothingToDo() throws {
        let fx = try Fixture()
        try FileManager.default.removeItem(atPath: fx.dbPath)
        _ = try SlackTaskStore(path: fx.dbPath)
        #expect(fx.run(today: today) == .nothingToDo)
        #expect(fx.files().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fx.dbPath + ".bak-2026-12-06"))
    }

    @Test func targetVaultBlocksTagFilesWhileRowsWait() throws {
        let fx = try Fixture()
        fx.seed()
        let id = fx.vault.id.uuidString
        #expect(TaskMigration.blocksTagFiles(in: fx.vaultURL, dbPath: fx.dbPath, vaults: fx.vaults, targetID: id))
        let other = fx.root.appendingPathComponent("other", isDirectory: true)
        #expect(!TaskMigration.blocksTagFiles(in: other, dbPath: fx.dbPath, vaults: fx.vaults, targetID: id))
        #expect(fx.run(today: today) == .migrated(tasks: 4, tags: 4))
        #expect(!TaskMigration.blocksTagFiles(in: fx.vaultURL, dbPath: fx.dbPath, vaults: fx.vaults, targetID: id))
    }

    @Test func targetVaultIsFreeWithoutRowsToMove() throws {
        let fx = try Fixture()
        let id = fx.vault.id.uuidString
        fx.exec("DELETE FROM tags")
        #expect(!TaskMigration.blocksTagFiles(in: fx.vaultURL, dbPath: fx.dbPath, vaults: fx.vaults, targetID: id))
        try FileManager.default.removeItem(atPath: fx.dbPath)
        _ = try SlackTaskStore(path: fx.dbPath)
        #expect(!TaskMigration.blocksTagFiles(in: fx.vaultURL, dbPath: fx.dbPath, vaults: fx.vaults, targetID: id))
        try FileManager.default.removeItem(atPath: fx.dbPath)
        #expect(!TaskMigration.blocksTagFiles(in: fx.vaultURL, dbPath: fx.dbPath, vaults: fx.vaults, targetID: id))
    }

    @Test func unreadableRowsStillBlockTheTargetVault() throws {
        let fx = try Fixture()
        fx.exec("UPDATE tags SET reactions = 'not json' WHERE id = 'todo'")
        #expect(TaskMigration.blocksTagFiles(in: fx.vaultURL, dbPath: fx.dbPath, vaults: fx.vaults, targetID: fx.vault.id.uuidString))
    }

    @Test func backupFileExists() throws {
        let fx = try Fixture()
        fx.seed()
        _ = fx.run(today: today)
        let backup = fx.dbPath + ".bak-2026-12-06"
        #expect(FileManager.default.fileExists(atPath: backup))
        #expect(fx.count("SELECT COUNT(*) FROM tasks", path: backup) == 4)
        #expect(fx.count("SELECT COUNT(*) FROM tags", path: backup) == 4)
    }

    @Test func vaultListDecodesWithoutLastOpened() throws {
        let list = try JSONDecoder().decode(VaultList.self, from: Data(#"{"vaults":[]}"#.utf8))
        #expect(list.lastOpened == nil)
        var next = VaultList()
        next.lastOpened = "4449187C-70AF-4702-B7D4-F734FE5217D1"
        let decoded = try JSONDecoder().decode(VaultList.self, from: JSONEncoder().encode(next))
        #expect(decoded.lastOpened == "4449187C-70AF-4702-B7D4-F734FE5217D1")
    }
}
