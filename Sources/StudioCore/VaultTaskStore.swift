import Foundation

public struct SlackStoreError: Error, LocalizedError {
    public let message: String
    public var errorDescription: String? { message }
}

/// The Slack tags and tasks of one vault: one `.sequence/tasks/<tag id>.md` file per tag.
public final class VaultTaskStore {
    /// What `add` did with a pasted link.
    public enum AddResult { case added, restored, exists }

    private let folder: URL
    private let fm = FileManager.default
    private let trash: (URL) throws -> Void

    /// A store over `<root>/.sequence/tasks`; `trash` removes a deleted tag's file.
    public init(root: URL, trash: @escaping (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) {
        folder = SequenceFolder.tasks(in: root)
        self.trash = trash
    }

    /// Whether the vault has a `.sequence/tasks/` folder.
    public var hasTasksFolder: Bool {
        var isDirectory: ObjCBool = false
        return fm.fileExists(atPath: folder.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// The latest modification date among the tag files, nil when there are none.
    public func version() -> Date? {
        files().compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }.max()
    }

    // MARK: Tags

    /// Every tag file with a `tag:` line, ordered by position then id.
    public func tags() throws -> [SlackTag] {
        try contents().map(\.tag).sorted { ($0.position, $0.id) < ($1.position, $1.id) }
    }

    /// Adds or updates a tag; a board tag always has the standard columns, a built-in tag keeps its kind and Slack list, a new tag goes last.
    public func saveTag(_ tag: SlackTag) throws {
        if let message = SlackTagRules.validate(name: tag.name, reactions: tag.reactions) { throw SlackStoreError(message: message) }
        let existing = try contents()
        if let current = existing.first(where: { $0.tag.id == tag.id })?.tag {
            var next = current
            next.name = tag.name
            next.kind = current.builtin ? current.kind : tag.kind
            next.reactions = tag.reactions
            next.columns = next.kind == .board ? SlackColumns.all : []
            try edit(tag.id, .setTag(next))
        } else {
            let id = SlackTagRules.slug(for: tag.id, existing: Set(files().map { $0.deletingPathExtension().lastPathComponent }))
            let position = (existing.map(\.tag.position).max() ?? -1) + 1
            let new = SlackTag(id: id, name: tag.name, kind: tag.kind, slackList: .none, reactions: tag.reactions,
                               columns: tag.kind == .board ? SlackColumns.all : [], position: position, builtin: false)
            try create(new)
        }
    }

    /// Moves a custom tag's file to the Trash.
    public func deleteTag(_ id: String) throws {
        guard let tag = try tags().first(where: { $0.id == id }) else { return }
        if tag.builtin { throw SlackStoreError(message: "\(tag.name) is built in and cannot be deleted.") }
        try trash(url(id))
    }

    /// Puts a tag at `position` and renumbers the others without gaps.
    public func moveTag(_ id: String, to position: Int) throws {
        let all = try tags()
        var ids = all.map(\.id)
        guard let from = ids.firstIndex(of: id) else { return }
        ids.remove(at: from)
        ids.insert(id, at: min(max(position, 0), ids.count))
        for (index, tagID) in ids.enumerated() {
            guard var tag = all.first(where: { $0.id == tagID }), tag.position != index else { continue }
            tag.position = index
            try edit(tagID, .setTag(tag))
        }
    }

    /// Writes the built-in Queue and Saved tag files that do not exist yet.
    public func createBuiltins() throws {
        let queue = SlackTag(id: "todo", name: "Queue", kind: .board, slackList: .todo, reactions: ["loading", "loading1"],
                             columns: SlackColumns.all, position: 0, builtin: true)
        let saved = SlackTag(id: "saved", name: "Saved", kind: .list, slackList: .saved, reactions: [], columns: [], position: 1, builtin: true)
        for tag in [queue, saved] where !fm.fileExists(atPath: url(tag.id).path) { try create(tag) }
    }

    // MARK: Tasks

    /// One tag's tasks in file order.
    public func tasks(tag: String, includeArchived: Bool) throws -> [SlackTask] {
        guard let text = try? String(contentsOf: url(tag), encoding: .utf8), let content = TaskFile.parse(text, id: tag) else { return [] }
        return content.tasks.filter { includeArchived || !$0.archived }
    }

    /// The tasks of several tags, one tag after another.
    public func tasks(tags: [String], includeArchived: Bool) throws -> [SlackTask] {
        try tags.flatMap { try tasks(tag: $0, includeArchived: includeArchived) }
    }

    /// Sets a task's status; `id` is `SlackTask.id`.
    public func setStatus(_ status: String, for id: String) throws {
        let (tag, channel, thread) = Self.split(id)
        try edit(tag, .setStatus(channel: channel, thread: thread, status: status))
    }

    /// Archives or restores a task; `id` is `SlackTask.id`.
    public func setArchived(_ archived: Bool, for id: String) throws {
        let (tag, channel, thread) = Self.split(id)
        try edit(tag, .setArchived(channel: channel, thread: thread, archived))
    }

    /// Adds a task for the linked thread, restoring it if archived; its number is the vault's highest plus one.
    public func add(_ link: SlackLink, tag: String, now: Date = Date()) throws -> AddResult {
        let all = try contents()
        guard let found = all.first(where: { $0.tag.id == tag }) else { throw SlackStoreError(message: "Unknown tag \"\(tag)\".") }
        if let task = found.tasks.first(where: { $0.channelID == link.channelID && $0.threadTS == link.rootTS }) {
            guard task.archived else { return .exists }
            try edit(tag, .setArchived(channel: task.channelID, thread: task.threadTS, false))
            return .restored
        }
        let number = (highestNumber() ?? 0) + 1
        let task = SlackTask(tag: tag, channelID: link.channelID, threadTS: link.rootTS, permalink: link.permalink, channelName: nil, snippet: nil,
                             replies: nil, repliesAtTag: nil, lastReply: nil, tagged: String(ISO8601DateFormatter().string(from: now).prefix(10)),
                             synced: nil, status: found.tag.kind == .list ? "" : SlackColumns.all[0], archived: false, number: number)
        try edit(tag, .append(task))
        return .added
    }

    // MARK: Files

    private func url(_ id: String) -> URL { folder.appendingPathComponent("\(id).md") }

    private func files() -> [URL] {
        ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .filter { $0.pathExtension == "md" }.sorted { $0.path < $1.path }
    }

    private func contents() throws -> [TaskFileContent] {
        files().compactMap { file in
            (try? String(contentsOf: file, encoding: .utf8)).flatMap { TaskFile.parse($0, id: file.deletingPathExtension().lastPathComponent) }
        }
    }

    private func highestNumber() -> Int? {
        var highest: Int?
        for file in files() {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            var fenced = false
            for line in text.components(separatedBy: .newlines) {
                if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { fenced.toggle(); continue }
                guard !fenced, line.hasPrefix("## #") else { continue }
                let digits = line.dropFirst(4).prefix { $0.isASCII && $0.isNumber }
                if let n = Int(digits) { highest = max(highest ?? n, n) }
            }
        }
        return highest
    }

    private func create(_ tag: SlackTag) throws {
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try TaskFile.render(tag: tag, tasks: []).write(to: url(tag.id), atomically: true, encoding: .utf8)
    }

    private func edit(_ id: String, _ op: TaskFileOp) throws {
        guard let text = try? String(contentsOf: url(id), encoding: .utf8) else { throw TaskFileError.notFound("Tag file \(id).md not found") }
        let next = try TaskFile.apply(op, to: text)
        if next != text { try next.write(to: url(id), atomically: true, encoding: .utf8) }
    }

    private static func split(_ id: String) -> (String, String, String) {
        let parts = id.split(separator: "/", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        return (parts.count > 0 ? parts[0] : "", parts.count > 1 ? parts[1] : "", parts.count > 2 ? parts[2] : "")
    }
}
