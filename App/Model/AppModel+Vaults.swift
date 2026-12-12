import AppKit
import StudioCore

extension AppModel {
    var vaults: [Vault] { store.vaults }

    /// The vault whose folder is open.
    var activeVault: Vault? { vaults.first { $0.path == rootFolder?.standardizedFileURL.path } }

    func chooseRoot() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Use as Vault"
        if panel.runModal() == .OK, let url = panel.url { openRoot(url) }
    }

    func switchVault(_ vault: Vault) {
        guard FileManager.default.fileExists(atPath: vault.path) else { notice = "\(vault.name) is missing from disk."; return }
        openRoot(vault.url)
    }

    func createVault(named name: String) {
        var created: Vault?
        perform {
            try store.update { created = try $0.create(named: name, in: VaultList.defaultBase()) }
        }
        if let created { openRoot(created.url) }
    }

    private func updateVaults(_ change: (inout VaultList) -> Void) {
        do { try store.update(change) } catch { notice = error.localizedDescription }
    }

    func openRoot(_ url: URL) {
        if session?.isDirty == true {
            notice = "Save or discard your changes before switching folders."
            return
        }
        do {
            let left = try SequenceFolder.migrate(root: url)
            if !left.isEmpty { notice = "Not moved to .sequence, a file with that name is already there: \(left.joined(separator: ", "))" }
        } catch {
            notice = "Could not move Sequence's files to .sequence: \(error.localizedDescription)"
        }
        rootFolder = url
        sidebarFocus = nil
        newItem = nil
        expansion = FolderExpansion(states: savedExpansion[url.standardizedFileURL.path] ?? [:])
        recent = RecentFiles(paths: savedRecent[url.standardizedFileURL.path] ?? [])
        bookmarks = Bookmarks(paths: savedBookmarks[url.standardizedFileURL.path] ?? [])
        defaults.set(url.path, forKey: "rootFolder")
        updateVaults { $0.lastOpened = $0.add(folder: url).id.uuidString }
        store.activePath = url.standardizedFileURL.path
        session = nil
        selection = nil
        showTasks = false
        showChecklists = false
        rescan()
        watcher?.stop()
        watcher = FolderWatcher(root: url) { [weak self] in
            Task { @MainActor in self?.folderChanged() }
        }
    }

    private var savedExpansion: [String: [String: Bool]] {
        defaults.dictionary(forKey: "folderExpansion") as? [String: [String: Bool]] ?? [:]
    }

    func saveExpansion() {
        guard let root = rootFolder?.standardizedFileURL.path else { return }
        var all = savedExpansion
        all[root] = expansion.states
        defaults.set(all, forKey: "folderExpansion")
    }

    private var savedRecent: [String: [String]] {
        defaults.dictionary(forKey: "recentFiles") as? [String: [String]] ?? [:]
    }

    func recordRecent(_ file: URL) {
        guard let root = rootFolder?.standardizedFileURL.path else { return }
        recent.opened(file.standardizedFileURL.path)
        var all = savedRecent
        all[root] = recent.paths
        defaults.set(all, forKey: "recentFiles")
    }

    private var savedBookmarks: [String: [String]] {
        defaults.dictionary(forKey: "bookmarks") as? [String: [String]] ?? [:]
    }

    func toggleBookmark(_ file: URL) {
        bookmarks.toggle(file.standardizedFileURL.path)
        saveBookmarks()
    }

    func saveBookmarks() {
        guard let root = rootFolder?.standardizedFileURL.path else { return }
        var all = savedBookmarks
        all[root] = bookmarks.paths
        defaults.set(all, forKey: "bookmarks")
    }

    func isExpanded(_ folder: URL, default fallback: Bool) -> Bool {
        expansion.isExpanded(folder.standardizedFileURL.path, default: fallback)
    }

    func setExpanded(_ folder: URL, _ expanded: Bool) {
        expansion.set(folder.standardizedFileURL.path, expanded: expanded)
        saveExpansion()
    }

    func rescan() {
        guard let rootFolder else { tree = []; return }
        tree = (try? LibraryScanner.scan(rootFolder, showClaudeFiles: showClaudeFiles)) ?? []
    }

    private func folderChanged() {
        rescan()
        if showChecklists { checklists.refresh(root: rootFolder) }
        guard let session else { return }
        switch session.diskDidChange() {
        case .none: break
        case .reloaded: scheduleRender(debounce: false)
        case .conflict: showConflict = true
        case .fileMissing: notice = "\(session.url.lastPathComponent) was deleted or moved. Your text is still in the editor; Save writes it back."
        }
    }
}
