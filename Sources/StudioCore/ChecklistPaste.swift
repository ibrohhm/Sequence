import Foundation

/// Turns typed or pasted text into checklist lines.
public enum ChecklistPaste {
    public enum Line: Equatable, Sendable {
        case item(String, checked: Bool)
        case section(String)
    }

    /// One line per non-empty input line: `## x` is a section, `- [ ] x` / `- [x] x` an item with that state, anything else an open item.
    public static func lines(_ text: String) -> [Line] {
        Checklist.splitLines(text).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { return nil }
            if line.hasPrefix("## ") {
                let name = line.dropFirst(3).trimmingCharacters(in: .whitespaces)
                return name.isEmpty ? .item(line, checked: false) : .section(name)
            }
            if let item = Checklist.item(line, 0) {
                let text = item.text.trimmingCharacters(in: .whitespaces)
                return text.isEmpty ? nil : .item(text, checked: item.checked)
            }
            return .item(line, checked: false)
        }
    }

    /// The section name when a one-line add row starts with `# ` or `## `, else nil (multi-line text goes through `lines`).
    public static func sectionName(_ text: String) -> String? {
        if text.contains(where: \.isNewline) { return nil }
        let line = text.trimmingCharacters(in: .whitespaces)
        for prefix in ["## ", "# "] where line.hasPrefix(prefix) {
            let name = line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : name
        }
        return nil
    }
}

extension ChecklistSection {
    /// The `ItemRef` for the item at `index`: its trimmed text plus how many items before it share that text.
    public func ref(_ index: Int) -> ItemRef {
        let text = items[index].text.trimmingCharacters(in: .whitespaces)
        let occurrence = items[..<index].filter { $0.text.trimmingCharacters(in: .whitespaces) == text }.count
        return ItemRef(section: title, item: text, occurrence: occurrence)
    }
}

extension Checklist {
    /// Adds `lines` in order after item `after` of `section` (nil = end of the section); returns the text and where the next line would go.
    public static func paste(_ lines: [ChecklistPaste.Line], section: String?, after: Int?, into text: String) throws -> (text: String, section: String?, after: Int?) {
        var text = text
        var section = section?.trimmingCharacters(in: .whitespaces)
        var after = after
        for line in lines {
            switch line {
            case .item(let item, let checked):
                let anchor = after.flatMap { i in group(section, in: text).map { $0.ref(i) } }
                text = try apply(.addItem(section: section, text: item, after: anchor), to: text)
                guard let added = group(section, in: text) else { continue }
                let index = after.map { $0 + 1 } ?? added.items.count - 1
                if checked { text = try apply(.setChecked(added.ref(index), true), to: text) }
                after = index
            case .section(let title):
                text = try apply(.addSection(title: title, after: section), to: text)
                section = title
                after = nil
            }
        }
        return (text, section, after)
    }

    private static func group(_ title: String?, in text: String) -> ChecklistSection? {
        parse(text, fileStem: "").sections.first { $0.title == title }
    }
}
