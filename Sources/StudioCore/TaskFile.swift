import Foundation

/// A parsed tag file: the tag, its readable tasks in file order, and the heading line indexes of blocks shown as-is.
public struct TaskFileContent: Equatable, Sendable {
    public var tag: SlackTag
    public var tasks: [SlackTask]
    public var unreadable: [Int]
}

public enum TaskFileError: Error, Equatable {
    case notFound(String)

    /// Human-readable description, mirrored by the MCP port.
    public var message: String {
        switch self {
        case .notFound(let text): return text
        }
    }
}

/// One edit to a tag file.
public enum TaskFileOp: Equatable, Sendable {
    case setStatus(channel: String, thread: String, status: String)
    case setArchived(channel: String, thread: String, Bool)
    case setTag(SlackTag)
    case upsert(SlackTask)
    case append(SlackTask)
}

/// Text format of a tag file under `.sequence/tasks/`: front matter for the tag, one `##` block per task.
public enum TaskFile {
    static let fieldKeys = ["link", "channel", "thread", "status", "archived", "tagged", "synced", "replies", "last reply", "reactions"]
    static let tagKeys = ["tag", "kind", "slack_list", "reactions", "columns", "position", "builtin"]
    static let titleLimit = 60

    // MARK: Parse

    /// The tag and tasks of a tag file named `id`; nil when the front matter has no `tag:`.
    public static func parse(_ text: String, id: String) -> TaskFileContent? {
        let meta = SlackNote.frontMatter(text.replacingOccurrences(of: "\r\n", with: "\n"))
        guard let name = meta["tag"], !name.isEmpty else { return nil }
        let list = { (key: String) in (meta[key] ?? "").components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        let tag = SlackTag(id: id, name: name, kind: SlackTagKind(rawValue: meta["kind"] ?? "") ?? .board,
                           slackList: SlackList(rawValue: meta["slack_list"] ?? "") ?? .none, reactions: list("reactions"),
                           columns: list("columns"), position: Int(meta["position"] ?? "") ?? 0, builtin: meta["builtin"] == "true")
        let lines = Checklist.splitLines(text)
        var tasks: [SlackTask] = [], unreadable: [Int] = []
        for block in blocks(lines, tag: id) {
            if let task = block.task { tasks.append(task) } else { unreadable.append(block.head) }
        }
        return TaskFileContent(tag: tag, tasks: tasks, unreadable: unreadable)
    }

    private struct Block {
        let head: Int
        let end: Int
        let task: SlackTask?
    }

    private static func bare(_ line: String) -> String { line.hasSuffix("\r") ? String(line.dropLast()) : line }

    private static func blank(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private static func bodyStart(_ lines: [String]) -> Int {
        guard lines.first.map({ bare($0).trimmingCharacters(in: .whitespaces) }) == "---",
              let close = lines.indices.dropFirst().first(where: { bare(lines[$0]).trimmingCharacters(in: .whitespaces) == "---" }) else { return 0 }
        return close + 1
    }

    private static func headingNumber(_ line: String) -> Int? {
        let line = bare(line)
        guard line.hasPrefix("## #") else { return nil }
        let digits = line.dropFirst(4).prefix { $0.isASCII && $0.isNumber }
        let rest = line.dropFirst(4 + digits.count)
        guard !digits.isEmpty, rest.isEmpty || rest.first == " " else { return nil }
        return Int(digits)
    }

    /// Every `## #<n>` block; `task` is nil for a block missing channel or thread and for a repeat of an earlier block.
    private static func blocks(_ lines: [String], tag: String) -> [Block] {
        var heads: [Int] = []
        var fenced = false
        for index in bodyStart(lines)..<lines.count {
            let line = bare(lines[index])
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { fenced.toggle(); continue }
            if !fenced, line.hasPrefix("## ") { heads.append(index) }
        }
        var seen = Set<String>()
        var result: [Block] = []
        for (n, head) in heads.enumerated() {
            guard let number = headingNumber(lines[head]) else { continue }
            let end = n + 1 < heads.count ? heads[n + 1] : lines.count
            var task = parseTask(Array(lines[head..<end]), tag: tag, number: number)
            if let found = task, !seen.insert(found.id).inserted { task = nil }
            result.append(Block(head: head, end: end, task: task))
        }
        return result
    }

    private struct Layout {
        var fields: [String: Int] = [:]
        var fieldsEnd = 0
        var snippet: Range<Int>?
        var summary: Int?
        var next: Int?
    }

    private static func field(_ line: String) -> (key: String, value: String)? {
        let line = bare(line)
        guard line.hasPrefix("- "), let colon = line.firstIndex(of: ":") else { return nil }
        return (line[line.index(line.startIndex, offsetBy: 2)..<colon].trimmingCharacters(in: .whitespaces),
                line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
    }

    private static func layout(_ block: [String]) -> Layout {
        var found = Layout()
        var i = 1
        while i < block.count, !blank(block[i]), !bare(block[i]).hasPrefix(">") {
            if let key = field(block[i])?.key, fieldKeys.contains(key), found.fields[key] == nil { found.fields[key] = i }
            i += 1
        }
        found.fieldsEnd = i
        var j = i
        while j < block.count, blank(block[j]) { j += 1 }
        if j < block.count, bare(block[j]).hasPrefix(">") {
            var k = j
            while k < block.count, bare(block[k]).hasPrefix(">") { k += 1 }
            found.snippet = j..<k
        }
        for index in (found.snippet?.upperBound ?? i)..<block.count {
            let line = bare(block[index])
            if found.summary == nil, line.hasPrefix("Summary:") { found.summary = index }
            if found.next == nil, line.hasPrefix("Next:") { found.next = index }
        }
        return found
    }

    private static func value(_ line: String, after prefix: String) -> String {
        bare(line).dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
    }

    private static func parseTask(_ block: [String], tag: String, number: Int) -> SlackTask? {
        let found = layout(block)
        let get = { (key: String) -> String? in found.fields[key].flatMap { field(block[$0])?.value } }
        guard let channel = get("channel"), let thread = get("thread"), !thread.isEmpty else { return nil }
        let parts = channel.split(separator: " ", maxSplits: 1).map(String.init)
        guard let channelID = parts.first else { return nil }
        let name = parts.count > 1 ? String(parts[1].drop { $0 == "#" }) : ""
        var replies: Int?, atTag: Int?, atSummary: Int?
        if var text = get("replies") {
            if text.hasSuffix(")"), let open = text.range(of: " (") {
                for part in text[open.upperBound...].dropLast().components(separatedBy: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) {
                    if part.hasPrefix("at tag ") { atTag = Int(part.dropFirst(7)) }
                    if part.hasPrefix("summary at ") { atSummary = Int(part.dropFirst(11)) }
                }
                text = String(text[..<open.lowerBound])
            }
            replies = Int(text)
        }
        var snippet: String?
        if let range = found.snippet {
            snippet = block[range].map { line in
                let text = bare(line).dropFirst()
                return String(text.hasPrefix(" ") ? text.dropFirst() : text)
            }.joined(separator: "\n")
        }
        let summary = found.summary.map { value(block[$0], after: "Summary:") }.flatMap { $0.isEmpty ? nil : $0 }
        let next = found.next.map { value(block[$0], after: "Next:") }.flatMap { $0.isEmpty ? nil : $0 }
        return SlackTask(
            tag: tag, channelID: channelID, threadTS: thread, permalink: get("link") ?? "", channelName: name.isEmpty ? nil : name, snippet: snippet,
            replies: replies, repliesAtTag: atTag, lastReply: get("last reply").flatMap { ISO8601DateFormatter().date(from: $0) },
            tagged: get("tagged") ?? "", synced: get("synced"), status: get("status") ?? "", archived: get("archived") == "true",
            summary: summary, nextAction: next, summaryReplies: atSummary, number: number,
            reactions: (get("reactions") ?? "").components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    // MARK: Render

    /// A whole tag file: front matter, then one block per task ordered by number.
    public static func render(tag: SlackTag, tasks: [SlackTask]) -> String {
        var lines = frontMatter(tag)
        for task in tasks.enumerated().sorted(by: { ($0.element.number ?? Int.max, $0.offset) < ($1.element.number ?? Int.max, $1.offset) }).map(\.element) {
            lines += [""] + blockLines(task)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func tagValues(_ tag: SlackTag) -> [String] {
        [tag.name, tag.kind.rawValue, tag.slackList.rawValue, tag.reactions.joined(separator: ", "), tag.columns.joined(separator: ", "),
         String(tag.position), String(tag.builtin)]
    }

    private static func tagLine(_ key: String, _ value: String) -> String { value.isEmpty ? "\(key):" : "\(key): \(value)" }

    private static func frontMatter(_ tag: SlackTag) -> [String] {
        ["---"] + zip(tagKeys, tagValues(tag)).map(tagLine) + ["---"]
    }

    private static func flatten(_ text: String) -> String {
        text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func title(_ task: SlackTask) -> String {
        let first = (task.snippet ?? "").components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        if first.isEmpty { return "Slack thread" }
        guard first.count > titleLimit else { return first }
        return first.prefix(titleLimit - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    private static func repliesValue(_ task: SlackTask) -> String? {
        guard let replies = task.replies else { return nil }
        var parts: [String] = []
        if let atTag = task.repliesAtTag { parts.append("at tag \(atTag)") }
        if let atSummary = task.summaryReplies { parts.append("summary at \(atSummary)") }
        return parts.isEmpty ? "\(replies)" : "\(replies) (\(parts.joined(separator: ", ")))"
    }

    /// The value written per field, or nil to write none; `clear` marks fields whose absence removes an existing line.
    private static func fieldValues(_ task: SlackTask) -> [(key: String, value: String?, clear: Bool)] {
        let nonEmpty = { (text: String?) in text.flatMap { $0.isEmpty ? nil : $0 } }
        let channel = task.channelName.flatMap { $0.isEmpty ? nil : $0 }.map { "\(task.channelID) #\($0)" } ?? task.channelID
        let reactions = task.reactions.joined(separator: ", ")
        return [
            ("link", nonEmpty(task.permalink), false), ("channel", channel, false), ("thread", task.threadTS, false),
            ("status", nonEmpty(task.status), true), ("archived", task.archived ? "true" : "false", false), ("tagged", nonEmpty(task.tagged), false),
            ("synced", nonEmpty(task.synced), false), ("replies", repliesValue(task), false),
            ("last reply", task.lastReply.map { ISO8601DateFormatter().string(from: $0) }, false), ("reactions", nonEmpty(reactions), true),
        ]
    }

    private static func snippetLines(_ task: SlackTask) -> [String] {
        let text = (task.snippet ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? [] : text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n").map { $0.isEmpty ? ">" : "> \($0)" }
    }

    private static func blockLines(_ task: SlackTask) -> [String] {
        var lines = ["## #\(task.number ?? 0) \(title(task))"]
        lines += fieldValues(task).compactMap { entry in entry.value.map { "- \(entry.key): \($0)" } }
        let snippet = snippetLines(task)
        if !snippet.isEmpty { lines += [""] + snippet }
        if let summary = task.summary.map(flatten), !summary.isEmpty {
            lines += ["", "Summary: \(summary)"]
            if let next = task.nextAction.map(flatten), !next.isEmpty { lines.append("Next: \(next)") }
        }
        return lines
    }
}

// MARK: Apply

extension TaskFile {
    /// Applies one edit to the file text; lines the app does not own, line endings and the final newline stay as they were.
    public static func apply(_ op: TaskFileOp, to text: String) throws -> String {
        var doc = Doc(text)
        switch op {
        case .setStatus(let channel, let thread, let status):
            try doc.edit(channel, thread) { block, nl, _ in setField(&block, "status", status.isEmpty ? nil : status, nl) }
        case .setArchived(let channel, let thread, let archived):
            try doc.edit(channel, thread) { block, nl, _ in setField(&block, "archived", archived ? "true" : "false", nl) }
        case .upsert(let task):
            try doc.edit(task.channelID, task.threadTS) { block, nl, atEOF in rewrite(&block, task, atEOF: atEOF, nl: nl) }
        case .append(let task):
            let new = blockLines(task).map { $0 + doc.newline }
            if let last = doc.lines.last, !blank(last) { doc.lines.append(doc.newline) }
            doc.lines += new
        case .setTag(let tag):
            doc.setTag(tag)
        }
        return doc.render()
    }

    private static func setField(_ block: inout [String], _ key: String, _ value: String?, _ nl: String) {
        let found = layout(block)
        if let i = found.fields[key] {
            guard let value else { block.remove(at: i); return }
            if field(block[i])?.value != value { block[i] = "- \(key): \(value)" + (block[i].hasSuffix("\r") ? "\r" : "") }
        } else if let value {
            let at = (fieldKeys.firstIndex(of: key) ?? 0)
            let prior = fieldKeys.prefix(at).compactMap { found.fields[$0] }.max() ?? 0
            block.insert("- \(key): \(value)" + nl, at: prior + 1)
        }
    }

    private static func insertParagraph(_ block: inout [String], at p: Int, _ new: [String], atEOF: Bool, _ nl: String) {
        var add = new.map { $0 + nl }
        if p > 0, !blank(block[p - 1]) { add.insert(nl, at: 0) }
        if p < block.count ? !blank(block[p]) : !atEOF { add.append(nl) }
        block.insert(contentsOf: add, at: p)
    }

    private static func rewrite(_ block: inout [String], _ task: SlackTask, atEOF: Bool, nl: String) {
        if let number = task.number, headingNumber(block[0]) != number {
            let rest = bare(block[0]).dropFirst(4).drop { $0.isASCII && $0.isNumber }
            block[0] = "## #\(number)" + rest + (block[0].hasSuffix("\r") ? "\r" : "")
        }
        for entry in fieldValues(task) where entry.value != nil || entry.clear {
            setField(&block, entry.key, entry.value, nl)
        }
        let lines = snippetLines(task)
        if !lines.isEmpty {
            let found = layout(block)
            if let range = found.snippet {
                if block[range].map(bare) != lines { block.replaceSubrange(range, with: lines.map { $0 + nl }) }
            } else {
                insertParagraph(&block, at: found.fieldsEnd, lines, atEOF: atEOF, nl)
            }
        }
        guard let summary = task.summary.map(flatten), !summary.isEmpty else { return }
        let next = task.nextAction.map(flatten).flatMap { $0.isEmpty ? nil : $0 }
        let found = layout(block)
        let summaryLine = "Summary: \(summary)", nextLine = next.map { "Next: \($0)" }
        switch (found.summary, found.next) {
        case (let s?, let n?):
            replace(&block, s, summaryLine)
            if let nextLine { replace(&block, n, nextLine) } else { block.remove(at: n) }
        case (let s?, nil):
            replace(&block, s, summaryLine)
            if let nextLine { block.insert(nextLine + nl, at: s + 1) }
        case (nil, let n?):
            if let nextLine { replace(&block, n, nextLine) } else { block.remove(at: n) }
            block.insert(summaryLine + nl, at: n)
        case (nil, nil):
            insertParagraph(&block, at: found.snippet?.upperBound ?? found.fieldsEnd, [summaryLine] + (nextLine.map { [$0] } ?? []), atEOF: atEOF, nl)
        }
    }

    private static func replace(_ block: inout [String], _ i: Int, _ line: String) {
        if bare(block[i]) != line { block[i] = line + (block[i].hasSuffix("\r") ? "\r" : "") }
    }

    private struct Doc {
        var lines: [String]
        let trailing: Bool
        let newline: String

        init(_ text: String) {
            var parts = text.components(separatedBy: "\n")
            trailing = parts.last == ""
            if trailing { parts.removeLast() }
            let crlf = text.components(separatedBy: "\r\n").count - 1
            newline = crlf * 2 > text.components(separatedBy: "\n").count - 1 ? "\r" : ""
            lines = parts
            if !trailing, !lines.isEmpty { lines[lines.count - 1] += newline }
        }

        func render() -> String {
            var out = lines.joined(separator: "\n") + "\n"
            if !trailing {
                out.removeLast()
                if out.hasSuffix("\r") { out.removeLast() }
            }
            return out
        }

        mutating func edit(_ channel: String, _ thread: String, _ change: (inout [String], String, Bool) -> Void) throws {
            let bareLines = lines.map(TaskFile.bare)
            guard let block = TaskFile.blocks(bareLines, tag: "").first(where: { $0.task?.channelID == channel && $0.task?.threadTS == thread }) else {
                throw TaskFileError.notFound("Task \(channel)/\(thread) not found")
            }
            var part = Array(lines[block.head..<block.end])
            change(&part, newline, block.end == lines.count)
            lines.replaceSubrange(block.head..<block.end, with: part)
        }

        mutating func setTag(_ tag: SlackTag) {
            let start = TaskFile.bodyStart(lines.map(TaskFile.bare))
            guard start > 0 else {
                lines.insert(contentsOf: TaskFile.frontMatter(tag).map { $0 + newline } + [newline], at: 0)
                return
            }
            var close = start - 1
            for (key, value) in zip(TaskFile.tagKeys, TaskFile.tagValues(tag)) {
                let line = TaskFile.tagLine(key, value)
                if let i = (1..<close).first(where: { TaskFile.bare(lines[$0]).hasPrefix(key + ":") }) {
                    if TaskFile.bare(lines[i]) != line { lines[i] = line + (lines[i].hasSuffix("\r") ? "\r" : "") }
                } else {
                    lines.insert(line + newline, at: close)
                    close += 1
                }
            }
        }
    }
}
