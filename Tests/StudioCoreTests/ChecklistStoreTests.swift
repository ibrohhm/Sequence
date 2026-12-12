import Testing
import Foundation
@testable import StudioCore

struct ChecklistStoreTests {
    func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cl-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @discardableResult
    func write(_ text: String, _ path: String, in root: URL, modified: Date? = nil) throws -> URL {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        if let modified { try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path) }
        return url
    }

    let doc = "---\nchecklist: true\n---\n# Trip\n\n## Pack\n- [ ] Socks\n- [x] Hat\n"

    @Test func indexFindsOnlyChecklistsNewestFirst() throws {
        let root = try makeRoot()
        try write(doc, "checklists/old.md", in: root, modified: Date(timeIntervalSince1970: 1000))
        try write(doc, "new.md", in: root, modified: Date(timeIntervalSince1970: 2000))
        try write("# Plain\n- [ ] not a checklist\n", "plain.md", in: root)
        let entries = ChecklistStore.index(root: root)
        #expect(entries.map(\.relPath) == ["new.md", "checklists/old.md"])
        #expect(entries[0].checklist.title == "Trip" && entries[0].checklist.total == 2)
        #expect(entries[0].modified == Date(timeIntervalSince1970: 2000))
    }

    @Test func indexSkipsHiddenFolders() throws {
        let root = try makeRoot()
        try write(doc, ".hidden/a.md", in: root)
        try write(doc, "seen.md", in: root)
        #expect(ChecklistStore.index(root: root).map(\.relPath) == ["seen.md"])
    }

    @Test func indexIgnoresFrontMatterBeyondFirst4096Bytes() throws {
        let root = try makeRoot()
        try write(String(repeating: "x", count: 5000) + "\n---\nchecklist: true\n---\n", "late.md", in: root)
        #expect(ChecklistStore.index(root: root).isEmpty)
    }

    @Test func applyWritesOnlyChangedLine() throws {
        let root = try makeRoot()
        let url = try write(doc, "a.md", in: root)
        let updated = try ChecklistStore.apply(.setChecked(ItemRef(section: "Pack", item: "Socks"), true), at: url)
        #expect(updated.done == 2)
        #expect(try String(contentsOf: url, encoding: .utf8) == doc.replacingOccurrences(of: "- [ ] Socks", with: "- [x] Socks"))
    }

    @Test func missingTargetLeavesFileUntouched() throws {
        let root = try makeRoot()
        let url = try write(doc, "a.md", in: root, modified: Date(timeIntervalSince1970: 1000))
        let before = try Data(contentsOf: url)
        #expect(throws: ChecklistError.self) {
            try ChecklistStore.apply(.setChecked(ItemRef(section: "Pack", item: "Gone"), true), at: url)
        }
        #expect(try Data(contentsOf: url) == before)
        let mtime = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        #expect(mtime == Date(timeIntervalSince1970: 1000))
    }

    @Test func applyFindsItemAfterExternalEdit() throws {
        let root = try makeRoot()
        let url = try write(doc, "a.md", in: root)
        try (doc + "- [ ] Shoes\n").replacingOccurrences(of: "# Trip", with: "# Trip 2").write(to: url, atomically: true, encoding: .utf8)
        let updated = try ChecklistStore.apply(.setChecked(ItemRef(section: "Pack", item: "Shoes"), true), at: url)
        #expect(updated.title == "Trip 2" && updated.done == 2)
    }

    @Test func createAvoidsClash() throws {
        let root = try makeRoot()
        let first = try ChecklistStore.create(title: "Weekly Plan", root: root)
        let second = try ChecklistStore.create(title: "Weekly Plan", root: root)
        let third = try ChecklistStore.create(title: "Weekly Plan", root: root)
        #expect(["weekly-plan.md", "weekly-plan-2.md", "weekly-plan-3.md"] == [first, second, third].map(\.lastPathComponent))
        #expect(first.path == root.appendingPathComponent(".sequence/checklists/weekly-plan.md").path)
        let text = try String(contentsOf: first, encoding: .utf8)
        #expect(Checklist.isChecklist(text) && Checklist.parse(text, fileStem: "x").title == "Weekly Plan")
    }

    @Test func nonUTF8FileIsSkippedAndNeverRewritten() throws {
        let root = try makeRoot()
        var data = Data(doc.utf8)
        data.append(contentsOf: [0xFF, 0xFE, 0x0A])
        let url = root.appendingPathComponent("bad.md")
        try data.write(to: url)
        #expect(ChecklistStore.index(root: root).isEmpty)
        #expect(throws: ChecklistStoreError.notUTF8) {
            try ChecklistStore.apply(.setChecked(ItemRef(section: "Pack", item: "Socks"), true), at: url)
        }
        #expect(try Data(contentsOf: url) == data)
    }
}
