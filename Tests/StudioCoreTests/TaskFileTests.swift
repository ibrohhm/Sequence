import Testing
import Foundation
@testable import StudioCore

struct TaskFileTests {
    struct Expected: Decodable {
        struct Tag: Decodable {
            let id: String, name: String, kind: String, slack_list: String, reactions: [String], columns: [String], position: Int, builtin: Bool
        }
        struct Task: Decodable {
            let number: Int, channel_id: String, channel_name: String?, thread_ts: String, permalink: String, status: String, archived: Bool
            let tagged: String, synced: String?, replies: Int?, replies_at_tag: Int?, summary_replies: Int?, last_reply: String?
            let reactions: [String], snippet: String?, summary: String?, next_action: String?
        }
        let tag: Tag
        let tasks: [Task]
        let unreadable: [Int]
    }

    static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/tasks")

    static func text(_ name: String) throws -> String {
        try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
    }

    static let tag = SlackTag(id: "ticket-oncall", name: "Ticket Oncall", kind: .board, slackList: .none, reactions: ["ticket"],
                              columns: SlackColumns.all, position: 2, builtin: false)

    static func task(_ number: Int, thread: String = "1733500000.000100", summary: Bool = false) -> SlackTask {
        let first = number == 1
        return SlackTask(
            tag: "ticket-oncall", channelID: first ? "C01ABC" : "C02DEF", threadTS: first ? "1733480000.123400" : thread,
            permalink: "https://amartha.slack.com/archives/\(first ? "C01ABC/p1733480000123400" : "C02DEF/p1733500000000100")",
            channelName: first ? "payments" : nil, snippet: first ? "Refund stuck e-wallet payment\nsecond line of the thread" : "Callback retries",
            replies: first ? 12 : nil, repliesAtTag: first ? 9 : nil,
            lastReply: first ? ISO8601DateFormatter().date(from: "2026-12-05T07:55:00Z") : nil,
            tagged: first ? "2026-12-01" : "2026-12-02", synced: first ? "2026-12-05T08:00:00Z" : nil,
            status: first ? "In progress" : "Todo", archived: !first,
            summary: summary || first ? "Customer paid twice; refund pending vendor confirmation." : nil,
            nextAction: first ? "Ask vendor for the refund reference." : nil, summaryReplies: first ? 11 : nil,
            number: number, reactions: first ? ["ticket", "eyes"] : [])
    }

    static func lines(_ text: String) -> [String] { text.components(separatedBy: "\n") }

    @Test func parsesEveryFixture() throws {
        let files = try FileManager.default.contentsOfDirectory(atPath: Self.folder.path).filter { $0.hasSuffix(".json") }.sorted()
        #expect(files.count >= 6)
        let formatter = ISO8601DateFormatter()
        for file in files {
            let stem = String(file.dropLast(5))
            let expected = try JSONDecoder().decode(Expected.self, from: Data(contentsOf: Self.folder.appendingPathComponent(file)))
            let parsed = try #require(TaskFile.parse(try Self.text(stem + ".md"), id: stem), "\(stem) parses")
            let tag = expected.tag
            #expect(parsed.tag == SlackTag(id: tag.id, name: tag.name, kind: SlackTagKind(rawValue: tag.kind)!, slackList: SlackList(rawValue: tag.slack_list)!,
                                           reactions: tag.reactions, columns: tag.columns, position: tag.position, builtin: tag.builtin), "\(stem) tag")
            let want = expected.tasks.map {
                SlackTask(tag: tag.id, channelID: $0.channel_id, threadTS: $0.thread_ts, permalink: $0.permalink, channelName: $0.channel_name,
                          snippet: $0.snippet, replies: $0.replies, repliesAtTag: $0.replies_at_tag, lastReply: $0.last_reply.flatMap(formatter.date(from:)),
                          tagged: $0.tagged, synced: $0.synced, status: $0.status, archived: $0.archived, summary: $0.summary,
                          nextAction: $0.next_action, summaryReplies: $0.summary_replies, number: $0.number, reactions: $0.reactions)
            }
            #expect(parsed.tasks == want, "\(stem) tasks")
            #expect(parsed.unreadable == expected.unreadable, "\(stem) unreadable")
        }
    }

    @Test func parseNeedsTagInFrontMatter() {
        #expect(TaskFile.parse("# nothing\n", id: "x") == nil)
        #expect(TaskFile.parse("---\nkind: board\n---\n", id: "x") == nil)
    }

    @Test func renderMatchesSharedFixture() throws {
        let out = TaskFile.render(tag: Self.tag, tasks: [Self.task(1), Self.task(2)])
        #expect(out == (try Self.text("rendered.md")))
    }

    @Test func renderThenParseRoundTrips() throws {
        let tasks = [Self.task(1), Self.task(2)]
        let parsed = try #require(TaskFile.parse(TaskFile.render(tag: Self.tag, tasks: tasks), id: "ticket-oncall"))
        #expect(parsed.tag == Self.tag)
        #expect(parsed.tasks == tasks)
        #expect(parsed.unreadable.isEmpty)
    }

    @Test func renderOrdersByNumberAndShortensTitle() throws {
        var long = Self.task(2)
        long.snippet = String(repeating: "word ", count: 30)
        let out = TaskFile.render(tag: Self.tag, tasks: [long, Self.task(1)])
        let headings = Self.lines(out).filter { $0.hasPrefix("## ") }
        #expect(headings.count == 2)
        #expect(headings[0] == "## #1 Refund stuck e-wallet payment")
        #expect(headings[1].hasPrefix("## #2 word word"))
        #expect(headings[1].count <= "## #2 ".count + 60)
    }

    @Test func listTagOmitsEmptyStatusAndUnknownReplies() throws {
        let tag = SlackTag(id: "ticket-oncall", name: "Saved", kind: .list, slackList: .saved, reactions: [], columns: [], position: 1, builtin: true)
        var task = Self.task(2)
        task.status = ""
        let out = TaskFile.render(tag: tag, tasks: [task])
        #expect(!out.contains("- status:"))
        #expect(!out.contains("- replies:"))
        #expect(try #require(TaskFile.parse(out, id: "ticket-oncall")).tasks == [task])
    }

    @Test func upsertKeepsUserLines() throws {
        let input = try Self.text("user-lines.md")
        var task = try #require(TaskFile.parse(input, id: "user-lines")).tasks[0]
        task.replies = 9
        task.summary = "New summary."
        task.nextAction = "New next."
        task.summaryReplies = 9
        let output = try TaskFile.apply(.upsert(task), to: input)
        let expected = input
            .replacingOccurrences(of: "- replies: 4 (at tag 4)", with: "- replies: 9 (at tag 4, summary at 9)")
            .replacingOccurrences(of: "Summary: Old summary.", with: "Summary: New summary.")
            .replacingOccurrences(of: "Next: Old next.", with: "Next: New next.")
        #expect(output == expected)
        #expect(try #require(TaskFile.parse(output, id: "user-lines")).tasks == [task])
    }

    @Test func upsertIsNoOpWhenNothingChanged() throws {
        let input = try Self.text("user-lines.md")
        let task = try #require(TaskFile.parse(input, id: "user-lines")).tasks[0]
        #expect(try TaskFile.apply(.upsert(task), to: input) == input)
    }

    @Test func upsertAddsMissingLinesAndKeepsRenamedTitle() throws {
        let input = try Self.text("list-tag.md").replacingOccurrences(of: "## #7 Read the incident notes", with: "## #7 My own title")
        var task = try #require(TaskFile.parse(input, id: "list-tag")).tasks[0]
        task.number = 12
        task.status = "Todo"
        task.synced = "2026-12-06T01:00:00Z"
        task.summary = "Notes summary."
        task.nextAction = "Read them."
        let output = try TaskFile.apply(.upsert(task), to: input)
        #expect(output.contains("## #12 My own title\n"))
        #expect(output.contains("- status: Todo\n- archived: false\n"))
        #expect(output.contains("- synced: 2026-12-06T01:00:00Z\n- replies:"))
        #expect(output.hasSuffix("> Read the incident notes\n\nSummary: Notes summary.\nNext: Read them.\n"))
        #expect(try #require(TaskFile.parse(output, id: "list-tag")).tasks == [task])
    }

    @Test func upsertOfMissingTaskThrowsNotFound() throws {
        let input = try Self.text("basic.md")
        #expect(throws: TaskFileError.self) { try TaskFile.apply(.upsert(Self.task(2, thread: "9.9")), to: input) }
    }

    @Test func setStatusChangesOneLine() throws {
        let input = try Self.text("basic.md")
        let output = try TaskFile.apply(.setStatus(channel: "C01ABC", thread: "1733480000.123400", status: "Done"), to: input)
        let before = Self.lines(input), after = Self.lines(output)
        #expect(before.count == after.count)
        let changed = zip(before, after).enumerated().filter { $0.element.0 != $0.element.1 }
        #expect(changed.count == 1)
        #expect(changed[0].element.0 == "- status: In progress")
        #expect(changed[0].element.1 == "- status: Done")
    }

    @Test func setArchivedChangesOneLine() throws {
        let input = try Self.text("basic.md")
        let output = try TaskFile.apply(.setArchived(channel: "C02DEF", thread: "1733500000.000100", false), to: input)
        #expect(output == input.replacingOccurrences(of: "- archived: true", with: "- archived: false"))
    }

    @Test func setStatusAddsLineWhenMissingAndNotFoundWhenAbsent() throws {
        let input = try Self.text("list-tag.md")
        let output = try TaskFile.apply(.setStatus(channel: "C09XYZ", thread: "1733600000.000200", status: "Blocked"), to: input)
        #expect(output == input.replacingOccurrences(of: "- archived: false", with: "- status: Blocked\n- archived: false"))
        #expect(throws: TaskFileError.self) { try TaskFile.apply(.setStatus(channel: "C09XYZ", thread: "0.0", status: "Done"), to: input) }
    }

    @Test func unreadableBlockIsLeftAlone() throws {
        let input = try Self.text("unreadable.md")
        let parsed = try #require(TaskFile.parse(input, id: "unreadable"))
        #expect(parsed.unreadable == [10])
        let output = try TaskFile.apply(.setStatus(channel: "C02DEF", thread: "1733500000.000100", status: "Done"), to: input)
        let bad = { (text: String) in Self.lines(text)[10..<18] }
        #expect(bad(output) == bad(input))
        #expect(output == input.replacingOccurrences(of: "- status: Todo\n- archived: false\n- tagged", with: "- status: Done\n- archived: false\n- tagged"))
    }

    @Test func duplicateBlockFirstWins() throws {
        let input = try Self.text("duplicate.md")
        let parsed = try #require(TaskFile.parse(input, id: "duplicate"))
        #expect(parsed.tasks.map(\.number) == [6])
        #expect(parsed.unreadable == [20])
        let output = try TaskFile.apply(.setStatus(channel: "C01ABC", thread: "1733480000.123400", status: "Blocked"), to: input)
        #expect(output == input.replacingOccurrences(of: "- status: In progress", with: "- status: Blocked"))
    }

    @Test func keepsCrlfAndMissingFinalNewline() throws {
        let input = try Self.text("crlf.md")
        #expect(!input.hasSuffix("\n"))
        let status = try TaskFile.apply(.setStatus(channel: "C01ABC", thread: "1733480000.123400", status: "Done"), to: input)
        #expect(status == input.replacingOccurrences(of: "- status: In progress", with: "- status: Done"))
        var task = try #require(TaskFile.parse(input, id: "crlf")).tasks[1]
        task.synced = "2026-12-06T01:00:00Z"
        task.summary = "Fresh."
        let upserted = try TaskFile.apply(.upsert(task), to: input)
        #expect(!upserted.hasSuffix("\n"))
        #expect(upserted.components(separatedBy: "\r\n").count - 1 == upserted.components(separatedBy: "\n").count - 1)
        #expect(upserted.hasSuffix("> Callback retries\r\n\r\nSummary: Fresh."))
        let appended = try TaskFile.apply(.append(Self.task(9, thread: "5.5")), to: input)
        #expect(!appended.hasSuffix("\n"))
        #expect(appended.components(separatedBy: "\r\n").count - 1 == appended.components(separatedBy: "\n").count - 1)
        #expect(try #require(TaskFile.parse(appended, id: "crlf")).tasks.count == 3)
    }

    @Test func appendAddsBlockAtEndWithBlankLine() throws {
        let input = try Self.text("basic.md")
        let output = try TaskFile.apply(.append(Self.task(3, thread: "7.7")), to: input)
        #expect(output.hasPrefix(input + "\n## #3 Callback retries\n"))
        #expect(output.hasSuffix("> Callback retries\n"))
        #expect(try #require(TaskFile.parse(output, id: "basic")).tasks.map(\.number) == [1, 2, 3])
    }

    @Test func setTagRewritesOnlyFrontMatter() throws {
        let input = try Self.text("basic.md")
        var tag = try #require(TaskFile.parse(input, id: "basic")).tag
        tag.name = "Renamed"
        tag.reactions = ["ticket", "bug"]
        tag.position = 5
        let output = try TaskFile.apply(.setTag(tag), to: input)
        let before = Self.lines(input), after = Self.lines(output)
        #expect(before.count == after.count)
        #expect(Array(before[8...]) == Array(after[8...]))
        #expect(after[1] == "tag: Renamed")
        #expect(try #require(TaskFile.parse(output, id: "basic")).tag == tag)
    }

    @Test func setTagKeepsUnknownFrontMatterKeys() throws {
        let input = "---\ntag: A\ncustom: keep me\nkind: board\n---\n"
        var tag = try #require(TaskFile.parse(input, id: "a")).tag
        tag.builtin = true
        let output = try TaskFile.apply(.setTag(tag), to: input)
        #expect(output.contains("custom: keep me\n"))
        #expect(try #require(TaskFile.parse(output, id: "a")).tag == tag)
    }

    @Test func setTagInsertsMissingKeysInOrder() throws {
        let tag = SlackTag(id: "a", name: "A", kind: .list, slackList: .saved, reactions: ["eyes"], columns: [], position: 3, builtin: true)
        let output = try TaskFile.apply(.setTag(tag), to: "---\ntag: A\n---\n")
        #expect(output == "---\ntag: A\nkind: list\nslack_list: saved\nreactions: eyes\ncolumns:\nposition: 3\nbuiltin: true\n---\n")
    }

    @Test func snippetWithCrlfRendersOneLinePerLine() {
        var task = Self.task(2)
        task.snippet = "one\r\ntwo\rthree\n\nfour"
        let out = TaskFile.render(tag: Self.tag, tasks: [task])
        #expect(out.contains("\n> one\n> two\n> three\n>\n> four\n"))
    }
}
