import SwiftUI
import Network
import StudioCore

/// The one-time move of Slack tasks from the database into the work vault, started once per launch.
enum LaunchMigration {
    /// The `plantuml-flows` vault the existing tasks move to.
    static let targetID = "4449187C-70AF-4702-B7D4-F734FE5217D1"

    static let outcome = Task.detached(priority: .userInitiated) {
        TaskMigration.run(dbPath: SlackTaskStore.defaultPath(), vaults: VaultList.load(from: VaultList.defaultFile()), targetID: targetID, today: Date())
    }

    static let blockedMessage = "Your Slack tasks have not moved into this vault yet, so no tag files can be created here. Sequence retries the move at the next launch."

    /// Whether `root` is the target vault and the database still holds tasks to move into it.
    static func blocksTagFiles(in root: URL) -> Bool {
        TaskMigration.blocksTagFiles(in: root, dbPath: SlackTaskStore.defaultPath(), vaults: VaultList.load(from: VaultList.defaultFile()), targetID: targetID)
    }
}

/// Loads the open vault's tag files for the Tasks page and the list pages, and keeps them fresh while the board is open.
@MainActor
final class SlackTasksModel: ObservableObject {
    static let tasksPage = "tasks"

    @Published private(set) var tags: [SlackTag] = []
    @Published private(set) var tasks: [SlackTask] = []
    /// Thread key → note file in the vault the notes were last looked up in.
    @Published private(set) var noteIndex: [String: URL] = [:]
    private var noteRoot: URL?
    @Published private(set) var selectedPage: String = UserDefaults.standard.string(forKey: "slackTagSelected") ?? SlackTasksModel.tasksPage
    @Published private(set) var collapsed: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "slackTagsCollapsed") ?? [])
    @Published private(set) var addTagID: String = UserDefaults.standard.string(forKey: "slackAddTag") ?? "todo"
    @Published var showArchived = false
    @Published var notice: String?
    @Published private(set) var syncing: Set<String> = []
    @Published private(set) var online = true
    /// The card just archived, while its Undo toast shows.
    @Published private(set) var lastArchived: SlackTask?

    private var store: VaultTaskStore?
    private var root: URL?
    /// Whether a vault is open.
    @Published private(set) var hasVault = false
    /// Whether the open vault's tags have been read since it was opened.
    @Published private(set) var tagsLoaded = false
    /// The open vault has no tag files and is waiting for the launch migration, so none may be created yet.
    @Published private(set) var awaitingMigration = false
    /// Why this launch's migration was skipped, if it was.
    @Published private(set) var migrationSkipped: String?
    /// Set once the launch migration has finished; nothing loads before.
    private var ready = false
    /// Loads every tag's cards regardless of page (Home).
    private let allTags: Bool

    init(allTags: Bool = false) { self.allTags = allTags }
    private var lastVersion: Date?
    private var polling: Task<Void, Never>?
    private var noticeClear: Task<Void, Never>?
    private var showingError = false
    private var syncTasks: [String: Task<Void, Never>] = [:]
    private var pathMonitor: NWPathMonitor?
    private var undoClear: Task<Void, Never>?

    var isTasksPage: Bool { selectedPage == Self.tasksPage }
    var boardTags: [SlackTag] { tags.filter { $0.kind == .board } }
    var listTags: [SlackTag] { tags.filter { $0.kind == .list } }
    var currentListTag: SlackTag? { isTasksPage ? nil : listTags.first { $0.id == selectedPage } }
    var pages: [(id: String, title: String)] { [(Self.tasksPage, "Tasks")] + listTags.map { ($0.id, $0.name) } }

    var sections: [(tag: SlackTag, columns: [(name: String, tasks: [SlackTask])])] { SlackBoard.sections(tasks, tags: boardTags) }
    var mergedColumns: [(name: String, tasks: [SlackTask])] { SlackBoard.merged(tasks, tags: boardTags) }
    var listCards: [SlackTask] { currentListTag.map { SlackBoard.groups(tasks, for: $0).first?.tasks ?? [] } ?? [] }
    var archivedTasks: [SlackTask] { tasks.filter(\.archived) }
    var hasActiveCards: Bool { tasks.contains { !$0.archived } }

    /// The tag the paste field adds to on the Tasks page: the chosen one, else To-do, else the first board tag.
    var addTag: SlackTag? { boardTags.first { $0.id == addTagID } ?? boardTags.first { $0.id == "todo" } ?? boardTags.first }

    func tagName(_ id: String) -> String? { tags.first { $0.id == id }?.name }

    /// The newest sync time across every tag.
    var lastSynced: Date? { tags.compactMap { SlackBoard.lastSynced(tasks, tag: $0.id) }.max() }

    func start() {
        guard polling == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in self?.online = up }
        }
        monitor.start(queue: .main)
        pathMonitor = monitor
        Task { [weak self] in
            let outcome = await LaunchMigration.outcome.value
            guard let self else { return }
            ready = true
            reload()
            if case .skipped(let reason) = outcome {
                migrationSkipped = reason
                showingError = false
                notice = "Slack tasks were not moved to the vault: \(reason)"
            }
        }
        polling = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                self?.poll()
            }
        }
    }

    func stop() {
        polling?.cancel()
        polling = nil
        pathMonitor?.cancel()
        pathMonitor = nil
    }

    /// Points the board at the vault `next` (nil when none is open) and reloads.
    func setRoot(_ next: URL?) {
        guard next?.standardizedFileURL != root?.standardizedFileURL else { return }
        root = next
        store = next.map { VaultTaskStore(root: $0) }
        hasVault = next != nil
        tagsLoaded = false
        lastVersion = nil
        tags = []
        tasks = []
        reload()
    }

    /// Writes the built-in Queue and Saved tag files into the open vault.
    func createBuiltins() {
        if let root, LaunchMigration.blocksTagFiles(in: root) { return say(LaunchMigration.blockedMessage, seconds: 12) }
        write { try $0.createBuiltins() }
    }

    func select(page: String) {
        guard page != selectedPage else { return }
        selectedPage = page
        UserDefaults.standard.set(page, forKey: "slackTagSelected")
        reload()
    }

    func setAddTag(_ id: String) {
        addTagID = id
        UserDefaults.standard.set(id, forKey: "slackAddTag")
    }

    func toggleCollapsed(_ tagID: String) {
        if collapsed.contains(tagID) { collapsed.remove(tagID) } else { collapsed.insert(tagID) }
        let live = Set(tags.map(\.id))
        UserDefaults.standard.set(Array(collapsed.filter { live.contains($0) }).sorted(), forKey: "slackTagsCollapsed")
    }

    /// The tag the add field writes to on this page.
    var addTargetID: String? { isTasksPage ? addTag?.id : currentListTag?.id }

    /// Adds the thread to the add target; false when nothing was written, so the field keeps its text.
    @discardableResult func add(_ link: SlackLink, to tag: String? = nil) -> Bool {
        guard let target = tag ?? addTargetID else { say("Add a tag first."); return false }
        guard let store else { say("Open a vault first."); return false }
        do {
            if try store.add(link, tag: target) == .restored { say("Restored from archive.") }
            reload()
            return true
        } catch TaskFileError.notFound {
            changedOnDisk()
            return false
        } catch {
            fail(error)
            return false
        }
    }

    /// Changes a card's status. In a tag's section (`tag` given) a card from another tag is ignored.
    func move(_ id: String, to column: String, inSection tag: String?) {
        guard let task = tasks.first(where: { $0.id == id }), task.status != column, tag == nil || task.tag == tag else { return }
        write { try $0.setStatus(column, for: id) }
    }

    static func syncKey(tag: String) -> String { "tag:\(tag)" }
    static func syncKey(task: String) -> String { "task:\(task)" }

    /// Syncs the given tags through the Claude CLI; `key` is what the buttons watch to show progress.
    func sync(tags: [SlackTag], key: String) {
        guard !tags.isEmpty else { return }
        runSync(SlackSync.tagPrompt(tags), key: key, done: tags.count == 1 ? "Synced \(tags[0].name)." : "Synced \(tags.count) tags.")
    }

    func sync(task: SlackTask) {
        guard let number = task.number else { return say("This task has no number yet. Sync its tag first.") }
        runSync(SlackSync.taskPrompt(number: number), key: Self.syncKey(task: task.id), done: "Synced #\(number).")
    }

    func cancelSync(key: String) { syncTasks[key]?.cancel() }

    private func runSync(_ prompt: String, key: String, done: String) {
        guard !syncing.contains(key) else { return }
        guard online else { return say("You're offline. Sync when you're back online.") }
        guard let claude = try? ToolLocator(searchDirs: ToolLocator.claudeDirs).claude() else {
            return say("Claude Code was not found. Install it and sign in, then try again.", seconds: 12)
        }
        syncing.insert(key)
        syncTasks[key] = Task {
            defer { syncing.remove(key); syncTasks[key] = nil }
            do {
                let reply = try await SlackSync(claude: claude).run(prompt)
                reload()
                say(reply.components(separatedBy: "\n").last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? done, seconds: 10)
            } catch SlackSyncError.cancelled {
                reload()
                say("Sync cancelled.")
            } catch SlackSyncError.timedOut {
                say("Sync took too long and was stopped.", seconds: 12)
            } catch SlackSyncError.failed(let message) {
                say("Sync failed: \(message)", seconds: 12)
            } catch {
                say("Sync failed: \(error.localizedDescription)", seconds: 12)
            }
        }
    }

    /// Archives the card and offers Undo for a few seconds.
    func archive(_ id: String) {
        let card = tasks.first { $0.id == id }
        write { try $0.setArchived(true, for: id) }
        lastArchived = card
        undoClear?.cancel()
        undoClear = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if !Task.isCancelled { self?.lastArchived = nil }
        }
    }

    func undoArchive() {
        guard let card = lastArchived else { return }
        undoClear?.cancel()
        lastArchived = nil
        restore(card.id)
    }

    func restore(_ id: String) { write { try $0.setArchived(false, for: id) } }

    private func write(_ change: (VaultTaskStore) throws -> Void) {
        guard let store else { return say("Open a vault first.") }
        do {
            try change(store)
            reload()
        } catch TaskFileError.notFound {
            changedOnDisk()
        } catch { fail(error) }
    }

    /// A write found its task or tag file gone, usually because a sync or another editor changed it.
    private func changedOnDisk() {
        reload()
        say("That task changed on disk; reloaded.")
    }

    private func poll() {
        guard ready, let store else { return }
        if store.version() != lastVersion || showingError { reload() }
    }

    private func reload() {
        guard ready else { return }
        guard let store else { tagsLoaded = true; return }
        do {
            let version = store.version()
            let loaded = try store.tags()
            if !isTasksPage, !loaded.contains(where: { $0.id == selectedPage && $0.kind == .list }) {
                selectedPage = Self.tasksPage
                UserDefaults.standard.set(Self.tasksPage, forKey: "slackTagSelected")
            }
            tags = loaded
            awaitingMigration = loaded.isEmpty && root.map(LaunchMigration.blocksTagFiles) == true
            tasks = allTags
                ? try store.tasks(tags: loaded.map(\.id), includeArchived: true)
                : isTasksPage
                ? try store.tasks(tags: loaded.filter { $0.kind == .board }.map(\.id), includeArchived: true)
                : try store.tasks(tag: selectedPage, includeArchived: true)
            lastVersion = version
            tagsLoaded = true
            if showingError { notice = nil; showingError = false }
        } catch { fail(error) }
    }

    private func fail(_ error: Error) {
        noticeClear?.cancel()
        showingError = true
        notice = error.localizedDescription
    }

    private func say(_ text: String, seconds: UInt64 = 4) {
        notice = text
        showingError = false
        noticeClear?.cancel()
        noticeClear = Task { [weak self] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    /// Whether the task has a note in the vault `root`.
    func hasNote(_ task: SlackTask, root: URL?) -> Bool {
        root != nil && root == noteRoot && noteIndex[SlackNote.key(for: task)] != nil
    }

    func setNoteIndex(_ index: [String: URL], root: URL) {
        noteRoot = root
        noteIndex = index
    }

    /// Looks up which tasks have notes in `root`, off the main thread.
    func refreshNotes(root: URL?) async {
        guard let root else { noteIndex = [:]; noteRoot = nil; return }
        let index = await Task.detached { SlackNote.index(root: root) }.value
        setNoteIndex(index, root: root)
    }
}
