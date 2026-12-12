import Foundation
import Testing
@testable import StudioCore

@Suite final class SequenceFolderTests {
    let base = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("sequence-folder-\(UUID().uuidString)")
    let tagFile = "---\ntag: Queue\nkind: board\nslack_list: todo\n---\n\n## #1 A\n"
    let checklist = "---\nchecklist: true\n---\n# Trip\n- [ ] Socks\n"

    deinit { try? FileManager.default.removeItem(at: base) }

    func write(_ text: String, _ path: String) throws {
        let url = base.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    func read(_ path: String) -> String? { try? String(contentsOf: base.appendingPathComponent(path), encoding: .utf8) }
    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: base.appendingPathComponent(path).path) }

    @Test func movesSequenceFilesOutOfTheSidebar() throws {
        try write(tagFile, "tasks/todo.md")
        try write(checklist, "checklists/trip.md")
        try write("x", "tasks/.DS_Store")
        #expect(try SequenceFolder.migrate(root: base).isEmpty)
        #expect(read(".sequence/tasks/todo.md") == tagFile)
        #expect(read(".sequence/checklists/trip.md") == checklist)
        #expect(!exists("tasks") && !exists("checklists"))
        #expect(try LibraryScanner.scan(base).isEmpty)
        #expect(try VaultTaskStore(root: base).tags().map(\.id) == ["todo"])
        #expect(ChecklistStore.index(root: base).map(\.relPath) == [".sequence/checklists/trip.md"])
    }

    @Test func leavesTheUsersOwnFilesAlone() throws {
        try write("---\ntag: work\n---\n# Mine\n", "tasks/notes.md")
        try write("# Release\n- [ ] ship\n", "checklists/release.md")
        try write(tagFile, "service/tasks/todo.md")
        try write(checklist, "service/trip.md")
        #expect(try SequenceFolder.migrate(root: base).isEmpty)
        #expect(exists("tasks/notes.md") && exists("checklists/release.md"))
        #expect(exists("service/tasks/todo.md") && exists("service/trip.md"))
        #expect(!exists(".sequence"))
    }

    @Test func keepsAFolderThatStillHoldsUserFiles() throws {
        try write(tagFile, "tasks/todo.md")
        try write("{}", "tasks/data.json")
        _ = try SequenceFolder.migrate(root: base)
        #expect(!exists("tasks/todo.md") && exists("tasks/data.json"))
    }

    @Test func neverOverwritesAnExistingFile() throws {
        try write(tagFile, "tasks/todo.md")
        try write("newer", ".sequence/tasks/todo.md")
        #expect(try SequenceFolder.migrate(root: base) == ["tasks/todo.md"])
        #expect(read("tasks/todo.md") == tagFile && read(".sequence/tasks/todo.md") == "newer")
    }

    @Test func userTasksFolderIsNotReadAsTags() throws {
        try write("---\ntag: work\n---\n# Mine\n", "tasks/todo.md")
        let store = VaultTaskStore(root: base)
        try store.createBuiltins()
        #expect(try store.tags().map(\.id) == ["todo", "saved"])
        #expect(read("tasks/todo.md") == "---\ntag: work\n---\n# Mine\n")
    }
}
