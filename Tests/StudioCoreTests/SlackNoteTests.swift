import Testing
import Foundation
@testable import StudioCore

struct SlackNoteTests {
    let link = "https://acme.slack.com/archives/C123/p1794536057965929"

    func task(summary: String? = nil, snippet: String? = nil, number: Int? = 14, replies: Int? = 5) -> SlackTask {
        SlackTask(tag: "todo", channelID: "C123", threadTS: "1794536057.965929", permalink: link, channelName: "ppob-ops",
                  snippet: snippet, replies: replies, repliesAtTag: nil, lastReply: nil, tagged: "2026-11-22", synced: nil,
                  status: "Todo", archived: false, summary: summary, number: number)
    }

    func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func write(_ text: String, _ path: String, in root: URL, modified: Date? = nil) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        if let modified { try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path) }
    }

    func note(_ slack: String) -> String { "---\nslack: \(slack)\ntask: 14\n---\n# Hi\n" }

    @Test func frontMatterReadsKeys() {
        let fm = SlackNote.frontMatter("---\nslack: \(link)\ntask: 14\n---\nbody")
        #expect(fm["slack"] == link)
        #expect(fm["task"] == "14")
    }

    @Test func frontMatterStopsAtFirstClosingFence() {
        let fm = SlackNote.frontMatter("---\ntask: 1\n---\n# T\n\n---\nslack: nope\n---\n")
        #expect(fm == ["task": "1"])
    }

    @Test func noFrontMatterIsEmpty() {
        #expect(SlackNote.frontMatter("# Title\n---\nslack: x\n---").isEmpty)
        #expect(SlackNote.key(forNote: "# no front matter") == nil)
    }

    @Test func replyLinkMatchesThreadRoot() {
        let reply = "https://acme.slack.com/archives/C123/p1794536099000100?thread_ts=1794536057.965929&cid=C123"
        #expect(SlackNote.key(forNote: note(reply)) == SlackNote.key(for: task()))
        #expect(SlackNote.key(for: task()) == "C123/1794536057.965929")
    }

    @Test func titlePrefersSummaryThenSnippetLine() {
        #expect(SlackNote.title(for: task(summary: " Refund window ", snippet: "x")) == "Refund window")
        #expect(SlackNote.title(for: task(snippet: "\n  Ops is holding refunds\nmore")) == "Ops is holding refunds")
        #expect(SlackNote.title(for: task()) == "Slack thread")
    }

    @Test func fileNameSlug() {
        #expect(SlackNote.fileName(title: "BRI VA refund window!", number: 14) == "14-bri-va-refund-window.md")
    }

    @Test func slugCutAt50() {
        let name = SlackNote.fileName(title: String(repeating: "abcde ", count: 20), number: nil)
        let slug = String(name.dropLast(3))
        #expect(slug.count <= 50)
        #expect(!slug.hasSuffix("-"))
        #expect(slug.hasPrefix("abcde-abcde"))
    }

    @Test func slugFallsBackWhenEmpty() {
        #expect(SlackNote.fileName(title: "🔥!!", number: nil) == "slack-thread.md")
    }

    @Test func contentsHasExactFrontMatter() {
        #expect(SlackNote.contents(for: task(summary: "Refund window")) ==
                "---\nslack: \(link)\ntask: 14\nreplies: 5\n---\n# Refund window\n\n")
    }

    @Test func contentsOmitsUnknownNumberAndReplies() {
        #expect(SlackNote.contents(for: task(number: nil, replies: nil)) == "---\nslack: \(link)\n---\n# Slack thread\n\n")
    }

    @Test func baselinePrefersSeen() {
        #expect(SlackNote.baseline(seen: 9, frontMatterReplies: "5") == 9)
        #expect(SlackNote.baseline(seen: nil, frontMatterReplies: "5") == 5)
        #expect(SlackNote.baseline(seen: nil, frontMatterReplies: nil) == nil)
        #expect(SlackNote.baseline(seen: nil, frontMatterReplies: "x") == nil)
    }

    @Test func newRepliesNeverNegativeOrUnknown() {
        #expect(SlackNote.newReplies(baseline: 5, taskReplies: 7) == 2)
        #expect(SlackNote.newReplies(baseline: 9, taskReplies: 7) == 0)
        #expect(SlackNote.newReplies(baseline: nil, taskReplies: 7) == nil)
        #expect(SlackNote.newReplies(baseline: 5, taskReplies: nil) == nil)
    }

    @Test func indexFindsRenamedAndMovedNote() throws {
        let root = try tempDir()
        try write(note(link), "projects/deep/my renamed note.md", in: root)
        let index = SlackNote.index(root: root)
        #expect(index[SlackNote.key(for: task())]?.lastPathComponent == "my renamed note.md")
    }

    @Test func indexIgnoresHiddenFoldersAndBrokenLinks() throws {
        let root = try tempDir()
        try write(note(link), ".hidden/a.md", in: root)
        try write(note("not a link"), "b.md", in: root)
        try write("# plain", "c.md", in: root)
        #expect(SlackNote.index(root: root).isEmpty)
    }

    @Test func indexPicksNewestWhenTwoClaimOneThread() throws {
        let root = try tempDir()
        try write(note(link), "old.md", in: root, modified: Date(timeIntervalSince1970: 1_000))
        try write(note(link), "new.md", in: root, modified: Date(timeIntervalSince1970: 2_000))
        #expect(SlackNote.index(root: root)[SlackNote.key(for: task())]?.lastPathComponent == "new.md")
    }
}
