import Foundation

/// One tracked Slack thread, as stored in the tasks database.
public struct SlackTask: Identifiable, Equatable, Sendable {
    public let tag: String
    public let channelID: String
    public let threadTS: String
    public var permalink: String
    public var channelName: String?
    public var snippet: String?
    public var replies: Int?
    public var repliesAtTag: Int?
    public var lastReply: Date?
    public var tagged: String
    public var synced: String?
    public var status: String
    public var archived: Bool
    public var summary: String?
    public var nextAction: String?
    public var summaryReplies: Int?
    public var number: Int?
    /// Emoji names (no colons) of the tag reactions the user put on the thread, as the sync recorded them.
    public var reactions: [String]

    public init(tag: String, channelID: String, threadTS: String, permalink: String, channelName: String?, snippet: String?, replies: Int?,
                repliesAtTag: Int?, lastReply: Date?, tagged: String, synced: String?, status: String, archived: Bool,
                summary: String? = nil, nextAction: String? = nil, summaryReplies: Int? = nil, number: Int? = nil, reactions: [String] = []) {
        self.tag = tag
        self.channelID = channelID
        self.threadTS = threadTS
        self.permalink = permalink
        self.channelName = channelName
        self.snippet = snippet
        self.replies = replies
        self.repliesAtTag = repliesAtTag
        self.lastReply = lastReply
        self.tagged = tagged
        self.synced = synced
        self.status = status
        self.archived = archived
        self.summary = summary
        self.nextAction = nextAction
        self.summaryReplies = summaryReplies
        self.number = number
        self.reactions = reactions
    }

    public var id: String { "\(tag)/\(channelID)/\(threadTS)" }

    /// Replies that arrived since the thread was tagged, when known and above zero.
    public var newReplies: Int? {
        guard let replies, let repliesAtTag, replies > repliesAtTag else { return nil }
        return replies - repliesAtTag
    }

    var taggedStart: Date {
        ISO8601DateFormatter().date(from: tagged + "T00:00:00Z") ?? .distantPast
    }

    /// The later of the last reply and the day it was tagged.
    var activity: Date { max(lastReply ?? .distantPast, taggedStart) }

    /// True when a thread outside the done column, with known activity, has been silent for more than `days` days.
    public func isQuiet(now: Date, days: Int = 5, doneColumn: String? = nil) -> Bool {
        guard status != doneColumn, let lastReply else { return false }
        return now.timeIntervalSince(max(lastReply, taggedStart)) > Double(days) * 86_400
    }

    /// Whole days of silence when the task is quiet, measured the same way as `isQuiet`.
    public func quietDays(now: Date, days: Int = 5, doneColumn: String? = nil) -> Int? {
        guard isQuiet(now: now, days: days, doneColumn: doneColumn), let lastReply else { return nil }
        return Int(now.timeIntervalSince(max(lastReply, taggedStart)) / 86_400)
    }
}

public enum SlackBoard {
    /// A tag's active cards grouped by the four standard columns (a list is one unnamed group), newest activity first.
    /// A card whose status is not a standard column is shown in the first column.
    public static func groups(_ tasks: [SlackTask], for tag: SlackTag) -> [(name: String, tasks: [SlackTask])] {
        let mine = sorted(tasks.filter { $0.tag == tag.id && !$0.archived })
        guard tag.kind == .board else { return [(name: "", tasks: mine)] }
        return columns(of: mine)
    }

    /// One section per board tag, sorted by name ignoring case, each with the four standard columns.
    public static func sections(_ tasks: [SlackTask], tags: [SlackTag]) -> [(tag: SlackTag, columns: [(name: String, tasks: [SlackTask])])] {
        tags.filter { $0.kind == .board }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .map { (tag: $0, columns: groups(tasks, for: $0)) }
    }

    /// Every board tag's active cards in one set of the four standard columns, newest activity first.
    public static func merged(_ tasks: [SlackTask], tags: [SlackTag]) -> [(name: String, tasks: [SlackTask])] {
        let ids = Set(tags.filter { $0.kind == .board }.map(\.id))
        return columns(of: sorted(tasks.filter { ids.contains($0.tag) && !$0.archived }))
    }

    /// Where a tag's threads come from: Slack's own list, then its reactions, joined with dots.
    public static func source(of tag: SlackTag) -> String {
        var parts: [String] = []
        switch tag.slackList {
        case .todo: parts.append("Slack To-dos")
        case .saved: parts.append("Slack Saved")
        case .none: break
        }
        if !tag.reactions.isEmpty {
            parts.append(tag.reactions.joined(separator: ", ") + (tag.reactions.count == 1 ? " reaction" : " reactions"))
        }
        return parts.joined(separator: "  ·  ")
    }

    /// The newest sync time among a tag's active cards.
    public static func lastSynced(_ tasks: [SlackTask], tag: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        return tasks.filter { $0.tag == tag && !$0.archived }.compactMap { $0.synced.flatMap(formatter.date(from:)) }.max()
    }

    /// Replies that arrived since tagging, summed over a tag's active cards.
    public static func newReplies(_ tasks: [SlackTask], tag: String) -> Int {
        tasks.filter { $0.tag == tag && !$0.archived }.reduce(0) { $0 + ($1.newReplies ?? 0) }
    }

    /// Active cards whose tag is one of `tags`.
    public static func activeCount(_ tasks: [SlackTask], tags: Set<String>) -> Int {
        tasks.filter { tags.contains($0.tag) && !$0.archived }.count
    }

    /// The card already tracking the link's thread in `tag`, archived or not.
    public static func tracked(_ link: SlackLink, tag: String, in tasks: [SlackTask]) -> SlackTask? {
        tasks.first { $0.tag == tag && $0.channelID == link.channelID && $0.threadTS == link.rootTS }
    }

    /// The first `limit` cards and how many more are hidden.
    public static func page(_ tasks: [SlackTask], limit: Int) -> (shown: [SlackTask], hidden: Int) {
        (Array(tasks.prefix(limit)), max(0, tasks.count - limit))
    }

    private static func sorted(_ tasks: [SlackTask]) -> [SlackTask] {
        tasks.sorted { $0.activity != $1.activity ? $0.activity > $1.activity : $0.id < $1.id }
    }

    private static func columns(of tasks: [SlackTask]) -> [(name: String, tasks: [SlackTask])] {
        SlackColumns.all.map { column in
            (name: column, tasks: tasks.filter { (SlackColumns.all.contains($0.status) ? $0.status : SlackColumns.all[0]) == column })
        }
    }
}
