import Testing
import Foundation
@testable import StudioCore

struct ChecklistPasteTests {
    let doc = "---\nchecklist: true\n---\n# Trip\n\n## Pack\n- [ ] Socks\n- [ ] Hat\n\n## Go\n- [ ] Taxi\n"

    @Test func splitsLinesSkippingBlanks() {
        let lines = ChecklistPaste.lines("  Socks \n\n- [ ] Hat\r\n* [X] Coat\n## Later \n- [x]\n")
        #expect(lines == [.item("Socks", checked: false), .item("Hat", checked: false), .item("Coat", checked: true), .section("Later"), .item("- [x]", checked: false)])
    }

    @Test func singleHashLineStaysAnItem() {
        // Only `## ` makes a section in a paste; a lone `# ` heading is just text.
        #expect(ChecklistPaste.lines("# Title") == [.item("# Title", checked: false)])
    }

    @Test func sectionNameNeedsHashAndSpace() {
        #expect(ChecklistPaste.sectionName("# rollout ") == "rollout")
        #expect(ChecklistPaste.sectionName("## rollout") == "rollout")
        #expect(ChecklistPaste.sectionName("#tag") == nil)
        #expect(ChecklistPaste.sectionName("# ") == nil)
        #expect(ChecklistPaste.sectionName("fix #12") == nil)
    }

    @Test func multiLineTextIsNeverASectionName() {
        // A pasted block that starts with a heading must be split into lines, not swallowed as one section title.
        #expect(ChecklistPaste.sectionName("## Pack\n- [ ] a") == nil)
        #expect(ChecklistPaste.sectionName("# Pack\r\nb") == nil)
    }

    @Test func pasteStartingWithHeadingAddsSectionWithItsItems() throws {
        let result = try Checklist.paste(ChecklistPaste.lines("## Home\n- [ ] Keys\n- [x] Wallet"), section: "Pack", after: nil, into: doc)
        let home = Checklist.parse(result.text, fileStem: "x").sections.first { $0.title == "Home" }
        #expect(home?.items.map(\.text) == ["Keys", "Wallet"] && home?.items.map(\.checked) == [false, true])
    }

    @Test func refCountsEarlierSameTextItems() {
        let list = Checklist.parse("- [ ] A\n- [x] B\n- [ ]  A \n", fileStem: "x")
        #expect(list.sections[0].ref(2) == ItemRef(section: nil, item: "A", occurrence: 1))
    }

    @Test func pasteInsertsInOrderAfterAnchor() throws {
        let result = try Checklist.paste(ChecklistPaste.lines("Boots\n- [x] Gloves"), section: "Pack", after: 0, into: doc)
        #expect(result.text == doc.replacingOccurrences(of: "- [ ] Socks\n", with: "- [ ] Socks\n- [ ] Boots\n- [x] Gloves\n"))
        #expect(result.section == "Pack" && result.after == 2)
    }

    @Test func pasteWithoutAnchorAppendsToSection() throws {
        let result = try Checklist.paste([.item("Boots", checked: false)], section: "Pack", after: nil, into: doc)
        #expect(result.text == doc.replacingOccurrences(of: "- [ ] Hat\n", with: "- [ ] Hat\n- [ ] Boots\n"))
        #expect(result.after == 2)
    }

    @Test func sectionLineStartsANewGroupForFollowingItems() throws {
        let result = try Checklist.paste(ChecklistPaste.lines("Boots\n## Home\nKeys"), section: "Pack", after: 1, into: doc)
        let list = Checklist.parse(result.text, fileStem: "x")
        #expect(list.sections.map(\.title) == ["Pack", "Home", "Go"])
        #expect(list.sections[0].items.map(\.text) == ["Socks", "Hat", "Boots"])
        #expect(list.sections[1].items.map(\.text) == ["Keys"])
        #expect(result.section == "Home" && result.after == 0)
    }

    @Test func pasteIntoEmptyChecklistUsesImplicitGroup() throws {
        let empty = Checklist.create(title: "New", sections: [])
        let result = try Checklist.paste(ChecklistPaste.lines("One\nTwo"), section: nil, after: nil, into: empty)
        #expect(Checklist.parse(result.text, fileStem: "x").sections.first?.items.map(\.text) == ["One", "Two"])
    }

    @Test func duplicateTextIsTickedAtTheRightOccurrence() throws {
        // The checked state must land on the pasted line, not on an earlier item with the same text.
        let result = try Checklist.paste([.item("Socks", checked: true)], section: "Pack", after: 1, into: doc)
        let items = Checklist.parse(result.text, fileStem: "x").sections[0].items
        #expect(items.map(\.text) == ["Socks", "Hat", "Socks"] && items.map(\.checked) == [false, false, true])
    }

    @Test func existingSectionNameFailsWholePaste() {
        #expect(throws: ChecklistError.sectionExists("Go")) {
            try Checklist.paste(ChecklistPaste.lines("A\n## Go"), section: "Pack", after: nil, into: doc)
        }
    }

    @Test func storeEditWritesTransformAtomically() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cl-\(UUID().uuidString).md")
        try doc.write(to: url, atomically: true, encoding: .utf8)
        let updated = try ChecklistStore.edit(at: url) { try Checklist.paste([.item("Boots", checked: false)], section: "Go", after: nil, into: $0).text }
        #expect(updated.total == 4)
        #expect(try String(contentsOf: url, encoding: .utf8).hasSuffix("- [ ] Taxi\n- [ ] Boots\n"))
    }

    @Test func storeEditThrowLeavesFileUntouched() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cl-\(UUID().uuidString).md")
        try doc.write(to: url, atomically: true, encoding: .utf8)
        #expect(throws: ChecklistError.self) {
            try ChecklistStore.edit(at: url) { try Checklist.paste(ChecklistPaste.lines("A\n## Go"), section: "Pack", after: nil, into: $0).text }
        }
        #expect(try String(contentsOf: url, encoding: .utf8) == doc)
    }
}
