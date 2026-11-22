import Foundation

/// The user's own markdown note about a Slack thread, linked to it by front matter.
public enum SlackNote {
    public static let folder = "slack-notes"

    /// `key: value` lines between an opening `---` on the first line and the next `---`.
    public static func frontMatter(_ text: String) -> [String: String] {
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.first == "---" else { return [:] }
        var result: [String: String] = [:]
        for line in lines.dropFirst() {
            if line == "---" { return result }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if !key.isEmpty { result[key] = value }
        }
        return [:]
    }

    public static func key(channelID: String, threadTS: String) -> String { "\(channelID)/\(threadTS)" }

    /// The thread key named by a note's `slack:` front matter, if it is a Slack link.
    public static func key(forNote text: String) -> String? {
        guard let value = frontMatter(text)["slack"], let link = SlackLink.parse(value) else { return nil }
        return key(channelID: link.channelID, threadTS: link.rootTS)
    }

    public static func key(for task: SlackTask) -> String { key(channelID: task.channelID, threadTS: task.threadTS) }

    /// The note title: the task's summary, else the first line of its snippet, else "Slack thread".
    public static func title(for task: SlackTask) -> String {
        let candidates = [task.summary] + (task.snippet?.components(separatedBy: "\n") ?? []).map(Optional.some)
        for candidate in candidates {
            let line = (candidate ?? "").components(separatedBy: "\n").first?.trimmingCharacters(in: .whitespaces) ?? ""
            if !line.isEmpty { return line }
        }
        return "Slack thread"
    }

    /// `<number>-<slug>.md`, slug at most 50 characters of lowercase a–z/0–9 runs joined by `-`.
    public static func fileName(title: String, number: Int?) -> String {
        (number.map { "\($0)-" } ?? "") + slug(title, fallback: "slack-thread") + ".md"
    }

    /// At most 50 characters of lowercase a–z/0–9 runs joined by `-`, or `fallback` when empty.
    public static func slug(_ title: String, fallback: String) -> String {
        let runs = title.lowercased().split { !(("a"..."z").contains($0) || ("0"..."9").contains($0)) }
        var slug = ""
        for run in runs {
            let next = slug.isEmpty ? String(run) : slug + "-" + run
            if next.count > 50 {
                if slug.isEmpty { slug = String(run.prefix(50)) }
                break
            }
            slug = next
        }
        return slug.isEmpty ? fallback : slug
    }

    /// A new note's text: front matter linking the thread, then the title heading.
    public static func contents(for task: SlackTask) -> String {
        var lines = ["---", "slack: \(task.permalink)"]
        if let number = task.number { lines.append("task: \(number)") }
        if let replies = task.replies { lines.append("replies: \(replies)") }
        lines += ["---", "# \(title(for: task))", "", ""]
        return lines.joined(separator: "\n")
    }

    /// Replies count to compare against: last seen when opened, else the count saved in the note.
    public static func baseline(seen: Int?, frontMatterReplies: String?) -> Int? {
        seen ?? frontMatterReplies.flatMap { Int($0) }
    }

    /// Replies since the baseline; nil when either count is unknown.
    public static func newReplies(baseline: Int?, taskReplies: Int?) -> Int? {
        guard let baseline, let taskReplies else { return nil }
        return max(0, taskReplies - baseline)
    }

    /// Thread key → note file for every markdown file in `root`; the newest file wins a tie.
    public static func index(root: URL) -> [String: URL] {
        guard let nodes = try? LibraryScanner.scan(root, showClaudeFiles: true) else { return [:] }
        var found: [String: (url: URL, modified: Date)] = [:]
        for url in files(nodes) where url.pathExtension.lowercased() == "md" {
            guard let key = key(forNote: head(url)) else { continue }
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if let existing = found[key], existing.modified >= modified { continue }
            found[key] = (url, modified)
        }
        return found.mapValues(\.url)
    }

    private static func files(_ nodes: [FileNode]) -> [URL] {
        nodes.flatMap { $0.isDirectory ? files($0.children ?? []) : [$0.id] }
    }

    private static func head(_ url: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: 4096)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}
