import SwiftUI
import Combine
import AppKit
import StudioCore
import UniformTypeIdentifiers

struct FindRequest {
    let query: String
    let backwards: Bool
    let advance: Bool
}

enum NewItemKind { case file, folder }

/// A new file or folder being named in the sidebar.
struct NewItem: Equatable {
    let kind: NewItemKind
    let parent: URL
    var initialName: String? = nil
}

enum ViewMode: String { case view, edit, editPreview }

@MainActor final class AppModel: ObservableObject {
    @Published var rootFolder: URL?
    @Published var tree: [FileNode] = []
    @Published var selection: URL?
    @Published var session: DocumentSession?
    @Published var mode: ViewMode = .view
    /// The "From Slack" bar for the open note, when its front matter links a thread.
    @Published var slackNoteInfo: SlackNoteInfo?
    /// Thread keys whose note is being looked up or created, so a double-click makes one note.
    var slackNotesOpening: Set<String> = []
    /// A file to open in Split once it opens (a new Slack note behind the unsaved-changes prompt).
    var openInSplit: URL?
    @Published var showSidebar = true
    @Published var showTasks = false
    /// The onboarding step this window shows (1–3), or nil; in memory only.
    @Published var onboardingStep: Int?
    @Published var showFlows = false
    @Published var showChecklists = false {
        didSet { if oldValue && !showChecklists { checklists.leave() } }
    }
    /// The Checklists page's data; refreshed on vault changes while the page shows.
    let checklists = ChecklistsModel()
    @Published var query = ""
    @Published var searching = false
    @Published var sidebarFocus: URL?
    @Published var newItem: NewItem?
    @Published var expansion = FolderExpansion()
    @Published var recent = RecentFiles()
    @Published var renderMillis: Int?
    @Published var findQuery = ""
    @Published private(set) var findFocusTick = 0
    @Published private(set) var promptFocusTick = 0
    @Published var isAIRunning = false
    @Published var aiError: String?
    @Published var aiUndoText: String?
    let findRequests = PassthroughSubject<FindRequest, Never>()
    let formatRequests = PassthroughSubject<MarkdownFormat, Never>()
    @Published private(set) var playgroundKind: DocumentKind = .diagram
    let playgroundDirectory = Playground.defaultDirectory()
    var modeBeforePlayground: ViewMode?
    @Published var theme: Theme = .light {
        didSet { defaults.set(theme.rawValue, forKey: "theme") }
    }
    @Published var lastSVG: Data?
    @Published var markdownPreview: MarkdownPreview?
    @Published var renderError: String?
    @Published var isRendering = false
    @Published var setupError: ToolError?
    @Published var notice: String?
    @Published var showConflict = false
    @Published var pendingSelection: URL?

    private var renderer: PlantUMLRenderer?
    private var javaURL: URL?
    private var dotURL: URL?
    private var renderTask: Task<Void, Never>?
    var watcher: FolderWatcher?
    let defaults = UserDefaults.standard
    let store = VaultStore.shared
    private var vaultSub: AnyCancellable?
    private var defaultsSub: AnyCancellable?
    private(set) var diagramStyle = DiagramStyle.standard
    private(set) var showClaudeFiles = false

    /// The model of the window the user last focused; the Settings window acts on it.
    static weak var active: AppModel?

    private var jarURL: URL {
        AppResources.url("plantuml.jar")
    }

    private static var restoredOnce = false

    /// True for the first window only, so later windows start empty instead of repeating the last folder.
    static func claimRestore() -> Bool {
        defer { restoredOnce = true }
        return !restoredOnce
    }

    init(restoreSession: Bool = true) {
        playgroundKind = defaults.string(forKey: "playgroundKind") == "markdown" ? .markdown : .diagram
        theme = Theme(rawValue: defaults.string(forKey: "theme") ?? "") ?? .light
        diagramStyle = DiagramStyle(stored: defaults.string(forKey: "diagramStyle"))
        showClaudeFiles = defaults.bool(forKey: "showClaudeFiles")
        defaultsSub = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).sink { [weak self] _ in
            guard let self else { return }
            if let saved = Theme(rawValue: self.defaults.string(forKey: "theme") ?? ""), saved != self.theme { self.theme = saved }
            let showClaude = self.defaults.bool(forKey: "showClaudeFiles")
            let style = DiagramStyle(stored: self.defaults.string(forKey: "diagramStyle"))
            if style != self.diagramStyle { self.diagramStyle = style; self.scheduleRender(debounce: false) }
            if showClaude != self.showClaudeFiles { self.showClaudeFiles = showClaude; self.rescan() }
        }
        vaultSub = store.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
        resolveTools()
        if restoreSession, let path = defaults.string(forKey: "rootFolder"), FileManager.default.fileExists(atPath: path) {
            openRoot(URL(fileURLWithPath: path))
            if let last = defaults.string(forKey: "lastFile"), last.hasPrefix(path + "/"), FileManager.default.fileExists(atPath: last) {
                select(URL(fileURLWithPath: last))
            }
        }
    }

    func resolveTools() {
        let locator = ToolLocator(searchDirs: ToolLocator.bundledDirs(in: Bundle.main.resourceURL) + ToolLocator.defaultDirs)
        dotURL = try? locator.dot()
        do {
            let java = try locator.java()
            javaURL = java
            renderer = PlantUMLRenderer(javaURL: java, jarURL: jarURL, dotURL: dotURL)
            setupError = nil
            scheduleRender(debounce: false)
        } catch {
            setupError = error as? ToolError
            renderer = nil
        }
    }

    func windowClosed() {
        checklists.leave()
        guard AppModel.active === self else { return }
        AppModel.active = nil
        store.hasWindow = false
    }

    func becameActive() {
        AppModel.active = self
        store.hasWindow = true
        store.activePath = rootFolder?.standardizedFileURL.path
    }

    /// True when a markdown file is open in a mode that shows the editor.
    var canFormatMarkdown: Bool {
        guard let session else { return false }
        return DocumentKind(url: session.url) == .markdown && mode != .view
    }

    /// Asks the markdown editor to toggle bold or italic on its selection.
    func format(_ format: MarkdownFormat) {
        guard canFormatMarkdown else { return }
        formatRequests.send(format)
    }

    func focusFind() { findFocusTick += 1 }

    func focusPrompt() { promptFocusTick += 1 }

    /// Asks the open editor and previews to select the next match of `query`.
    func find(_ query: String, backwards: Bool = false, advance: Bool = false) {
        guard !query.isEmpty else { return }
        findRequests.send(FindRequest(query: query, backwards: backwards, advance: advance))
    }

    func select(_ url: URL?) {
        guard let url, LibraryScanner.extensions.contains(url.pathExtension.lowercased()) else { return }
        showTasks = false
        showFlows = false
        showChecklists = false
        if inPlayground, session?.isDirty == true { save() }
        if let current = session, current.isDirty, current.url != url {
            pendingSelection = url
            return
        }
        open(url)
    }

    /// Resolves the unsaved-changes prompt: save then switch, discard then switch.
    func resolvePendingSelection(save shouldSave: Bool) {
        guard let target = pendingSelection else { return }
        pendingSelection = nil
        if shouldSave {
            save()
            if session?.isDirty == true { return }
        }
        open(target)
    }

    func cancelPendingSelection() {
        pendingSelection = nil
        openInSplit = nil
    }

    private func open(_ url: URL) {
        do {
            session = try DocumentSession(url: url)
            selection = url
            notice = nil
            aiError = nil
            aiUndoText = nil
            lastSVG = nil
            renderMillis = nil
            markdownPreview = nil
            renderError = nil
            slackNoteInfo = nil
            if Playground.contains(url, in: playgroundDirectory) {
                if modeBeforePlayground == nil { modeBeforePlayground = mode }
                mode = .editPreview
                playgroundKind = DocumentKind(url: url)
                defaults.set(playgroundKind == .markdown ? "markdown" : "diagram", forKey: "playgroundKind")
            } else {
                if let saved = modeBeforePlayground { mode = saved; modeBeforePlayground = nil }
                if DocumentKind(url: url) == .markdown { mode = .view }
                if openInSplit == url { mode = .editPreview; openInSplit = nil }
                recordRecent(url)
                slackNoteInfo = DocumentKind(url: url) == .markdown ? loadSlackNoteInfo(url: url, text: session?.text ?? "") : nil
            }
            defaults.set(url.path, forKey: "lastFile")
            scheduleRender(debounce: false)
        } catch {
            notice = "Could not open \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    func scheduleRender(debounce: Bool) {
        renderTask?.cancel()
        guard let session else { return }
        if debounce, inPlayground { try? session.save() }
        let config = styleConfig()
        let source = session.text
        let base = session.url.deletingLastPathComponent()
        if DocumentKind(url: session.url) == .markdown {
            renderMarkdown(source, base: base, config: config, renderer: renderer, debounce: debounce)
            return
        }
        guard let renderer else { return }
        renderTask = Task { [weak self] in
            if debounce { try? await Task.sleep(for: .milliseconds(300)) }
            if Task.isCancelled { return }
            self?.isRendering = true
            let start = ContinuousClock.now
            let result = await renderer.render(source, baseDirectory: base, config: config)
            guard let self, !Task.isCancelled else { return }
            isRendering = false
            switch result {
            case .svg(let data):
                lastSVG = data
                renderError = nil
                let elapsed = ContinuousClock.now - start
                renderMillis = Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
            case .failure(let message): renderError = message
            case .superseded: break
            }
        }
    }

    /// Writes the chosen diagram style's config file; nil for stock PlantUML or when it cannot be written.
    private func styleConfig() -> URL? {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Sequence", isDirectory: true)
        return try? diagramStyle.writeConfig(in: dir)
    }

    private func renderMarkdown(_ source: String, base: URL, config: URL?, renderer: PlantUMLRenderer?, debounce: Bool) {
        let prepared = MarkdownPreparer.prepare(source)
        let previous = markdownPreview?.diagrams ?? []
        var diagrams = prepared.diagrams.indices.map { $0 < previous.count ? previous[$0] : MarkdownDiagram() }
        markdownPreview = MarkdownPreview(markdown: prepared.markdown, diagrams: diagrams)
        renderTask = Task { [weak self] in
            if debounce && !prepared.diagrams.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            for (index, diagram) in prepared.diagrams.enumerated() {
                guard let renderer else {
                    diagrams[index] = MarkdownDiagram(error: "Java not found. Diagram not rendered.")
                    continue
                }
                let result = await renderer.render(diagram, baseDirectory: base, config: config)
                if Task.isCancelled { return }
                switch result {
                case .svg(let data): diagrams[index] = MarkdownDiagram(svg: String(decoding: data, as: UTF8.self))
                case .failure(let message): diagrams[index] = MarkdownDiagram(error: message)
                case .superseded: break
                }
                self?.markdownPreview = MarkdownPreview(markdown: prepared.markdown, diagrams: diagrams)
            }
            if renderer == nil { self?.markdownPreview = MarkdownPreview(markdown: prepared.markdown, diagrams: diagrams) }
        }
    }

    func save() {
        guard let session else { return }
        do { try session.save(); notice = nil } catch { notice = "Save failed: \(error.localizedDescription)" }
    }

    func reloadFromDisk() {
        try? session?.reloadFromDisk()
        scheduleRender(debounce: false)
    }

    func exportSVG() {
        guard let data = lastSVG, let session, DocumentKind(url: session.url) == .diagram else { return }
        saveDialog(name: session.url.deletingPathExtension().lastPathComponent + ".svg") { try data.write(to: $0) }
    }

    func exportPNG() {
        guard let session, let javaURL, DocumentKind(url: session.url) == .diagram else { return }
        let source = session.text, base = session.url.deletingLastPathComponent(), jar = jarURL, dot = dotURL, config = styleConfig()
        let name = session.url.deletingPathExtension().lastPathComponent + ".png"
        Task {
            guard let data = await StudioCore.exportPNG(source: source, baseDirectory: base, javaURL: javaURL, jarURL: jar, dotURL: dot, config: config) else {
                notice = "PNG export failed. Check the diagram renders first."
                return
            }
            saveDialog(name: name) { try data.write(to: $0) }
        }
    }

    /// True when the open file is markdown, which can be exported as PDF.
    var canExportPDF: Bool { session.map { DocumentKind(url: $0.url) == .markdown } ?? false }

    /// Saves the markdown preview, always in the light theme, as a paginated PDF.
    func exportPDF() {
        guard let session, canExportPDF, let preview = markdownPreview else { return }
        guard !preview.diagrams.contains(where: { $0.svg == nil && $0.error == nil }) else {
            notice = "Diagrams are still rendering. Try again in a moment."
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = session.url.deletingPathExtension().lastPathComponent + ".pdf"
        panel.allowedContentTypes = [.pdf]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? JSONEncoder().encode(preview), let json = String(data: data, encoding: .utf8),
              let page = MarkdownView.writePage(base: session.url.deletingLastPathComponent(), theme: .light) else {
            notice = "PDF export failed."
            return
        }
        MarkdownPDFExporter.export(page: page, script: "window.renderDoc(\(json))", to: url) { [weak self] success in
            if !success { self?.notice = "PDF export failed." }
        }
    }

    private func saveDialog(name: String, write: (URL) throws -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try write(url) } catch { notice = "Export failed: \(error.localizedDescription)" }
    }

    /// Shows the Slack tasks board in place of the file detail.
    func openTasks() {
        if inPlayground { closePlayground() }
        showFlows = false
        showChecklists = false
        showTasks = true
    }

    /// Shows the Flows page in place of the file detail.
    func openFlows() {
        if inPlayground { closePlayground() }
        showTasks = false
        showChecklists = false
        showFlows = true
    }

    /// Shows the Checklists page in place of the file detail.
    func openChecklists() {
        if inPlayground { closePlayground() }
        showTasks = false
        showFlows = false
        showChecklists = true
        checklists.refresh(root: rootFolder, vault: activeVault?.id)
    }

}
