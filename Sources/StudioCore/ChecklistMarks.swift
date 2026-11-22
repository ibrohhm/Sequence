import Foundation

/// Identifies an item by section title (nil = implicit group) and text.
public struct ItemKey: Hashable, Sendable {
    public var section: String?
    public var text: String
    public init(section: String?, text: String) { self.section = section; self.text = text }
}

/// What Claude changed in a checklist, derived from the edit log.
public struct ChecklistMarks: Equatable {
    public var newItems: [ItemKey: Date]
    public var claudeChecks: [String: Int]
    public var newPerSection: [String: Int]
    public var summary: String?

    /// Marks from Claude's edit rows, dropping items no longer in `checklist`; `now` anchors the summary's relative time.
    public static func compute(_ rows: [ChecklistEditRow], checklist: Checklist, now: Date) -> ChecklistMarks {
        let claude = rows.filter { $0.author == "claude" }
        var new: [ItemKey: Date] = [:]
        var checks: [String: Int] = [:]
        var counts: [String: Int] = [:]
        for row in claude {
            guard let item = row.item else {
                if row.action == "renamed", let old = row.oldText {
                    for key in new.keys where key.section == old {
                        new[ItemKey(section: row.section, text: key.text)] = new.removeValue(forKey: key)
                    }
                }
                continue
            }
            let key = ItemKey(section: row.section, text: item)
            switch row.action {
            case "added", "unchecked": new[key] = row.time
            case "checked":
                new[key] = nil
                checks[row.section ?? "", default: 0] += 1
            case "renamed":
                if let old = row.oldText, let time = new.removeValue(forKey: ItemKey(section: row.section, text: old)) { new[key] = time }
            default: break
            }
        }
        let present = Set(checklist.sections.flatMap { s in s.items.map { ItemKey(section: s.title, text: $0.text) } })
        new = new.filter { present.contains($0.key) }
        for key in new.keys { counts[key.section ?? "", default: 0] += 1 }
        return ChecklistMarks(newItems: new, claudeChecks: checks, newPerSection: counts, summary: summary(claude, now: now))
    }

    private static func summary(_ rows: [ChecklistEditRow], now: Date) -> String? {
        guard let latest = rows.map(\.time).max() else { return nil }
        let parts = [("checked", "ticked"), ("added", "added"), ("unchecked", "unticked"), ("renamed", "renamed"), ("moved", "moved"), ("deleted", "deleted")]
            .compactMap { action, verb -> String? in
                let n = rows.filter { $0.action == action }.count
                return n > 0 ? "\(verb) \(n)" : nil
            }
        guard !parts.isEmpty else { return nil }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        let list = parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " and " + parts.last! : parts[0]
        return "Claude \(list), \(formatter.localizedString(for: latest, relativeTo: now))"
    }
}
