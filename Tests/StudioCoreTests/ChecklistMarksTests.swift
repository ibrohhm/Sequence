import Testing
import Foundation
@testable import StudioCore

struct ChecklistMarksTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func row(_ action: String, section: String? = "Pack", item: String? = nil, old: String? = nil, author: String = "claude", ago: TimeInterval = 720) -> ChecklistEditRow {
        ChecklistEditRow(section: section, item: item, oldText: old, action: action, author: author, time: now.addingTimeInterval(-ago))
    }

    func list(_ sections: [(String?, [(String, Bool)])]) -> Checklist {
        Checklist(title: "T", sections: sections.map { title, items in
            ChecklistSection(title: title, line: nil, items: items.enumerated().map { ChecklistItem(text: $1.0, checked: $1.1, line: $0) })
        })
    }

    @Test func addedIsNew() {
        let marks = ChecklistMarks.compute([row("added", item: "Socks")], checklist: list([("Pack", [("Socks", false)])]), now: now)
        #expect(marks.newItems[ItemKey(section: "Pack", text: "Socks")] != nil)
        #expect(marks.newPerSection["Pack"] == 1)
    }

    @Test func checkedCountsNotNew() {
        let rows = [row("added", item: "Socks"), row("checked", item: "Socks"), row("checked", item: "Hat")]
        let marks = ChecklistMarks.compute(rows, checklist: list([("Pack", [("Socks", true), ("Hat", true)])]), now: now)
        #expect(marks.newItems.isEmpty)
        #expect(marks.claudeChecks["Pack"] == 2)
    }

    @Test func renameCarriesMark() {
        let rows = [row("added", item: "Sock"), row("renamed", item: "Socks", old: "Sock")]
        let marks = ChecklistMarks.compute(rows, checklist: list([("Pack", [("Socks", false)])]), now: now)
        #expect(marks.newItems.keys.map(\.text) == ["Socks"])
    }

    @Test func sectionRenameCarriesMarks() {
        let rows = [row("added", section: "Bag", item: "Socks"), row("renamed", section: "Pack", item: nil, old: "Bag")]
        let marks = ChecklistMarks.compute(rows, checklist: list([("Pack", [("Socks", false)])]), now: now)
        #expect(marks.newItems.keys.map(\.section) == ["Pack"])
        #expect(marks.newPerSection == ["Pack": 1])
    }

    @Test func removedItemsAreDropped() {
        let marks = ChecklistMarks.compute([row("added", item: "Socks")], checklist: list([("Pack", [])]), now: now)
        #expect(marks.newItems.isEmpty)
    }

    @Test func userEditsIgnored() {
        let marks = ChecklistMarks.compute([row("added", item: "Socks", author: "user")], checklist: list([("Pack", [("Socks", false)])]), now: now)
        #expect(marks == ChecklistMarks(newItems: [:], claudeChecks: [:], newPerSection: [:], summary: nil))
    }

    @Test func summaryText() {
        let rows = [row("checked", item: "Hat", ago: 900), row("checked", item: "Socks", ago: 800), row("added", item: "Shoes", ago: 720)]
        let marks = ChecklistMarks.compute(rows, checklist: list([("Pack", [("Hat", true), ("Socks", true), ("Shoes", false)])]), now: now)
        #expect(marks.summary == "Claude ticked 2 and added 1, 12m ago")
    }

    @Test func newChipUsesSummaryTimeStyle() {
        #expect(ChecklistMarks.newChip(now.addingTimeInterval(-720), now: now) == "new · Claude 12m ago")
        #expect(ChecklistMarks.ago(now.addingTimeInterval(-7200), now: now) == "2h ago")
    }

    @Test func tickedThenUserUntickedNotCounted() {
        let marks = ChecklistMarks.compute([row("checked", item: "Hat")], checklist: list([("Pack", [("Hat", false)])]), now: now)
        #expect(marks.claudeChecks.isEmpty)
    }

    @Test func sectionRenameCarriesCount() {
        let rows = [row("checked", section: "Bag", item: "Hat"), row("renamed", section: "Pack", item: nil, old: "Bag")]
        let marks = ChecklistMarks.compute(rows, checklist: list([("Pack", [("Hat", true)])]), now: now)
        #expect(marks.claudeChecks == ["Pack": 1])
    }

    @Test func tickedThenDeletedNotCounted() {
        let marks = ChecklistMarks.compute([row("checked", item: "Hat"), row("deleted", item: "Hat")], checklist: list([("Pack", [])]), now: now)
        #expect(marks.claudeChecks.isEmpty)
    }

    @Test func uncheckedThenCheckedAgainCountsWithoutMark() {
        let rows = [row("unchecked", item: "Hat"), row("checked", item: "Hat")]
        let marks = ChecklistMarks.compute(rows, checklist: list([("Pack", [("Hat", true)])]), now: now)
        #expect(marks.newItems.isEmpty && marks.claudeChecks == ["Pack": 1])
    }

    @Test func addedRenamedThenSectionRenamedKeepsMark() {
        let rows = [row("added", section: "Bag", item: "Sock"), row("renamed", section: "Bag", item: "Socks", old: "Sock"),
                    row("renamed", section: "Pack", item: nil, old: "Bag")]
        let marks = ChecklistMarks.compute(rows, checklist: list([("Pack", [("Socks", false)])]), now: now)
        #expect(marks.newItems.keys.map(\.text) == ["Socks"] && marks.newItems.keys.first?.section == "Pack")
    }

    @Test func trailingSpaceItemStillMarked() {
        let marks = ChecklistMarks.compute([row("added", item: "Socks")], checklist: list([("Pack", [("Socks  ", false)])]), now: now)
        #expect(marks.newItems[ItemKey(section: "Pack", text: "Socks")] != nil)
    }

    @Test func renameChecklistRowIsNotSectionRename() {
        let rows = [row("added", section: "Pack", item: "Socks"), row("renamed", section: nil, item: nil, old: "Pack")]
        let marks = ChecklistMarks.compute(rows, checklist: list([("Pack", [("Socks", false)])]), now: now)
        #expect(marks.newItems.keys.map(\.section) == ["Pack"])
    }

    @Test func summaryCountsOnlyItemRows() {
        let rows = [row("added", section: nil, item: nil), row("added", section: "Bag", item: nil)]
        #expect(ChecklistMarks.compute(rows, checklist: list([]), now: now).summary == nil)
        let more = rows + [row("added", item: "Socks")]
        #expect(ChecklistMarks.compute(more, checklist: list([("Pack", [("Socks", false)])]), now: now).summary?.hasPrefix("Claude added 1,") == true)
    }
}
