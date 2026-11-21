import Foundation
import Testing
@testable import StudioCore

@Suite struct SlackTagMetaTests {
    func tag(_ id: String = "todo", kind: SlackTagKind = .board, list: SlackList = .none, reactions: [String] = []) -> SlackTag {
        SlackTag(id: id, name: id, kind: kind, slackList: list, reactions: reactions, columns: [], position: 0, builtin: false)
    }

    func task(_ ts: String, tag: String = "todo", archived: Bool = false, replies: Int? = nil, atTag: Int? = nil, synced: String? = nil) -> SlackTask {
        SlackTask(tag: tag, channelID: "C1", threadTS: ts, permalink: "p", channelName: nil, snippet: nil, replies: replies,
                  repliesAtTag: atTag, lastReply: nil, tagged: "2026-01-01", synced: synced, status: "Todo", archived: archived)
    }

    // The section header tells where a tag's threads come from: Slack's own list first, then its reactions.
    @Test func sourceNamesTheSlackListThenTheReactions() {
        #expect(SlackBoard.source(of: tag(list: .todo, reactions: ["loading"])) == "Slack To-dos  ·  loading reaction")
        #expect(SlackBoard.source(of: tag(list: .saved)) == "Slack Saved")
        #expect(SlackBoard.source(of: tag(reactions: ["eyes", "bug"])) == "eyes, bug reactions")
        #expect(SlackBoard.source(of: tag()) == "")
    }

    @Test func lastSyncedIsTheNewestSyncOfTheTagsActiveCards() {
        let tasks = [
            task("1", synced: "2026-11-20T08:00:00Z"),
            task("2", synced: "2026-11-20T09:30:00Z"),
            task("3", archived: true, synced: "2026-11-21T00:00:00Z"),
            task("4", tag: "other", synced: "2026-11-22T00:00:00Z"),
            task("5"),
        ]
        #expect(SlackBoard.lastSynced(tasks, tag: "todo") == ISO8601DateFormatter().date(from: "2026-11-20T09:30:00Z"))
        #expect(SlackBoard.lastSynced([task("1")], tag: "todo") == nil)
    }

    // Archived cards are out of sight, so their unread replies must not inflate the header's "N new".
    @Test func newRepliesSumsOnlyTheTagsActiveCards() {
        let tasks = [task("1", replies: 5, atTag: 3), task("2", replies: 4, atTag: 3), task("3", archived: true, replies: 9, atTag: 1), task("4", tag: "x", replies: 9, atTag: 1)]
        #expect(SlackBoard.newReplies(tasks, tag: "todo") == 3)
    }

    @Test func activeCountCountsUnarchivedCardsOfTheGivenTags() {
        let tasks = [task("1"), task("2", archived: true), task("3", tag: "bugs"), task("4", tag: "saved")]
        #expect(SlackBoard.activeCount(tasks, tags: ["todo", "bugs"]) == 2)
    }
}
