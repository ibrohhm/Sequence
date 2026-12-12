import Foundation
import Testing
@testable import StudioCore

@Suite final class VaultTaskStoreTests {
    let base = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("vault-tests-\(UUID().uuidString)")

    deinit { try? FileManager.default.removeItem(at: base) }

    let now = ISO8601DateFormatter().date(from: "2026-12-06T10:00:00Z")!
    let rootLink = SlackLink.parse("https://amartha.slack.com/archives/C07R08WFC81/p1794536057965929")!
    let otherLink = SlackLink.parse("https://amartha.slack.com/archives/C07R08WFC81/p1794545000000200")!

    func vault() throws -> URL {
        let url = base.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func tag(_ id: String, name: String? = nil, kind: SlackTagKind = .board, position: Int = 0) -> SlackTag {
        SlackTag(id: id, name: name ?? id, kind: kind, slackList: .none, reactions: ["eyes"], columns: kind == .board ? SlackColumns.all : [], position: position, builtin: false)
    }

    func write(_ root: URL, _ id: String, _ text: String) throws {
        let folder = root.appendingPathComponent(".sequence/tasks")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try text.write(to: folder.appendingPathComponent("\(id).md"), atomically: true, encoding: .utf8)
    }

    func read(_ root: URL, _ id: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(".sequence/tasks/\(id).md"), encoding: .utf8)
    }

    func block(number: Int, thread: String, status: String = "Todo") -> String {
        "\n## #\(number) Thread \(thread)\n- link: https://x/\(thread)\n- channel: C1\n- thread: \(thread)\n- status: \(status)\n- archived: false\n- tagged: 2026-12-01\n"
    }

    @Test func noFolderMeansNoTags() throws {
        let store = VaultTaskStore(root: try vault())
        #expect(!store.hasTasksFolder)
        #expect(try store.tags().isEmpty)
        #expect(try store.tasks(tag: "todo", includeArchived: true).isEmpty)
        #expect(store.version() == nil)
    }

    @Test func tagsComeFromFilesInPositionOrder() throws {
        let root = try vault()
        let store = VaultTaskStore(root: root)
        try write(root, "b", TaskFile.render(tag: tag("b", position: 1), tasks: []))
        try write(root, "a", TaskFile.render(tag: tag("a", position: 1), tasks: []))
        try write(root, "z", TaskFile.render(tag: tag("z", position: 0), tasks: []))
        try write(root, "notes", "no front matter\n")
        #expect(try store.tags().map(\.id) == ["z", "a", "b"])
    }

    @Test func saveNewTagWritesSluggedFile() throws {
        let root = try vault()
        let store = VaultTaskStore(root: root)
        try store.saveTag(tag("first"))
        try store.saveTag(tag("Ticket Oncall", name: "Ticket Oncall"))
        let tags = try store.tags()
        #expect(tags.map(\.id) == ["first", "ticket-oncall"])
        #expect(tags[1].position == 1 && tags[1].columns == SlackColumns.all && !tags[1].builtin && tags[1].slackList == .none)
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(".sequence/tasks/ticket-oncall.md").path))
    }

    @Test func saveTagRejectsInvalidInput() throws {
        let store = VaultTaskStore(root: try vault())
        var unnamed = tag("x")
        unnamed.name = "  "
        #expect(throws: SlackStoreError.self) { try store.saveTag(unnamed) }
        #expect(!store.hasTasksFolder)
    }

    @Test func savingExistingTagKeepsTasksAndBuiltinSettings() throws {
        let root = try vault()
        let store = VaultTaskStore(root: root)
        try store.createBuiltins()
        _ = try store.add(rootLink, tag: "todo", now: now)
        var queue = try #require(try store.tags().first)
        queue.kind = .list
        queue.slackList = .none
        queue.name = "Mine"
        queue.columns = ["A"]
        try store.saveTag(queue)
        let saved = try #require(try store.tags().first)
        #expect(saved.kind == .board && saved.slackList == .todo && saved.name == "Mine" && saved.columns == SlackColumns.all && saved.builtin)
        #expect(try store.tasks(tag: "todo", includeArchived: true).count == 1)
    }

    @Test func deleteTagTrashesFileAndRefusesBuiltin() throws {
        let root = try vault()
        var trashed: [String] = []
        let store = VaultTaskStore(root: root, trash: { trashed.append($0.lastPathComponent) })
        try store.createBuiltins()
        try store.saveTag(tag("review"))
        try store.deleteTag("review")
        #expect(trashed == ["review.md"])
        #expect(throws: SlackStoreError.self) { try store.deleteTag("todo") }
        try store.deleteTag("missing")
        #expect(trashed == ["review.md"])
    }

    @Test func moveTagReordersWithoutGaps() throws {
        let root = try vault()
        let store = VaultTaskStore(root: root)
        try store.createBuiltins()
        try store.saveTag(tag("review"))
        try store.moveTag("review", to: 0)
        let tags = try store.tags()
        #expect(tags.map(\.id) == ["review", "todo", "saved"])
        #expect(tags.map(\.position) == [0, 1, 2])
        try store.moveTag("review", to: 99)
        #expect(try store.tags().map(\.id) == ["todo", "saved", "review"])
    }

    @Test func numbersAreUniqueAcrossTagFiles() throws {
        let root = try vault()
        try write(root, "a", TaskFile.render(tag: tag("a"), tasks: []))
        try write(root, "b", TaskFile.render(tag: tag("b", position: 1), tasks: []) + block(number: 7, thread: "7.7"))
        let store = VaultTaskStore(root: root)
        #expect(try store.add(rootLink, tag: "a", now: now) == .added)
        let added = try #require(try store.tasks(tag: "a", includeArchived: false).first)
        #expect(added.number == 8 && added.tagged == "2026-12-06" && added.status == "Todo" && added.permalink == rootLink.permalink)
        #expect(try store.add(otherLink, tag: "b", now: now) == .added)
        #expect(try store.tasks(tag: "b", includeArchived: false).compactMap(\.number) == [7, 9])
    }

    @Test func addToListTagHasNoStatusAndUnknownTagThrows() throws {
        let root = try vault()
        let store = VaultTaskStore(root: root)
        try store.saveTag(tag("links", kind: .list))
        _ = try store.add(rootLink, tag: "links", now: now)
        #expect(try store.tasks(tag: "links", includeArchived: false).first?.status == "")
        #expect(throws: SlackStoreError.self) { try store.add(rootLink, tag: "nope", now: now) }
    }

    @Test func addExistingThreadReturnsExisting() throws {
        let root = try vault()
        let store = VaultTaskStore(root: root)
        try store.saveTag(tag("a"))
        #expect(try store.add(rootLink, tag: "a", now: now) == .added)
        #expect(try store.add(rootLink, tag: "a", now: now) == .exists)
        let id = try #require(try store.tasks(tag: "a", includeArchived: false).first).id
        try store.setArchived(true, for: id)
        #expect(try store.tasks(tag: "a", includeArchived: false).isEmpty)
        #expect(try store.tasks(tag: "a", includeArchived: true).count == 1)
        #expect(try store.add(rootLink, tag: "a", now: now) == .restored)
        #expect(try store.tasks(tag: "a", includeArchived: false).count == 1)
    }

    @Test func tasksOfSeveralTagsComeTagAfterTag() throws {
        let root = try vault()
        let store = VaultTaskStore(root: root)
        try store.saveTag(tag("a"))
        try store.saveTag(tag("b"))
        _ = try store.add(rootLink, tag: "b", now: now)
        _ = try store.add(otherLink, tag: "a", now: now)
        #expect(try store.tasks(tags: ["b", "a"], includeArchived: false).map(\.tag) == ["b", "a"])
    }

    @Test func setStatusChangesTheLineAndThrowsForMissingTask() throws {
        let root = try vault()
        let store = VaultTaskStore(root: root)
        try store.saveTag(tag("a"))
        _ = try store.add(rootLink, tag: "a", now: now)
        let id = try #require(try store.tasks(tag: "a", includeArchived: false).first).id
        try store.setStatus("Done", for: id)
        #expect(try store.tasks(tag: "a", includeArchived: false).first?.status == "Done")
        #expect(throws: TaskFileError.self) { try store.setStatus("Done", for: "a/C9/1.1") }
    }

    @Test func writesReReadTheFile() throws {
        let root = try vault()
        let store = VaultTaskStore(root: root)
        try write(root, "a", TaskFile.render(tag: tag("a"), tasks: []) + block(number: 1, thread: "1.1") + block(number: 2, thread: "2.2"))
        _ = try store.tasks(tag: "a", includeArchived: true)
        let edited = try read(root, "a").replacingOccurrences(of: "## #2 Thread 2.2", with: "## #2 Thread 2.2 renamed by hand")
        try edited.write(to: root.appendingPathComponent(".sequence/tasks/a.md"), atomically: true, encoding: .utf8)
        try store.setStatus("Done", for: "a/C1/1.1")
        let again = try read(root, "a").replacingOccurrences(of: "- tagged: 2026-12-01\n\n## #2", with: "- tagged: 2026-12-01\n- note: typed\n\n## #2")
        try again.write(to: root.appendingPathComponent(".sequence/tasks/a.md"), atomically: true, encoding: .utf8)
        try store.setArchived(true, for: "a/C1/2.2")
        let text = try read(root, "a")
        #expect(text.contains("renamed by hand") && text.contains("- note: typed") && text.contains("- status: Done"))
        #expect(try store.tasks(tag: "a", includeArchived: false).count == 1)
    }

    @Test func createBuiltinsWritesQueueAndSaved() throws {
        let root = try vault()
        let store = VaultTaskStore(root: root)
        try store.createBuiltins()
        #expect(store.hasTasksFolder)
        let tags = try store.tags()
        #expect(tags[0] == SlackTag(id: "todo", name: "Queue", kind: .board, slackList: .todo, reactions: ["loading", "loading1"],
                                    columns: SlackColumns.all, position: 0, builtin: true))
        #expect(tags[1] == SlackTag(id: "saved", name: "Saved", kind: .list, slackList: .saved, reactions: [], columns: [], position: 1, builtin: true))
        try store.createBuiltins()
        #expect(try store.tags() == tags)
    }

    @Test func unknownStatusIsKept() throws {
        let root = try vault()
        try write(root, "a", TaskFile.render(tag: tag("a"), tasks: []) + block(number: 1, thread: "1.1", status: "Waiting"))
        let task = try #require(try VaultTaskStore(root: root).tasks(tag: "a", includeArchived: false).first)
        #expect(task.status == "Waiting")
        #expect(SlackColumns.canonical(task.status) == nil)
    }

    @Test func versionIsLatestModificationDate() throws {
        let root = try vault()
        let store = VaultTaskStore(root: root)
        try write(root, "a", TaskFile.render(tag: tag("a"), tasks: []))
        try write(root, "b", TaskFile.render(tag: tag("b"), tasks: []))
        let old = Date(timeIntervalSince1970: 1_000_000), late = Date(timeIntervalSince1970: 2_000_000)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: root.appendingPathComponent(".sequence/tasks/a.md").path)
        try FileManager.default.setAttributes([.modificationDate: late], ofItemAtPath: root.appendingPathComponent(".sequence/tasks/b.md").path)
        #expect(store.version() == late)
    }

    @Test func newTagNeverOverwritesAHandWrittenFile() throws {
        let root = try vault()
        try write(root, "notes", "my notes, no tag line\n")
        let store = VaultTaskStore(root: root)
        try store.saveTag(tag("notes"))
        #expect(try read(root, "notes") == "my notes, no tag line\n")
        #expect(try store.tags().map(\.id) == ["notes-2"])
    }

    @Test func numbersCountUnreadableBlocks() throws {
        let root = try vault()
        try write(root, "a", TaskFile.render(tag: tag("a"), tasks: []) + "\n## #9 Broken\n- channel: C1\n\n```\n## #50 in fence\n```\n")
        let store = VaultTaskStore(root: root)
        #expect(try store.add(rootLink, tag: "a", now: now) == .added)
        #expect(try store.tasks(tag: "a", includeArchived: false).first?.number == 10)
    }
}
