import Foundation
import SQLite3
import Testing
@testable import StudioCore

@Suite struct SlackTaskStoreTests {

    func tempPath() -> String {
        NSTemporaryDirectory() + "slack-\(UUID().uuidString)/nested/slack-tasks.db"
    }

    /// Plays the part of the sync tool: a second connection to the same file.
    func raw(_ path: String, _ sql: String) {
        var db: OpaquePointer?
        sqlite3_open(path, &db)
        sqlite3_busy_timeout(db, 5000)
        sqlite3_exec(db, sql, nil, nil, nil)
        sqlite3_close(db)
    }

    func rawText(_ path: String, _ sql: String) -> String {
        var db: OpaquePointer?
        sqlite3_open(path, &db)
        defer { sqlite3_close(db) }
        var statement: OpaquePointer?
        sqlite3_prepare_v2(db, sql, -1, &statement, nil)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW, let text = sqlite3_column_text(statement, 0) else { return "" }
        return String(cString: text)
    }

    @Test func initCreatesTheFileWithoutTaskTables() throws {
        let path = tempPath()
        _ = try SlackTaskStore(path: path)
        #expect(FileManager.default.fileExists(atPath: path))
        #expect(rawText(path, "PRAGMA journal_mode") == "wal")
        #expect(rawText(path, "SELECT group_concat(name) FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'") == "checklist_edits")
    }

    @Test func legacyReadersTreatAbsentTablesAsEmpty() throws {
        let store = try SlackTaskStore(path: tempPath())
        #expect(try store.legacyTags().isEmpty)
        #expect(try store.legacyTasks().isEmpty)
    }

    @Test func legacyReadersReadTheTablesAnOlderBuildLeft() throws {
        let path = tempPath()
        LegacySlackSchema.create(at: path)
        raw(path, "INSERT INTO tasks (tag, channel_id, thread_ts, permalink, tagged, status, number) VALUES ('todo','C','1.1','p','2026-11-15','Todo',1)")
        let store = try SlackTaskStore(path: path)
        #expect(try store.legacyTags().map(\.id) == ["todo", "saved"])
        #expect(try store.legacyTasks().map(\.id) == ["todo/C/1.1"])
    }

    @Test func dataVersionChangesWhenAnotherConnectionWrites() throws {
        let path = tempPath()
        let store = try SlackTaskStore(path: path)
        let before = try store.dataVersion()
        raw(path, "INSERT INTO checklist_edits (vault, path, action, author, time) VALUES ('v','a.md','added','claude','2026-11-22T10:00:00Z')")
        #expect(try store.dataVersion() != before)
    }

    @Test func defaultPathHonoursTheEnvOverride() {
        let saved = ProcessInfo.processInfo.environment["SEQUENCE_SLACK_DB"]
        defer { if let saved { setenv("SEQUENCE_SLACK_DB", saved, 1) } else { unsetenv("SEQUENCE_SLACK_DB") } }
        setenv("SEQUENCE_SLACK_DB", "/tmp/custom.db", 1)
        #expect(SlackTaskStore.defaultPath() == "/tmp/custom.db")
        unsetenv("SEQUENCE_SLACK_DB")
        #expect(SlackTaskStore.defaultPath().hasSuffix("Application Support/Sequence/slack-tasks.db"))
    }

    @Test func editsTableCreatedOnOldDatabase() throws {
        let path = tempPath()
        LegacySlackSchema.create(at: path)
        let store = try SlackTaskStore(path: path)
        #expect(rawText(path, "PRAGMA user_version") == "6")
        #expect(rawText(path, "SELECT COUNT(*) FROM tags") == "2")
        #expect(try store.checklistEdits(vault: "v", path: "a.md", since: .distantPast).isEmpty)
        _ = try SlackTaskStore(path: path)
    }

    @Test func editsFilteredBySinceAndPath() throws {
        let store = try SlackTaskStore(path: tempPath())
        func row(_ item: String, _ at: Date) -> ChecklistEditRow {
            ChecklistEditRow(section: "Pack", item: item, oldText: nil, action: "added", author: "claude", time: at)
        }
        let t0 = Date(timeIntervalSince1970: 1_800_000_000.25)
        try store.appendChecklistEdit(vault: "v", path: "a.md", row: row("old", t0))
        try store.appendChecklistEdit(vault: "v", path: "a.md", row: row("new", t0.addingTimeInterval(60)))
        try store.appendChecklistEdit(vault: "v", path: "b.md", row: row("other", t0.addingTimeInterval(60)))
        try store.appendChecklistEdit(vault: "w", path: "a.md", row: row("elsewhere", t0.addingTimeInterval(60)))
        let rows = try store.checklistEdits(vault: "v", path: "a.md", since: t0.addingTimeInterval(1))
        #expect(rows.map(\.item) == ["new"])
        #expect(try store.checklistEdits(vault: "v", path: "a.md", since: .distantPast).map(\.item) == ["old", "new"])
        #expect(try store.checklistEdits(vault: "v", path: "a.md", since: .distantPast)[0].time == t0)
    }

    @Test func editsParseTimesWithoutFractionalSeconds() throws {
        let path = tempPath()
        let store = try SlackTaskStore(path: path)
        raw(path, "INSERT INTO checklist_edits (vault, path, section, item, old_text, action, author, time) VALUES ('v','a.md',NULL,'x',NULL,'added','claude','2026-11-22T10:00:00Z'), ('v','a.md',NULL,'y',NULL,'added','claude','2026-11-22T10:00:01.500Z');")
        let rows = try store.checklistEdits(vault: "v", path: "a.md", since: .distantPast)
        #expect(rows.map(\.item) == ["x", "y"])
        #expect(rows[1].time.timeIntervalSince(rows[0].time) == 1.5)
    }
}
