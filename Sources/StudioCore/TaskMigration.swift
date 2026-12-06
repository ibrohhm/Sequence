import Foundation
import SQLite3

/// One-time move of the Slack tasks database's tags and tasks into `<vault>/tasks/<tag id>.md`.
public enum TaskMigration {
    public enum Outcome: Equatable {
        case nothingToDo
        case migrated(tasks: Int, tags: Int)
        case skipped(reason: String)
    }

    struct Planned {
        let tag: SlackTag
        let tasks: [SlackTask]
    }

    /// Backs up the database, writes one file per tag into the target vault, checks each file against the rows, then drops the tables.
    public static func run(dbPath: String, vaults: VaultList, targetID: String, today: Date) -> Outcome {
        run(dbPath: dbPath, vaults: vaults, targetID: targetID, today: today, beforeDrop: {})
    }

    /// `beforeDrop` runs after the files are verified, just before the drop; tests write to the database there.
    static func run(dbPath: String, vaults: VaultList, targetID: String, today: Date, beforeDrop: () -> Void) -> Outcome {
        let fm = FileManager.default
        guard fm.fileExists(atPath: dbPath) else { return .nothingToDo }
        let store: SlackTaskStore, tags: [SlackTag], tasks: [SlackTask], version: Int
        do {
            store = try SlackTaskStore(path: dbPath)
            version = try store.dataVersion()
            tags = try store.legacyTags()
            tasks = try store.legacyTasks()
        } catch {
            return .skipped(reason: "Cannot read the tasks database: \(error.localizedDescription)")
        }
        guard !tags.isEmpty || !tasks.isEmpty else { return .nothingToDo }
        guard let vault = vaults.vaults.first(where: { $0.id.uuidString.caseInsensitiveCompare(targetID) == .orderedSame }) else {
            return .skipped(reason: "Vault \(targetID) is not in the vault list")
        }
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: vault.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return .skipped(reason: "Vault folder \(vault.path) is missing")
        }

        let files = plan(tags: tags, tasks: numbered(tasks))
        if let bad = files.first(where: { !isFileName($0.tag.id) }) { return .skipped(reason: "Tag id \"\(bad.tag.id)\" cannot be a file name") }
        let folder = vault.url.appendingPathComponent("tasks", isDirectory: true)
        let url = { (id: String) in folder.appendingPathComponent("\(id).md") }
        if let clash = files.first(where: { fm.fileExists(atPath: url($0.tag.id).path) }) {
            return .skipped(reason: "tasks/\(clash.tag.id).md already exists")
        }
        if let failure = backup(dbPath, to: dbPath + ".bak-" + day(today)) { return .skipped(reason: failure) }

        let madeFolder = !fm.fileExists(atPath: folder.path)
        var written: [URL] = []
        func undo(_ reason: String) -> Outcome {
            for file in written { try? fm.removeItem(at: file) }
            if madeFolder, (try? fm.contentsOfDirectory(atPath: folder.path))?.isEmpty == true { try? fm.removeItem(at: folder) }
            return .skipped(reason: reason)
        }
        if madeFolder {
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: false)
            } catch {
                return .skipped(reason: "Cannot create tasks/: \(error.localizedDescription)")
            }
        }
        for file in files {
            let target = url(file.tag.id)
            do {
                try Data(TaskFile.render(tag: file.tag, tasks: file.tasks).utf8).write(to: target, options: .withoutOverwriting)
            } catch {
                // A file that appeared since the check is not ours; anything else may be our partial write.
                if (error as? CocoaError)?.code != .fileWriteFileExists { written.append(target) }
                return undo("Cannot write tasks/\(file.tag.id).md: \(error.localizedDescription)")
            }
            written.append(target)
        }
        for file in files {
            if let mismatch = verify(file, at: url(file.tag.id)) { return undo(mismatch) }
        }
        beforeDrop()
        do {
            try store.dropTaskTables(unchangedSince: version)
        } catch {
            return undo("Cannot drop the old tables: \(error.localizedDescription)")
        }
        return .migrated(tasks: tasks.count, tags: files.count)
    }

    /// Whether `root` is the target vault while the database still holds rows to move (or rows it cannot read); a tag file written there first would block the move.
    public static func blocksTagFiles(in root: URL, dbPath: String, vaults: VaultList, targetID: String) -> Bool {
        guard let vault = vaults.vaults.first(where: { $0.id.uuidString.caseInsensitiveCompare(targetID) == .orderedSame }),
              vault.url.standardizedFileURL.path == root.standardizedFileURL.path,
              FileManager.default.fileExists(atPath: dbPath) else { return false }
        do {
            let store = try SlackTaskStore(path: dbPath)
            return try !store.legacyTags().isEmpty || !store.legacyTasks().isEmpty
        } catch {
            return true
        }
    }

    /// Gives each task without a number the next one after the highest, oldest tagged first.
    static func numbered(_ tasks: [SlackTask]) -> [SlackTask] {
        var result = tasks
        var next = tasks.compactMap(\.number).max() ?? 0
        let missing = result.indices.filter { result[$0].number == nil }.sorted { (result[$0].tagged, $0) < (result[$1].tagged, $1) }
        for index in missing {
            next += 1
            result[index].number = next
        }
        return result
    }

    /// One file per tag row, then one per tag id that only tasks name, as a list placed after the others.
    static func plan(tags: [SlackTag], tasks: [SlackTask]) -> [Planned] {
        var all = tags
        var position = (tags.map(\.position).max() ?? -1) + 1
        for task in tasks where !all.contains(where: { $0.id == task.tag }) {
            all.append(SlackTag(id: task.tag, name: task.tag, kind: .list, slackList: .none, reactions: [], columns: [], position: position, builtin: false))
            position += 1
        }
        return all.map { tag in Planned(tag: tag, tasks: tasks.filter { $0.tag == tag.id }) }
    }

    private static func isFileName(_ id: String) -> Bool {
        !id.isEmpty && !id.hasPrefix(".") && !id.contains("/") && !id.contains("\0")
    }

    private static func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func backup(_ path: String, to target: String) -> String? {
        var source: OpaquePointer?, destination: OpaquePointer?
        defer {
            sqlite3_close(source)
            sqlite3_close(destination)
        }
        guard sqlite3_open_v2(path, &source, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, sqlite3_open(target, &destination) == SQLITE_OK,
              let job = sqlite3_backup_init(destination, "main", source, "main") else {
            return "Cannot back up the tasks database to \(target)"
        }
        sqlite3_busy_timeout(source, 5000)
        let step = sqlite3_backup_step(job, -1)
        sqlite3_backup_finish(job)
        return step == SQLITE_DONE ? nil : "Cannot back up the tasks database: \(String(cString: sqlite3_errstr(step)))"
    }

    /// The first difference between a written file and the rows it came from, nil when it reads back the same.
    private static func verify(_ file: Planned, at url: URL) -> String? {
        let name = "tasks/\(file.tag.id).md"
        guard let text = try? String(contentsOf: url, encoding: .utf8), let content = TaskFile.parse(text, id: file.tag.id) else {
            return "\(name) does not read back"
        }
        if let field = difference(file.tag, content.tag) { return "\(name): tag \(field) does not read back" }
        if !content.unreadable.isEmpty { return "\(name) has a task block that does not read back" }
        if content.tasks.count != file.tasks.count { return "\(name) reads back \(content.tasks.count) tasks, expected \(file.tasks.count)" }
        for task in file.tasks {
            guard let back = content.tasks.first(where: { $0.id == task.id }) else { return "\(name): task \(task.id) does not read back" }
            if let field = difference(task, back) { return "\(name): task #\(task.number ?? 0) \(field) does not read back" }
        }
        return nil
    }

    private static func difference(_ a: SlackTag, _ b: SlackTag) -> String? {
        let checks: [(String, Bool)] = [
            ("name", a.name == b.name), ("kind", a.kind == b.kind), ("slack_list", a.slackList == b.slackList), ("reactions", a.reactions == b.reactions),
            ("columns", a.columns == b.columns), ("position", a.position == b.position), ("builtin", a.builtin == b.builtin),
        ]
        return checks.first { !$0.1 }?.0
    }

    /// Empty text and no text are the same value: the file writes neither.
    private static func same(_ a: String?, _ b: String?) -> Bool { (a ?? "") == (b ?? "") }

    private static func difference(_ a: SlackTask, _ b: SlackTask) -> String? {
        let checks: [(String, Bool)] = [
            ("number", a.number == b.number), ("channelID", a.channelID == b.channelID), ("threadTS", a.threadTS == b.threadTS),
            ("permalink", a.permalink == b.permalink), ("channelName", same(a.channelName, b.channelName)), ("snippet", same(a.snippet, b.snippet)),
            ("status", a.status == b.status), ("archived", a.archived == b.archived), ("tagged", a.tagged == b.tagged), ("synced", same(a.synced, b.synced)),
            ("replies", a.replies == b.replies), ("repliesAtTag", a.repliesAtTag == b.repliesAtTag), ("summaryReplies", a.summaryReplies == b.summaryReplies),
            ("lastReply", a.lastReply == b.lastReply), ("reactions", a.reactions == b.reactions), ("summary", same(a.summary, b.summary)),
            ("nextAction", same(a.nextAction, b.nextAction)),
        ]
        return checks.first { !$0.1 }?.0
    }
}
