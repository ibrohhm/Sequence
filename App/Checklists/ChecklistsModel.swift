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
    /// A just-created checklist whose detail opens with an empty item row focused.
    var startDraft: String?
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

    /// Applies `op` to the file; returns the updated checklist, or nil after passing the error text to `failed`.
    @discardableResult
    func apply(_ op: ChecklistOp, to entry: ChecklistEntry, failed: (String) -> Void) -> Checklist? {
        edit(entry, failed: failed) { try Checklist.apply(op, to: $0) }
    }

    /// Writes `change` to the file and patches `entries` from the result; the folder watcher re-indexes later.
    @discardableResult
    func edit(_ entry: ChecklistEntry, failed: (String) -> Void, _ change: (String) throws -> String) -> Checklist? {
        do {
            let updated = try ChecklistStore.edit(at: entry.url, change)
            if let index = entries.firstIndex(where: { $0.relPath == entry.relPath }) {
                entries[index].checklist = updated
                entries[index].modified = Date()
            }
            return updated
        } catch let error as ChecklistError {
            failed("\(entry.checklist.title): \(error.message)")
        } catch ChecklistStoreError.notUTF8 {
            failed("\(entry.relPath) is not UTF-8 text, so it was not changed.")
        } catch {
            failed("\(entry.checklist.title): \(error.localizedDescription)")
        }
        return nil
    }

    /// Creates `checklists/<slug>.md`, selects it and asks its detail to open with an empty item row.
    func create(title: String) throws {
        guard let root else { return }
        let url = try ChecklistStore.create(title: title, root: root)
        let prefix = root.resolvingSymlinksInPath().path + "/"
        let resolved = url.resolvingSymlinksInPath().path
        let relPath = resolved.hasPrefix(prefix) ? String(resolved.dropFirst(prefix.count)) : url.lastPathComponent
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        entries.insert(ChecklistEntry(url: url, relPath: relPath, checklist: Checklist.parse(text, fileStem: url.deletingPathExtension().lastPathComponent), modified: Date()), at: 0)
        selected = relPath
        startDraft = relPath
    }

    /// Drops a deleted checklist at once instead of waiting for the watcher.
    func remove(_ relPath: String) {
        entries.removeAll { $0.relPath == relPath }
        if current == nil { selected = (active.first ?? entries.first)?.relPath }
    }

    /// The `ItemRef` for the item at `index` in `section`.
    static func ref(_ section: ChecklistSection, _ index: Int) -> ItemRef { section.ref(index) }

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
