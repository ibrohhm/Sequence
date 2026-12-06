import Testing
import Foundation
@testable import StudioCore

struct ChecklistTests {
    struct Expected: Decodable {
        struct Item: Decodable { let text: String; let checked: Bool; let line: Int }
        struct Section: Decodable { let title: String?; let items: [Item] }
        let title: String
        let sections: [Section]
    }

    static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/checklists")

    @Test func parsesEveryFixture() throws {
        let files = try FileManager.default.contentsOfDirectory(atPath: Self.folder.path).filter { $0.hasSuffix(".md") }.sorted()
        #expect(files.count >= 8)
        for file in files {
            let stem = String(file.dropLast(3))
            let text = try String(contentsOf: Self.folder.appendingPathComponent(file), encoding: .utf8)
            let json = try Data(contentsOf: Self.folder.appendingPathComponent(stem + ".json"))
            let expected = try JSONDecoder().decode(Expected.self, from: json)
            let parsed = Checklist.parse(text, fileStem: stem)
            #expect(parsed.title == expected.title, "\(stem) title")
            #expect(parsed.sections.map(\.title) == expected.sections.map(\.title), "\(stem) sections")
            let actual = parsed.sections.map { $0.items.map { "\($0.text)|\($0.checked)|\($0.line)" } }
            let want = expected.sections.map { $0.items.map { "\($0.text)|\($0.checked)|\($0.line)" } }
            #expect(actual == want, "\(stem) items")
        }
    }

    // Sub-items must show under their parent, whatever indent width the file uses.
    @Test func nestedItemsGetDepth() throws {
        let text = try String(contentsOf: Self.folder.appendingPathComponent("indented-and-star.md"), encoding: .utf8)
        #expect(Checklist.parse(text, fileStem: "x").sections[0].items.map(\.depth) == [0, 1, 2, 0])
        let four = "## s\n- [ ] a\n    - [ ] b\n        - [ ] c\n    - [ ] d\n\t- [ ] tab\n- [ ] e\n"
        #expect(Checklist.parse(four, fileStem: "x").sections[0].items.map(\.depth) == [0, 1, 2, 1, 1, 0])
    }

    // An indented first item has no parent to sit under.
    @Test func indentedFirstItemIsTopLevel() {
        let text = "## s\n  - [ ] a\n  - [ ] b\n## t\n    - [ ] c\n"
        #expect(Checklist.parse(text, fileStem: "x").sections.map { $0.items.map(\.depth) } == [[0, 0], [0]])
    }

    @Test func isChecklistOnFixtures() throws {
        for (stem, want) in [("basic", true), ("crlf", true), ("not-checklist", false)] {
            let text = try String(contentsOf: Self.folder.appendingPathComponent(stem + ".md"), encoding: .utf8)
            #expect(Checklist.isChecklist(text) == want, "\(stem)")
        }
    }

    @Test func progressCountsPerSectionAndTotal() throws {
        let text = try String(contentsOf: Self.folder.appendingPathComponent("implicit-section.md"), encoding: .utf8)
        let list = Checklist.parse(text, fileStem: "x")
        #expect(list.sections.map(\.done) == [1, 0])
        #expect(list.sections.map(\.total) == [2, 1])
        #expect(list.done == 1)
        #expect(list.total == 3)
        #expect(!list.isDone)
    }

    @Test func allCheckedIsDone() {
        let list = Checklist.parse("# t\n## s\n- [x] a\n- [X] b\n", fileStem: "t")
        #expect(list.done == 2 && list.total == 2)
        #expect(list.isDone)
    }

    @Test func emptyChecklistIsNotDone() {
        let list = Checklist.parse("---\nchecklist: true\n---\n# t\n## s\n", fileStem: "t")
        #expect(list.total == 0)
        #expect(!list.isDone)
    }

    @Test func isChecklistNeedsTrue() {
        #expect(Checklist.isChecklist("---\nchecklist: true\n---\n"))
        #expect(!Checklist.isChecklist("---\nchecklist: false\n---\n"))
        #expect(!Checklist.isChecklist("---\ntitle: x\n---\n"))
        #expect(!Checklist.isChecklist("checklist: true\n"))
    }

    @Test func slugFallsBack() {
        #expect(Checklist.slug("auto deposit cron (ANN-4879)") == "auto-deposit-cron-ann-4879")
        #expect(Checklist.slug("!!!") == "checklist")
        #expect(Checklist.slug("") == "checklist")
        #expect(Checklist.slug(String(repeating: "a", count: 80)).count == 50)
    }
}
