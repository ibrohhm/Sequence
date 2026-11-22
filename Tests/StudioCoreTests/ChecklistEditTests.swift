import Testing
import Foundation
@testable import StudioCore

struct ChecklistEditTests {
    struct Case: Decodable {
        let name: String
        let input: String
        let op: ChecklistOp
        let expected: String?
        let error: String?
    }

    static let folder = ChecklistTests.folder

    static func cases() throws -> [Case] {
        try JSONDecoder().decode([Case].self, from: Data(contentsOf: folder.appendingPathComponent("edits.json")))
    }

    @Test func appliesEveryCase() throws {
        let cases = try Self.cases()
        #expect(cases.count >= 25)
        for c in cases {
            if let error = c.error {
                #expect(throws: ChecklistError.self, "\(c.name)") { try Checklist.apply(c.op, to: c.input) }
                do { _ = try Checklist.apply(c.op, to: c.input) } catch let e as ChecklistError {
                    #expect(e.message == error, "\(c.name) message")
                } catch {}
            } else {
                #expect(try Checklist.apply(c.op, to: c.input) == c.expected, "\(c.name)")
            }
        }
    }

    @Test func createMakesParsableChecklist() {
        let text = Checklist.create(title: "Trip", sections: ["Pack", "Book"])
        #expect(text == "---\nchecklist: true\n---\n# Trip\n\n## Pack\n\n## Book\n\n")
        #expect(Checklist.isChecklist(text))
        let list = Checklist.parse(text, fileStem: "x")
        #expect(list.title == "Trip")
        #expect(list.sections.map(\.title) == ["Pack", "Book"])
    }

    @Test func untouchedLinesIdentical() throws {
        let text = try String(contentsOf: Self.folder.appendingPathComponent("basic.md"), encoding: .utf8)
        let ref = ItemRef(section: "per vendor, each tick", item: "call top-up (option A or B)", occurrence: 0)
        let out = try Checklist.apply(.setChecked(ref, true), to: text)
        let before = text.components(separatedBy: "\n"), after = out.components(separatedBy: "\n")
        #expect(before.count == after.count)
        #expect(zip(before, after).filter { $0 != $1 }.count == 1)
    }

    @Test func opJSONRoundTrips() throws {
        let ops: [ChecklistOp] = [
            .setChecked(ItemRef(section: nil, item: "a", occurrence: 1), true),
            .addItem(section: "s", text: "t", after: nil),
            .addSection(title: "s", after: "p"),
            .moveItem(ItemRef(section: "s", item: "a", occurrence: 0), .outToNext),
            .deleteSection("s"),
        ]
        for op in ops {
            let back = try JSONDecoder().decode(ChecklistOp.self, from: JSONEncoder().encode(op))
            #expect(back == op)
        }
    }
}
