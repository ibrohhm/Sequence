import Foundation

/// One `- [ ]` / `- [x]` line.
public struct ChecklistItem: Equatable, Sendable {
    public var text: String
    public var checked: Bool
    public var line: Int
    /// Nesting level under earlier items of its section: 0 top level, 1 a sub-item, and so on.
    public var depth = 0
    /// Leading whitespace width (tab = 4).
    var indent = 0
}

/// A `##` group of items; `title` is nil for the implicit group above the first `##`.
public struct ChecklistSection: Equatable, Sendable {
    public var title: String?
    public var line: Int?
    public var items: [ChecklistItem]
    public var done: Int { items.filter(\.checked).count }
    public var total: Int { items.count }
}

/// A markdown file with front matter `checklist: true`, parsed into sections of items.
public struct Checklist: Equatable, Sendable {
    public var title: String
    public var sections: [ChecklistSection]
    public var done: Int { sections.reduce(0) { $0 + $1.done } }
    public var total: Int { sections.reduce(0) { $0 + $1.total } }
    public var isDone: Bool { total > 0 && done == total }

    /// True when the front matter has `checklist: true`.
    public static func isChecklist(_ text: String) -> Bool {
        SlackNote.frontMatter(text.replacingOccurrences(of: "\r\n", with: "\n"))["checklist"] == "true"
    }

    enum LineKind: Equatable {
        case plain, section(String), title(String), item(ChecklistItem)
    }

    static func splitLines(_ text: String) -> [String] {
        text.components(separatedBy: "\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
    }

    /// Classifies every line; front matter and ``` fenced lines are `.plain`. Also returns where the body starts.
    static func classify(_ lines: [String]) -> (bodyStart: Int, kinds: [LineKind]) {
        var start = 0
        if lines.first?.trimmingCharacters(in: .whitespaces) == "---",
           let close = lines.indices.dropFirst().first(where: { lines[$0].trimmingCharacters(in: .whitespaces) == "---" }) {
            start = close + 1
        }
        var kinds = [LineKind](repeating: .plain, count: lines.count)
        var fenced = false
        for index in start..<lines.count {
            let line = lines[index]
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { fenced.toggle(); continue }
            if fenced { continue }
            if line.hasPrefix("## "), let name = heading(line, 3) {
                kinds[index] = .section(name)
            } else if line.hasPrefix("# "), let name = heading(line, 2) {
                kinds[index] = .title(name)
            } else if let item = item(line, index) {
                kinds[index] = .item(item)
            }
        }
        return (start, kinds)
    }

    /// Title, sections and items of a checklist file; `fileStem` names it when there is no `# ` heading.
    public static func parse(_ text: String, fileStem: String) -> Checklist {
        var title: String?
        var sections: [ChecklistSection] = [ChecklistSection(title: nil, line: nil, items: [])]
        var parents: [Int] = []
        for (index, kind) in classify(splitLines(text)).kinds.enumerated() {
            switch kind {
            case .section(let name):
                sections.append(ChecklistSection(title: name, line: index, items: []))
                parents = []
            case .title(let name): if title == nil { title = name }
            case .item(var item):
                while let last = parents.last, last >= item.indent { parents.removeLast() }
                item.depth = parents.count
                parents.append(item.indent)
                sections[sections.count - 1].items.append(item)
            case .plain: break
            }
        }
        if sections[0].items.isEmpty { sections.removeFirst() }
        return Checklist(title: title ?? fileStem, sections: sections)
    }

    /// File-name slug for a title: at most 50 characters, `checklist` when empty.
    public static func slug(_ title: String) -> String { SlackNote.slug(title, fallback: "checklist") }

    private static func heading(_ line: String, _ prefix: Int) -> String? {
        let name = line.dropFirst(prefix).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    static func item(_ line: String, _ index: Int) -> ChecklistItem? {
        let rest = line.drop { $0 == " " || $0 == "\t" }
        guard rest.count >= 6, rest.first == "-" || rest.first == "*" else { return nil }
        let chars = Array(rest.prefix(6))
        guard chars[1] == " ", chars[2] == "[", chars[4] == "]", chars[5] == " ", " xX".contains(chars[3]) else { return nil }
        let indent = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        return ChecklistItem(text: String(rest.dropFirst(6)), checked: chars[3] != " ", line: index, indent: indent)
    }
}
