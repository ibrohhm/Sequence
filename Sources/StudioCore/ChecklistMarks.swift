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
        var ticked: Set<ItemKey> = []
        for row in claude {
            guard let item = row.item else {
                if row.action == "renamed", row.section != nil, let old = row.oldText {
                    for key in new.keys where key.section == old {
                        new[ItemKey(section: row.section, text: key.text)] = new.removeValue(forKey: key)
                    }
                    for key in ticked where key.section == old {
                        ticked.remove(key)
                        ticked.insert(ItemKey(section: row.section, text: key.text))
                    }
                }
                continue
            }
            let key = ItemKey(section: row.section, text: item.trimmingCharacters(in: .whitespaces))
            switch row.action {
            case "added": new[key] = row.time
            case "unchecked":
                new[key] = row.time
                ticked.remove(key)
            case "checked":
                new[key] = nil
                ticked.insert(key)
            case "renamed":
                guard let old = row.oldText else { break }
                let oldKey = ItemKey(section: row.section, text: old.trimmingCharacters(in: .whitespaces))
                if let time = new.removeValue(forKey: oldKey) { new[key] = time }
                if ticked.remove(oldKey) != nil { ticked.insert(key) }
            default: break
            }
        }
        var checked: Set<ItemKey> = []
        var present: Set<ItemKey> = []
        for section in checklist.sections {
            for item in section.items {
                let key = ItemKey(section: section.title, text: item.text.trimmingCharacters(in: .whitespaces))
                present.insert(key)
                if item.checked { checked.insert(key) }
            }
        }
        new = new.filter { present.contains($0.key) }
        var counts: [String: Int] = [:]
        var checks: [String: Int] = [:]
        for key in new.keys { counts[key.section ?? "", default: 0] += 1 }
        for key in ticked where checked.contains(key) { checks[key.section ?? "", default: 0] += 1 }
        return ChecklistMarks(newItems: new, claudeChecks: checks, newPerSection: counts, summary: summary(claude, now: now))
    }

    private static func summary(_ rows: [ChecklistEditRow], now: Date) -> String? {
        guard let latest = rows.map(\.time).max() else { return nil }
        let parts = [("checked", "ticked"), ("added", "added"), ("unchecked", "unticked"), ("renamed", "renamed"), ("moved", "moved"), ("deleted", "deleted")]
            .compactMap { action, verb -> String? in
                let itemOnly = ["checked", "added", "unchecked"].contains(action)
                let n = rows.filter { $0.action == action && (!itemOnly || $0.item != nil) }.count
                return n > 0 ? "\(verb) \(n)" : nil
            }
        guard !parts.isEmpty else { return nil }
        let list = parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " and " + parts.last! : parts[0]
        return "Claude \(list), \(ago(latest, now: now))"
    }

    /// The chip on an item Claude added or un-checked, like "new · Claude 12m ago".
    public static func newChip(_ time: Date, now: Date) -> String { "new · Claude \(ago(time, now: now))" }

    /// English abbreviated relative time, like "12m ago".
    public static func ago(_ time: Date, now: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: time, relativeTo: now)
    }
}
