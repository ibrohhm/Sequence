import Foundation

/// What the Home page picks out of the Slack cards and the vault's files.
public enum HomeBoard {
    /// Not archived and not finished.
    public static func isActive(_ task: SlackTask) -> Bool {
        !task.archived && SlackColumns.canonical(task.status) != SlackColumns.done
    }

    private static func quiet(_ task: SlackTask, now: Date) -> Int? {
        task.quietDays(now: now, doneColumn: SlackColumns.done)
    }

    /// Active board-tag cards with new replies or gone quiet.
    public static func needsYou(_ tasks: [SlackTask], boardTags: Set<String>, now: Date) -> Int {
        tasks.filter { boardTags.contains($0.tag) && isActive($0) && ($0.newReplies != nil || quiet($0, now: now) != nil) }.count
    }

    /// The active board-tag card with the most new replies (newest reply on ties), else the one quiet longest.
    public static func nextUp(_ tasks: [SlackTask], boardTags: Set<String>, now: Date) -> SlackTask? {
        let active = tasks.filter { boardTags.contains($0.tag) && isActive($0) }
        if let busiest = active.filter({ $0.newReplies != nil }).max(by: { a, b in
            a.newReplies! != b.newReplies! ? a.newReplies! < b.newReplies! : (a.lastReply ?? .distantPast) < (b.lastReply ?? .distantPast)
        }) { return busiest }
        return active.compactMap { task in quiet(task, now: now).map { (task, $0) } }.max { $0.1 < $1.1 }?.0
    }

    /// "N new" summed over the tag's active cards, else "quiet Nd" (board tags only), else nil.
    public static func tagSignal(_ tasks: [SlackTask], tag: SlackTag, now: Date) -> String? {
        let active = tasks.filter { $0.tag == tag.id && isActive($0) }
        let new = active.reduce(0) { $0 + ($1.newReplies ?? 0) }
        if new > 0 { return "\(new) new" }
        guard tag.kind == .board, let days = active.compactMap({ quiet($0, now: now) }).max() else { return nil }
        return "quiet \(days)d"
    }

    public static func greeting(hour: Int) -> String {
        switch hour {
        case 5...11: return "Good morning"
        case 12...17: return "Good afternoon"
        default: return "Good evening"
        }
    }

    /// The newest files by modification date, one per path, ties by path.
    public static func recentlyEdited(_ files: [(url: URL, modified: Date)], limit: Int) -> [URL] {
        var seen = Set<String>()
        return files.sorted { $0.modified != $1.modified ? $0.modified > $1.modified : $0.url.path < $1.url.path }
            .filter { seen.insert($0.url.path).inserted }
            .prefix(limit).map(\.url)
    }
}
