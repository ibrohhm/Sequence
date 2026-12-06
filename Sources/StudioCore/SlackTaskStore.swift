import Foundation
import SQLite3

public struct SlackStoreError: Error, LocalizedError {
    public let message: String
    public var errorDescription: String? { message }
}

/// The Sequence database shared with the MCP server: the checklist edit log, and the legacy Slack tasks tables until they move to the vault.
public final class SlackTaskStore {
    public static let checklistEditsDDL = """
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
    """

    private enum Bind { case text(String), int(Int), null }
    private var db: OpaquePointer?

    public static func defaultPath() -> String {
        ProcessInfo.processInfo.environment["SEQUENCE_SLACK_DB"]
            ?? NSHomeDirectory() + "/Library/Application Support/Sequence/slack-tasks.db"
    }

    public init(path: String = SlackTaskStore.defaultPath()) throws {
        let folder = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        guard sqlite3_open(path, &db) == SQLITE_OK else { throw failure("Cannot open the Slack tasks database") }
        sqlite3_busy_timeout(db, 5000)
        try exec("PRAGMA journal_mode = WAL")
        try exec(Self.checklistEditsDDL)
    }

    deinit { sqlite3_close(db) }

    // MARK: Checklist edits

    /// Edits to one checklist file after `since`, oldest first.
    public func checklistEdits(vault: String, path: String, since: Date) throws -> [ChecklistEditRow] {
        let all = try rows("SELECT section, item, old_text, action, author, time FROM checklist_edits WHERE vault = ? AND path = ? ORDER BY id", [.text(vault), .text(path)]) { statement -> ChecklistEditRow? in
            func text(_ column: Int32) -> String? { sqlite3_column_text(statement, column).map { String(cString: $0) } }
            guard let time = text(5).flatMap(Self.parseTime) else { return nil }
            return ChecklistEditRow(section: text(0), item: text(1), oldText: text(2), action: text(3) ?? "", author: text(4) ?? "", time: time)
        }
        return all.compactMap { $0 }.filter { $0.time > since }
    }

    /// Records one checklist edit; the MCP server is the real writer.
    public func appendChecklistEdit(vault: String, path: String, row: ChecklistEditRow) throws {
        try run("INSERT INTO checklist_edits (vault, path, section, item, old_text, action, author, time) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                [.text(vault), .text(path), row.section.map(Bind.text) ?? .null, row.item.map(Bind.text) ?? .null, row.oldText.map(Bind.text) ?? .null,
                 .text(row.action), .text(row.author), .text(Self.timeFormatter.string(from: row.time))])
    }

    private static let timeFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static func parseTime(_ text: String) -> Date? {
        timeFormatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    // MARK: Migration to the vault

    /// Every tag row, for the one-time move to tag files (none when the table is absent); throws on a list column that is not a JSON string array.
    public func legacyTags() throws -> [SlackTag] {
        guard try hasTable("tags") else { return [] }
        let all = try rows("SELECT id, name, kind, slack_list, reactions, columns, position, builtin FROM tags ORDER BY position, id", []) { statement -> Result<SlackTag, SlackStoreError> in
            func text(_ column: Int32) -> String { sqlite3_column_text(statement, column).map { String(cString: $0) } ?? "" }
            guard let kind = SlackTagKind(rawValue: text(2)), let list = SlackList(rawValue: text(3)),
                  let reactions = Self.strictList(text(4)), let columns = Self.strictList(text(5)) else {
                return .failure(SlackStoreError(message: "Tag \(text(0)) has a value the migration cannot read"))
            }
            return .success(SlackTag(id: text(0), name: text(1), kind: kind, slackList: list, reactions: reactions, columns: columns,
                                     position: Int(sqlite3_column_int64(statement, 6)), builtin: sqlite3_column_int64(statement, 7) != 0))
        }
        return try all.map { try $0.get() }
    }

    /// Every task row of every tag (none when the table is absent), archived included, in insertion order; throws on a last reply or reactions value it cannot read.
    public func legacyTasks() throws -> [SlackTask] {
        guard try hasTable("tasks") else { return [] }
        let sql = """
        SELECT tag, channel_id, thread_ts, permalink, channel_name, snippet, replies, replies_at_tag, last_reply, tagged, synced, status, archived,
               summary, next_action, summary_replies, number, reactions
        FROM tasks ORDER BY rowid
        """
        let all = try rows(sql, []) { statement -> Result<SlackTask, SlackStoreError> in
            func text(_ column: Int32) -> String? {
                sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : sqlite3_column_text(statement, column).map { String(cString: $0) }
            }
            func int(_ column: Int32) -> Int? {
                sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(statement, column))
            }
            let id = "\(text(0) ?? "")/\(text(1) ?? "")/\(text(2) ?? "")"
            var lastReply: Date?
            if let raw = text(8), !raw.isEmpty {
                guard let date = ISO8601DateFormatter().date(from: raw) ?? Self.timeFormatter.date(from: raw) else {
                    return .failure(SlackStoreError(message: "Task \(id) has an unreadable last reply \(raw)"))
                }
                lastReply = date
            }
            var reactions: [String] = []
            if let raw = text(17) {
                guard let list = Self.strictList(raw) else { return .failure(SlackStoreError(message: "Task \(id) has unreadable reactions \(raw)")) }
                reactions = list
            }
            return .success(SlackTask(
                tag: text(0) ?? "", channelID: text(1) ?? "", threadTS: text(2) ?? "", permalink: text(3) ?? "", channelName: text(4), snippet: text(5),
                replies: int(6), repliesAtTag: int(7), lastReply: lastReply, tagged: text(9) ?? "", synced: text(10), status: text(11) ?? "",
                archived: (int(12) ?? 0) != 0, summary: text(13), nextAction: text(14), summaryReplies: int(15), number: int(16), reactions: reactions
            ))
        }
        return try all.map { try $0.get() }
    }

    /// Drops the `tasks` and `tags` tables in one transaction unless another connection committed since `dataVersion()` returned `version`; `checklist_edits` stays.
    public func dropTaskTables(unchangedSince version: Int) throws {
        try exec("BEGIN IMMEDIATE")
        do {
            if try dataVersion() != version { throw SlackStoreError(message: "The tasks database changed during the migration") }
            try exec("DROP TABLE IF EXISTS tasks")
            try exec("DROP TABLE IF EXISTS tags")
            try exec("COMMIT")
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    private func hasTable(_ name: String) throws -> Bool {
        !(try rows("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", [.text(name)]) { _ in true }).isEmpty
    }

    private static func strictList(_ text: String) -> [String]? {
        text.isEmpty ? [] : try? JSONDecoder().decode([String].self, from: Data(text.utf8))
    }

    public func dataVersion() throws -> Int {
        try rows("PRAGMA data_version", []) { Int(sqlite3_column_int64($0, 0)) }.first ?? 0
    }

    // MARK: Plumbing

    private func failure(_ prefix: String) -> SlackStoreError {
        SlackStoreError(message: "\(prefix): \(db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error")")
    }

    private func exec(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw failure("Database error") }
    }

    private func run(_ sql: String, _ binds: [Bind]) throws {
        _ = try rows(sql, binds) { _ in () }
    }

    private func rows<T>(_ sql: String, _ binds: [Bind], _ read: (OpaquePointer) -> T) throws -> [T] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw failure("Database error") }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, bind) in binds.enumerated() {
            switch bind {
            case .text(let value): sqlite3_bind_text(statement, Int32(index + 1), value, -1, transient)
            case .int(let value): sqlite3_bind_int64(statement, Int32(index + 1), Int64(value))
            case .null: sqlite3_bind_null(statement, Int32(index + 1))
            }
        }
        var result: [T] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: result.append(read(statement))
            case SQLITE_DONE: return result
            default: throw failure("Database error")
            }
        }
    }
}

/// One row of the checklist edit log; `item` is nil for section edits.
public struct ChecklistEditRow: Equatable, Sendable {
    public var section: String?
    public var item: String?
    public var oldText: String?
    public var action: String
    public var author: String
    public var time: Date
    public init(section: String?, item: String?, oldText: String?, action: String, author: String, time: Date) {
        self.section = section; self.item = item; self.oldText = oldText; self.action = action; self.author = author; self.time = time
    }
}
