import Foundation

/// Points at one item: its section title (nil = implicit group) and the n-th item with that text.
public struct ItemRef: Codable, Equatable, Sendable {
    public var section: String?
    public var item: String
    public var occurrence: Int
    public init(section: String?, item: String, occurrence: Int = 0) {
        self.section = section; self.item = item; self.occurrence = occurrence
    }
}

public enum MoveDirection: String, Codable, Sendable { case up, down, intoAbove, outToNext }

public enum ChecklistError: Error, Equatable {
    case notFound(String), sectionExists(String)

    /// Human-readable description, mirrored by the MCP port.
    public var message: String {
        switch self {
        case .notFound(let text): return text
        case .sectionExists(let title): return "Section \"\(title)\" already exists"
        }
    }
}

/// One edit to a checklist file; JSON shape is `{"op": <case name>, ...named fields}`.
public enum ChecklistOp: Codable, Equatable, Sendable {
    case setChecked(ItemRef, Bool)
    case addItem(section: String?, text: String, after: ItemRef?)
    case addSection(title: String, after: String?)
    case renameItem(ItemRef, to: String)
    case renameSection(String, to: String)
    case renameTitle(String)
    case moveItem(ItemRef, MoveDirection)
    case moveSection(String, MoveDirection)
    case deleteItem(ItemRef)
    case deleteSection(String)

    private enum Key: String, CodingKey { case op, ref, checked, section, text, after, title, to, direction }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        switch try c.decode(String.self, forKey: .op) {
        case "setChecked": self = .setChecked(try c.decode(ItemRef.self, forKey: .ref), try c.decode(Bool.self, forKey: .checked))
        case "addItem":
            self = .addItem(section: try c.decodeIfPresent(String.self, forKey: .section), text: try c.decode(String.self, forKey: .text),
                            after: try c.decodeIfPresent(ItemRef.self, forKey: .after))
        case "addSection": self = .addSection(title: try c.decode(String.self, forKey: .title), after: try c.decodeIfPresent(String.self, forKey: .after))
        case "renameItem": self = .renameItem(try c.decode(ItemRef.self, forKey: .ref), to: try c.decode(String.self, forKey: .to))
        case "renameSection": self = .renameSection(try c.decode(String.self, forKey: .section), to: try c.decode(String.self, forKey: .to))
        case "renameTitle": self = .renameTitle(try c.decode(String.self, forKey: .title))
        case "moveItem": self = .moveItem(try c.decode(ItemRef.self, forKey: .ref), try c.decode(MoveDirection.self, forKey: .direction))
        case "moveSection": self = .moveSection(try c.decode(String.self, forKey: .section), try c.decode(MoveDirection.self, forKey: .direction))
        case "deleteItem": self = .deleteItem(try c.decode(ItemRef.self, forKey: .ref))
        case "deleteSection": self = .deleteSection(try c.decode(String.self, forKey: .section))
        case let other: throw DecodingError.dataCorruptedError(forKey: .op, in: c, debugDescription: "unknown op \(other)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        switch self {
        case .setChecked(let ref, let checked): try c.encode("setChecked", forKey: .op); try c.encode(ref, forKey: .ref); try c.encode(checked, forKey: .checked)
        case .addItem(let section, let text, let after):
            try c.encode("addItem", forKey: .op); try c.encode(section, forKey: .section); try c.encode(text, forKey: .text); try c.encode(after, forKey: .after)
        case .addSection(let title, let after): try c.encode("addSection", forKey: .op); try c.encode(title, forKey: .title); try c.encode(after, forKey: .after)
        case .renameItem(let ref, let to): try c.encode("renameItem", forKey: .op); try c.encode(ref, forKey: .ref); try c.encode(to, forKey: .to)
        case .renameSection(let section, let to): try c.encode("renameSection", forKey: .op); try c.encode(section, forKey: .section); try c.encode(to, forKey: .to)
        case .renameTitle(let title): try c.encode("renameTitle", forKey: .op); try c.encode(title, forKey: .title)
        case .moveItem(let ref, let dir): try c.encode("moveItem", forKey: .op); try c.encode(ref, forKey: .ref); try c.encode(dir, forKey: .direction)
        case .moveSection(let section, let dir): try c.encode("moveSection", forKey: .op); try c.encode(section, forKey: .section); try c.encode(dir, forKey: .direction)
        case .deleteItem(let ref): try c.encode("deleteItem", forKey: .op); try c.encode(ref, forKey: .ref)
        case .deleteSection(let section): try c.encode("deleteSection", forKey: .op); try c.encode(section, forKey: .section)
        }
    }
}

extension Checklist {
    /// A new checklist file: front matter, title and one empty `##` group per section.
    public static func create(title: String, sections: [String]) -> String {
        "---\nchecklist: true\n---\n# \(flatten(title))\n\n" + sections.map { "## \(flatten($0))\n\n" }.joined()
    }

    /// Applies one edit to the file text; every other line, its ending and the final newline stay as they were.
    public static func apply(_ op: ChecklistOp, to text: String) throws -> String {
        var doc = Doc(text)
        switch op {
        case .setChecked(let ref, let checked):
            let i = try doc.find(ref)
            var chars = Array(doc.lines[i])
            chars[doc.indent(i) + 3] = checked ? "x" : " "
            doc.lines[i] = String(chars)
        case .addItem(let title, let itemText, let after):
            if let after {
                let i = try doc.find(after)
                let rest = doc.lines[i].dropFirst(doc.indent(i))
                doc.lines.insert(String(doc.lines[i].prefix(doc.indent(i))) + "\(rest.first!) [ ] " + flatten(itemText), at: doc.blockEnd(i))
            } else {
                let sec = try doc.section(title)
                doc.lines.insert("- [ ] " + flatten(itemText), at: doc.endOfItems(sec))
            }
        case .addSection(let title, let after):
            let name = flatten(title)
            if doc.sections.contains(where: { $0.title == name }) { throw ChecklistError.sectionExists(name) }
            let at = after == nil ? doc.tightEnd(0, doc.lines.count) : doc.tightEnd(try doc.section(after).head!, try doc.section(after).end)
            var block = at > 0 ? ["", "## " + name] : ["## " + name]
            if at < doc.lines.count, !doc.lines[at].trimmingCharacters(in: .whitespaces).isEmpty { block.append("") }
            doc.lines.insert(contentsOf: block, at: at)
        case .renameItem(let ref, let to):
            let i = try doc.find(ref)
            doc.lines[i] = String(doc.lines[i].prefix(doc.indent(i) + 6)) + flatten(to)
        case .renameSection(let title, let to):
            let sec = try doc.section(title)
            let name = flatten(to)
            if name != sec.title, doc.sections.contains(where: { $0.title == name }) { throw ChecklistError.sectionExists(name) }
            doc.lines[sec.head!] = "## " + name
        case .renameTitle(let title):
            if let i = doc.kinds.firstIndex(where: { if case .title = $0 { return true }; return false }) {
                doc.lines[i] = "# " + flatten(title)
            } else {
                var block = ["# " + flatten(title)]
                if doc.bodyStart < doc.lines.count, !doc.lines[doc.bodyStart].trimmingCharacters(in: .whitespaces).isEmpty { block.append("") }
                doc.lines.insert(contentsOf: block, at: doc.bodyStart)
            }
        case .moveItem(let ref, let dir):
            let i = try doc.find(ref)
            guard let target = doc.itemTarget(i, dir) else { return text }
            doc.move(i, doc.blockEnd(i), to: target)
        case .moveSection(let title, let dir):
            let sec = try doc.section(title)
            let named = doc.sections.filter { $0.head != nil }
            let pos = named.firstIndex { $0.head == sec.head }!
            let pair = dir == .up ? pos - 1 : dir == .down ? pos : -1
            guard pair >= 0, pair + 1 < named.count else { return text }
            let a = named[pair], b = named[pair + 1]
            let a1 = doc.tightEnd(a.head!, a.end), b1 = doc.tightEnd(b.head!, b.end)
            let lines = doc.lines
            doc.lines = Array(lines[..<a.head!]) + lines[b.head!..<b1] + lines[a1..<b.head!] + lines[a.head!..<a1] + lines[b1...]
        case .deleteItem(let ref):
            let i = try doc.find(ref)
            doc.lines.removeSubrange(i..<doc.blockEnd(i))
        case .deleteSection(let title):
            let sec = try doc.section(title)
            var gone = Set([sec.head!])
            for i in doc.items(sec) { gone.formUnion(i..<doc.blockEnd(i)) }
            doc.lines = doc.lines.enumerated().filter { !gone.contains($0.offset) }.map(\.element)
        }
        return doc.render()
    }

    private static func flatten(_ text: String) -> String {
        text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    private struct Sec { var title: String?; var head: Int?; var start: Int; var end: Int }

    private struct Doc {
        var lines: [String]
        var trailing: Bool
        let crlf: Bool
        let bodyStart: Int
        let kinds: [LineKind]

        init(_ text: String) {
            var parts = text.components(separatedBy: "\n")
            trailing = parts.last == ""
            if trailing { parts.removeLast() }
            crlf = text.contains("\r\n")
            lines = parts.map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
            (bodyStart, kinds) = Checklist.classify(lines)
        }

        func render() -> String {
            lines.joined(separator: crlf ? "\r\n" : "\n") + (trailing ? (crlf ? "\r\n" : "\n") : "")
        }

        var sections: [Sec] {
            let heads = kinds.indices.filter { if case .section = kinds[$0] { return true }; return false }
            var result = [Sec(title: nil, head: nil, start: bodyStart, end: heads.first ?? lines.count)]
            for (n, h) in heads.enumerated() {
                guard case .section(let name) = kinds[h] else { continue }
                result.append(Sec(title: name, head: h, start: h + 1, end: n + 1 < heads.count ? heads[n + 1] : lines.count))
            }
            return result
        }

        func section(_ title: String?) throws -> Sec {
            let name = title?.trimmingCharacters(in: .whitespaces)
            guard let sec = sections.first(where: { $0.title == name }) else { throw ChecklistError.notFound("Section \"\(name ?? "")\" not found") }
            return sec
        }

        func items(_ sec: Sec) -> [Int] {
            (sec.start..<sec.end).filter { if case .item = kinds[$0] { return true }; return false }
        }

        func find(_ ref: ItemRef) throws -> Int {
            let sec = try section(ref.section)
            let want = ref.item.trimmingCharacters(in: .whitespaces)
            let hits = items(sec).filter { if case .item(let item) = kinds[$0] { return item.text.trimmingCharacters(in: .whitespaces) == want }; return false }
            guard ref.occurrence >= 0, ref.occurrence < hits.count else {
                throw ChecklistError.notFound("Item \"\(want)\" not found" + (sec.title.map { " in section \"\($0)\"" } ?? ""))
            }
            return hits[ref.occurrence]
        }

        func indent(_ i: Int) -> Int { lines[i].prefix { $0 == " " || $0 == "\t" }.count }

        func blockEnd(_ i: Int) -> Int {
            var j = i + 1
            while j < lines.count, kinds[j] == .plain, !lines[j].trimmingCharacters(in: .whitespaces).isEmpty, indent(j) > indent(i) { j += 1 }
            return j
        }

        func tightEnd(_ from: Int, _ to: Int) -> Int {
            var end = to
            while end > from, lines[end - 1].trimmingCharacters(in: .whitespaces).isEmpty { end -= 1 }
            return end
        }

        func afterHeading(_ sec: Sec) -> Int {
            if let head = sec.head { return head + 1 }
            if let title = (bodyStart..<sec.end).first(where: { if case .title = kinds[$0] { return true }; return false }) { return title + 1 }
            return bodyStart
        }

        func endOfItems(_ sec: Sec) -> Int { items(sec).last.map(blockEnd) ?? afterHeading(sec) }

        func itemTarget(_ i: Int, _ dir: MoveDirection) -> Int? {
            let all = sections
            let sec = all.first { $0.start <= i && i < $0.end }!
            let siblings = items(sec)
            let pos = siblings.firstIndex(of: i)!
            let nav = all.filter { $0.head != nil || !items($0).isEmpty }
            let at = nav.firstIndex { $0.head == sec.head }!
            switch dir {
            case .up: return pos > 0 ? siblings[pos - 1] : nil
            case .down: return pos + 1 < siblings.count ? blockEnd(siblings[pos + 1]) : nil
            case .intoAbove: return at > 0 ? endOfItems(nav[at - 1]) : nil
            case .outToNext: return at + 1 < nav.count ? (items(nav[at + 1]).first ?? afterHeading(nav[at + 1])) : nil
            }
        }

        mutating func move(_ s: Int, _ e: Int, to target: Int) {
            let block = Array(lines[s..<e])
            lines.removeSubrange(s..<e)
            lines.insert(contentsOf: block, at: target > e ? target - block.count : target)
        }
    }
}
