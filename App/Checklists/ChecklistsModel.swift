import SwiftUI
import StudioCore

/// Loads the vault's checklists for the Checklists page and writes ticks back to their files.
@MainActor
final class ChecklistsModel: ObservableObject {
    @Published private(set) var entries: [ChecklistEntry] = []
    @Published private(set) var loaded = false
    /// The shown checklist's vault-relative path.
    @Published var selected: String?
    /// Claude's changes to the shown checklist; filled by the edit-log marks.
    @Published private(set) var marks: ChecklistMarks?
    private var root: URL?
    private var generation = 0

    var active: [ChecklistEntry] { entries.filter { !$0.checklist.isDone } }
    var done: [ChecklistEntry] { entries.filter(\.checklist.isDone) }
    var current: ChecklistEntry? { entries.first { $0.relPath == selected } }

    /// Re-indexes `root` off the main thread; keeps the selection when it still exists, else picks the newest active checklist.
    func refresh(root: URL?) {
        generation += 1
        let ticket = generation
        if root != self.root { entries = []; loaded = false; selected = nil; self.root = root }
        guard let root else { entries = []; loaded = true; return }
        Task {
            let found = await Task.detached { ChecklistStore.index(root: root) }.value
            guard ticket == generation else { return }
            entries = found
            loaded = true
            if current == nil { selected = (active.first ?? found.first)?.relPath }
        }
    }

    /// Applies `op` to the file and re-indexes; returns the error text when the file was left untouched.
    func apply(_ op: ChecklistOp, to entry: ChecklistEntry) -> String? {
        defer { refresh(root: root) }
        do {
            let updated = try ChecklistStore.apply(op, at: entry.url)
            if let index = entries.firstIndex(where: { $0.relPath == entry.relPath }) { entries[index].checklist = updated }
            return nil
        } catch let error as ChecklistError {
            return "\(entry.checklist.title): \(error.message)"
        } catch ChecklistStoreError.notUTF8 {
            return "\(entry.relPath) is not UTF-8 text, so it was not changed."
        } catch {
            return "\(entry.checklist.title): \(error.localizedDescription)"
        }
    }

    /// The `ItemRef` for the item at `index` in `section`: its trimmed text plus how many items before it share that text.
    static func ref(_ section: ChecklistSection, _ index: Int) -> ItemRef {
        let text = section.items[index].text.trimmingCharacters(in: .whitespaces)
        let occurrence = section.items[..<index].filter { $0.text.trimmingCharacters(in: .whitespaces) == text }.count
        return ItemRef(section: section.title, item: text, occurrence: occurrence)
    }

    /// Folded section titles of a checklist (`""` = the implicit group), saved under `<vaultID>/<relPath>`.
    static func folded(vault: UUID?, relPath: String) -> Set<String> {
        guard let vault else { return [] }
        let all = UserDefaults.standard.dictionary(forKey: "checklistFolded") as? [String: [String]] ?? [:]
        return Set(all["\(vault.uuidString)/\(relPath)"] ?? [])
    }

    static func setFolded(_ folded: Set<String>, vault: UUID?, relPath: String) {
        guard let vault else { return }
        var all = UserDefaults.standard.dictionary(forKey: "checklistFolded") as? [String: [String]] ?? [:]
        let key = "\(vault.uuidString)/\(relPath)"
        if folded.isEmpty { all[key] = nil } else { all[key] = folded.sorted() }
        UserDefaults.standard.set(all, forKey: "checklistFolded")
    }
}
