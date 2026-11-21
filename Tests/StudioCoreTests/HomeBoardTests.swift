import Foundation
import Testing
@testable import StudioCore

@Suite struct HomeBoardTests {
    let now = Date(timeIntervalSince1970: 1_794_700_000)
    let day: TimeInterval = 86_400
    let boards: Set<String> = ["todo"]

    func task(_ ts: String, tag: String = "todo", status: String = "Todo", archived: Bool = false, replies: Int? = nil, atTag: Int? = nil,
              quietFor days: Double? = nil, lastReply: Date? = nil) -> SlackTask {
        SlackTask(tag: tag, channelID: "C", threadTS: ts, permalink: "p", channelName: nil, snippet: nil, replies: replies, repliesAtTag: atTag,
                  lastReply: days.map { now - $0 * day } ?? lastReply ?? now, tagged: "2026-01-01", synced: nil, status: status, archived: archived)
    }

    func tag(_ id: String, kind: SlackTagKind) -> SlackTag {
        SlackTag(id: id, name: id, kind: kind, slackList: .none, reactions: [], columns: SlackColumns.all, position: 0, builtin: false)
    }

    /// A finished or archived thread is not waiting on the user, even when people keep replying.
    @Test func doneAndArchivedNeverNeedYou() {
        let tasks = [task("1", status: "Done", replies: 5, atTag: 2), task("2", archived: true, replies: 5, atTag: 2), task("3", replies: 5, atTag: 2)]
        #expect(HomeBoard.needsYou(tasks, boardTags: boards, now: now) == 1)
    }

    @Test func quietCountsAsNeedingYou() {
        #expect(HomeBoard.needsYou([task("1", quietFor: 7)], boardTags: boards, now: now) == 1)
        #expect(HomeBoard.needsYou([task("1", tag: "saved", replies: 3, atTag: 1)], boardTags: boards, now: now) == 0)
    }

    @Test func nextUpPrefersMostNewRepliesThenQuiet() {
        #expect(HomeBoard.nextUp([task("a", replies: 4, atTag: 2), task("b", replies: 7, atTag: 2)], boardTags: boards, now: now)?.threadTS == "b")
        #expect(HomeBoard.nextUp([task("a", quietFor: 6), task("b", quietFor: 9)], boardTags: boards, now: now)?.threadTS == "b")
        #expect(HomeBoard.nextUp([task("a")], boardTags: boards, now: now) == nil)
    }

    @Test func nextUpSkipsDone() {
        let tasks = [task("done", status: "Done", replies: 11, atTag: 2), task("open", replies: 3, atTag: 2)]
        #expect(HomeBoard.nextUp(tasks, boardTags: boards, now: now)?.threadTS == "open")
    }

    @Test func tagSignalSumsNewAndFallsBackToQuiet() {
        let board = tag("todo", kind: .board)
        #expect(HomeBoard.tagSignal([task("a", replies: 4, atTag: 2), task("b", replies: 5, atTag: 2)], tag: board, now: now) == "5 new")
        #expect(HomeBoard.tagSignal([task("a", quietFor: 6), task("b", quietFor: 8)], tag: board, now: now) == "quiet 8d")
        #expect(HomeBoard.tagSignal([task("a", tag: "saved", quietFor: 8)], tag: tag("saved", kind: .list), now: now) == nil)
    }

    @Test func greetingBoundaries() {
        let expected = [4: "Good evening", 5: "Good morning", 11: "Good morning", 12: "Good afternoon", 17: "Good afternoon", 18: "Good evening", 23: "Good evening"]
        for (hour, text) in expected { #expect(HomeBoard.greeting(hour: hour) == text) }
    }

    @Test func recentlyEditedKeepsNewestUpToLimit() {
        let files = (0..<6).map { (url: URL(fileURLWithPath: "/v/f\($0).md"), modified: now - Double($0) * day) }
        #expect(HomeBoard.recentlyEdited(files.shuffled(), limit: 4).map(\.lastPathComponent) == ["f0.md", "f1.md", "f2.md", "f3.md"])
    }

    @Test func recentlyEditedIgnoresDuplicatesByPath() {
        let url = URL(fileURLWithPath: "/v/a.md")
        #expect(HomeBoard.recentlyEdited([(url, now), (url, now - day)], limit: 4) == [url])
    }
}
