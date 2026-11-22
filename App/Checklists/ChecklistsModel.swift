import SwiftUI
import StudioCore

/// Loads the vault's checklists for the Checklists page and writes ticks back to their files.
@MainActor
final class ChecklistsModel: ObservableObject {
    @Published private(set) var entries: [ChecklistEntry] = []
    @Published private(set) var loaded = false
    /// The shown checklist's vault-relative path; changing it marks the previous one seen.
    @Published var selected: String? {
        didSet {
            guard selected != oldValue else { return }
            if shown, let oldValue { markSeen(oldValue) }
            marks = nil
            loadMarks()
        }
    }
    /// Claude's changes to the shown checklist since it was last left.
    @Published private(set) var marks: ChecklistMarks?
    /// A just-created checklist whose detail opens with an empty item row focused.
    var startDraft: String?
    private var root: URL?
    private var vault: UUID?
    /// True from a page refresh until `leave`, so only a checklist the user had on screen is marked seen.
    private var shown = false
    private var generation = 0
    private var marksGeneration = 0
    private let edits = ChecklistEditReader()
    /// Per checklist, when the edit-log read now on screen started; leaving marks the checklist seen up to that time.
    private var lastRead: [String: Date] = [:]
    nonisolated(unsafe) private var terminateObserver: NSObjectProtocol?

    init() {
        terminateObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.leave() }
        }
    }

    deinit {
        if let terminateObserver { NotificationCenter.default.removeObserver(terminateObserver) }
    }

    var active: [ChecklistEntry] { entries.filter { !$0.checklist.isDone } }
    var done: [ChecklistEntry] { entries.filter(\.checklist.isDone) }
    var current: ChecklistEntry? { entries.first { $0.relPath == selected } }

    /// Re-indexes `root` off the main thread and re-reads Claude's marks; keeps the selection when it still exists, else picks the newest active checklist.
    func refresh(root: URL?, vault: UUID?) {
        generation += 1
        let ticket = generation
        if root != self.root { entries = []; loaded = false; selected = nil; lastRead = [:]; self.root = root }
        self.vault = vault
        shown = true
        guard let root else { entries = []; loaded = true; return }
        Task {
            let found = await Task.detached { ChecklistStore.index(root: root) }.value
            guard ticket == generation else { return }
            entries = found
            loaded = true
            if current == nil { selected = (active.first ?? found.first)?.relPath } else { loadMarks() }
        }
    }

    /// The user left the shown checklist (page switch, window close, quit): it counts as seen up to the last read shown.
    func leave() {
        guard shown else { return }
        shown = false
        if let selected { markSeen(selected) }
        marks = nil
    }

    /// Reads Claude's edit-log rows for the shown checklist since it was last seen.
    private func loadMarks() {
        marksGeneration += 1
        let ticket = marksGeneration
        guard let vault, let path = selected else { marks = nil; return }
        let since = Self.seen(vault: vault, relPath: path)
        let readAt = Date()
        Task {
            let rows = await edits.rows(vault: vault.uuidString, path: path, since: since)
            guard ticket == marksGeneration, let checklist = current?.checklist else { return }
            marks = ChecklistMarks.compute(rows, checklist: checklist, now: Date())
            lastRead[path] = readAt
        }
    }

    /// Moves seen to the start of the last read shown, so an edit logged after it still shows next time; unchanged when no read finished.
    private func markSeen(_ relPath: String) {
        guard let vault, let readAt = lastRead.removeValue(forKey: relPath) else { return }
        var all = UserDefaults.standard.dictionary(forKey: "checklistSeen") as? [String: Double] ?? [:]
        all["\(vault.uuidString)/\(relPath)"] = readAt.timeIntervalSince1970
        UserDefaults.standard.set(all, forKey: "checklistSeen")
    }

    /// When the user last left a checklist; distant past when never, so every Claude edit shows.
    private static func seen(vault: UUID, relPath: String) -> Date {
        let all = UserDefaults.standard.dictionary(forKey: "checklistSeen") as? [String: Double] ?? [:]
        return all["\(vault.uuidString)/\(relPath)"].map(Date.init(timeIntervalSince1970:)) ?? .distantPast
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

/// Reads the checklist edit log off the main thread, keeping one database connection.
private actor ChecklistEditReader {
    private var store: SlackTaskStore?

    func rows(vault: String, path: String, since: Date) -> [StudioCore.ChecklistEditRow] {
        if store == nil { store = try? SlackTaskStore() }
        return (try? store?.checklistEdits(vault: vault, path: path, since: since)) ?? []
    }
}
