import SwiftUI
import StudioCore

/// The Home page: recent work, quick actions and what Slack needs from the user.
struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var board = SlackTasksModel(allTags: true)
    @Environment(\.openSettings) private var openSettings
    @State private var edited: [URL] = []
    @State private var pasted = ""

    private var files: [FileNode] { Self.files(in: model.tree) }
    private var boardTagIDs: Set<String> { Set(board.boardTags.map(\.id)) }

    var body: some View {
        VStack(spacing: 0) {
            if let notice = board.notice { boardNotice(notice) }
            if files.isEmpty { emptyVault } else { home }
        }
        .onAppear {
            board.start()
            loadEdited()
        }
        .onDisappear { board.stop() }
        .onChange(of: model.tree) { _, _ in loadEdited() }
    }

    /// Sync results and paste-field errors from the Tasks panel.
    private func boardNotice(_ text: String) -> some View {
        HStack(spacing: 12) {
            Text("!").font(.system(size: 13, weight: .bold)).foregroundStyle(model.theme.attentionText)
            Text(text).font(.system(size: 12)).foregroundStyle(model.theme.segmentTextSelected).textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.attentionFill))
        .padding(.horizontal, 32).padding(.top, 16)
    }

    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                quickActions
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 22) {
                        continueSection
                        recentlyEditedSection
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: 22) {
                        tasksPanel
                        vaultsSection
                    }
                    .frame(width: 340, alignment: .topLeading)
                }
            }
            .padding(.horizontal, 32).padding(.vertical, 28)
        }
    }

    // MARK: Empty vault

    private static let templates: [(file: String, title: String, subtitle: String)] = [
        ("sequence-diagram.puml", "Sequence diagram", "Actors, calls and replies"),
        ("service-flow.puml", "Service flow", "Request through gateway to DB"),
        ("incident-notes.md", "Incident notes", "Timeline, cause, follow-ups"),
        ("untitled.md", "Blank note", "Start from nothing"),
    ]

    private var emptyVault: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Welcome, your vault is ready").font(.system(size: 24, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
                Text(emptyLine).font(.system(size: 13)).foregroundStyle(model.theme.subtitleText)
            }
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "Start from a template")
                HStack(spacing: 12) {
                    ForEach(Self.templates, id: \.file) { template in
                        TemplateCard(title: template.title, subtitle: template.subtitle, markdown: template.file.hasSuffix(".md")) { create(template.file) }
                    }
                }
            }
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(title: "Continue")
                    noFiles
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                Group {
                    if board.tasks.isEmpty { firstTasks } else { tasksPanel }
                }
                .frame(width: 340, alignment: .topLeading)
            }
        }
        .padding(.horizontal, 32).padding(.vertical, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var emptyLine: String {
        let path = (model.rootFolder?.path ?? "").replacingOccurrences(of: NSHomeDirectory(), with: "~")
        var parts = [model.activeVault?.name ?? model.rootFolder?.lastPathComponent ?? "", "empty folder", path]
        let need = HomeBoard.needsYou(board.tasks, boardTags: boardTagIDs, now: Date())
        if need > 0 { parts.append(need == 1 ? "1 task needs you" : "\(need) tasks need you") }
        return parts.joined(separator: "  ·  ")
    }

    private var noFiles: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc").font(.system(size: 15)).foregroundStyle(model.theme.segmentText)
                .frame(width: 44, height: 44).background(RoundedRectangle(cornerRadius: 10).fill(model.theme.chipFill))
            Text("No files yet").font(.system(size: 15, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
            Text("Files you open or edit show up here.\nPick a template above, or drop .puml and .md files into the folder.")
                .font(.system(size: 13)).foregroundStyle(model.theme.strongText).multilineTextAlignment(.center)
            HStack(spacing: 8) {
                HomeOutlineButton(title: "New diagram", filled: true) { create("sequence-diagram.puml") }
                HomeOutlineButton(title: "Open in Finder") {
                    if let root = model.rootFolder { NSWorkspace.shared.activateFileViewerSelecting([root]) }
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 320)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(model.theme.cardBorder, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
    }

    /// Before any Slack card exists: paste a thread link, and how to set Slack up.
    private var firstTasks: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Tasks")
            TextField("Paste a Slack link…", text: $pasted)
                .textFieldStyle(.plain).font(.system(size: 13))
                .padding(.horizontal, 12).frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 8).fill(model.theme.tabTrack))
                .onSubmit {
                    guard case .thread(let link) = SlackLinkInput.classify(pasted), board.add(link, to: board.addTag?.id) else { return }
                    pasted = ""
                }
            Text(pastedHint).font(.system(size: 12)).foregroundStyle(model.theme.subtitleText)
            VStack(alignment: .leading, spacing: 8) {
                Text("Slack is not set up yet").font(.system(size: 13, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
                Text("React to a Slack thread with an emoji and it shows up in Tasks with its next action.")
                    .font(.system(size: 12)).foregroundStyle(model.theme.strongText).fixedSize(horizontal: false, vertical: true)
                HomeOutlineButton(title: "Set up Slack") { openSettings(tab: .slack) }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.cardBackground))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(model.theme.cardBorder))
            .padding(.top, 14)
        }
    }

    private var pastedHint: String {
        switch SlackLinkInput.classify(pasted) {
        case .empty: return "Nothing due."
        case .thread: return "Return adds this thread to \(board.addTag?.name ?? "To-do")."
        case .channel: return "This links to a channel. Copy the message's link instead."
        case .notMessage: return "Only Slack message links can be added here for now."
        }
    }

    /// Writes a template into the vault root under a free name and opens it for editing.
    private func create(_ template: String) {
        guard let root = model.rootFolder else { return }
        let url = root.appendingPathComponent(LibraryOperations.uniqueName(template, in: root))
        do {
            try AppResources.text("Templates/\(template)").write(to: url, atomically: true, encoding: .utf8)
        } catch {
            model.notice = "Could not create \(url.lastPathComponent): \(error.localizedDescription)"
            return
        }
        model.rescan()
        model.select(url)
        model.mode = .edit
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text(HomeBoard.greeting(hour: Calendar.current.component(.hour, from: Date())))
                    .font(.system(size: 24, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
                Text(statsLine).font(.system(size: 13)).foregroundStyle(model.theme.subtitleText)
            }
            Spacer(minLength: 16)
            Button(action: model.jumpToFile) {
                HStack {
                    Text("Jump to file or search notes")
                    Spacer(minLength: 24)
                    Text("⌘P")
                }
                .font(.system(size: 12)).foregroundStyle(model.theme.subtitleText)
                .padding(.horizontal, 12).frame(width: 256, height: 32)
                .background(RoundedRectangle(cornerRadius: 8).fill(model.theme.tabTrack))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var statsLine: String {
        var parts = [model.activeVault?.name ?? model.rootFolder?.lastPathComponent ?? "", "\(files.count) diagrams & notes"]
        let need = HomeBoard.needsYou(board.tasks, boardTags: boardTagIDs, now: Date())
        if need > 0 { parts.append(need == 1 ? "1 task needs you" : "\(need) tasks need you") }
        return parts.joined(separator: "  ·  ")
    }

    // MARK: Quick actions

    private var quickActions: some View {
        HStack(spacing: 12) {
            ActionCard(symbol: "flowchart", title: "New diagram", subtitle: "PlantUML file in this vault") {
                model.beginNew(.file, in: model.rootFolder, initialName: "untitled.puml")
            }
            ActionCard(symbol: "doc.text", title: "New note", subtitle: "Markdown file in this vault") {
                model.beginNew(.file, in: model.rootFolder, initialName: "untitled.md")
            }
            ActionCard(symbol: "cube", title: "Diagram playground", subtitle: "Scratch PlantUML, not saved") { model.openPlayground(kind: .diagram) }
            ActionCard(symbol: "text.badge.star", title: "Markdown playground", subtitle: "Scratch markdown, not saved") { model.openPlayground(kind: .markdown) }
        }
    }

    // MARK: Files

    private var continueSection: some View {
        let existing = Set(files.map { $0.id.standardizedFileURL.path })
        let recent = model.recent.shown(excluding: nil, among: existing, limit: 3).map { URL(fileURLWithPath: $0) }
        return VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Continue", link: "All recent →") {
                model.showHome = false
                model.showSidebar = true
            }
            if recent.isEmpty {
                Text("Files you open show up here.").font(.system(size: 13)).foregroundStyle(model.theme.subtitleText)
            } else {
                HStack(spacing: 12) {
                    ForEach(recent, id: \.self) { url in
                        FileCard(url: url, folder: folder(of: url), modified: modified(url)) { model.select(url) }
                    }
                }
            }
        }
    }

    private var recentlyEditedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Recently edited")
            VStack(spacing: 0) {
                ForEach(Array(edited.enumerated()), id: \.element) { index, url in
                    if index > 0 { Divider().overlay(model.theme.cardBorder) }
                    Button { model.select(url) } label: {
                        HStack(spacing: 10) {
                            Text(Self.glyph(url.lastPathComponent)).foregroundStyle(model.theme.subtitleText)
                            Text(url.lastPathComponent).foregroundStyle(model.theme.segmentTextSelected)
                            Text(folder(of: url)).foregroundStyle(model.theme.subtitleText)
                            Spacer(minLength: 8)
                            Text(modified(url).map(Self.ago) ?? "").foregroundStyle(model.theme.subtitleText)
                        }
                        .font(.system(size: 13)).lineLimit(1)
                        .padding(.horizontal, 14).frame(height: 36)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.cardBackground))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(model.theme.cardBorder))
        }
    }

    /// Reads modification dates off the main thread so a large vault never stalls Home.
    private func loadEdited() {
        let urls = files.map(\.id)
        Task.detached(priority: .utility) {
            let dated = urls.compactMap { url in
                (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { (url: url, modified: $0) }
            }
            let newest = HomeBoard.recentlyEdited(dated, limit: 4)
            await MainActor.run { edited = newest }
        }
    }

    // MARK: Tasks

    private var tasksPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Tasks", link: "Open Tasks →") { model.openTasks() }
            if let next = HomeBoard.nextUp(board.tasks, boardTags: boardTagIDs, now: Date()) { nextUpCard(next) }
            VStack(spacing: 0) {
                ForEach(Array(orderedTags.enumerated()), id: \.element.id) { index, tag in
                    if index > 0 { Divider().overlay(model.theme.cardBorder) }
                    tagRow(tag)
                }
            }
            .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.cardBackground))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(model.theme.cardBorder))
            HomeOutlineButton(title: "Sync all Slack tags", symbol: "arrow.clockwise", busy: board.syncing.contains("tag:*")) {
                board.sync(tags: board.tags, key: "tag:*")
            }
            .disabled(board.tags.isEmpty || !board.online)
        }
    }

    /// Board tags by name (as the Tasks page shows them), then list tags in page order.
    private var orderedTags: [SlackTag] {
        board.boardTags.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } + board.listTags
    }

    private func tagTitle(_ tag: SlackTag) -> String {
        guard let first = tag.reactions.first, let glyph = SlackEmoji.glyph(for: first) else { return tag.name }
        return glyph + "  " + tag.name
    }

    private func nextUpCard(_ task: SlackTask) -> some View {
        let title = (task.summary ?? task.snippet ?? task.permalink).replacingOccurrences(of: "\n", with: " ")
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle().fill(model.theme.accent).frame(width: 6, height: 6)
                Text("Next up").font(.system(size: 11, weight: .semibold)).foregroundStyle(model.theme.attentionText)
                Spacer()
                Text(board.tags.first { $0.id == task.tag }.map(tagTitle) ?? task.tag).font(.system(size: 11)).foregroundStyle(model.theme.subtitleText)
            }
            Text("→  " + (task.nextAction?.isEmpty == false ? task.nextAction! : title))
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected).lineLimit(2)
            if task.nextAction?.isEmpty == false {
                Text(title).font(.system(size: 12)).foregroundStyle(model.theme.strongText).lineLimit(2)
            }
            HStack(spacing: 8) {
                if let new = task.newReplies { HomeChip(text: "\(new) new", attention: true) }
                if let days = task.quietDays(now: Date(), doneColumn: SlackColumns.done) { HomeChip(text: "quiet \(days)d", attention: true) }
                Text(footer(task)).font(.system(size: 11)).foregroundStyle(model.theme.subtitleText).lineLimit(1)
                Spacer(minLength: 0)
                Button("Open ↗") { if let url = URL(string: task.permalink) { NSWorkspace.shared.open(url) } }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(model.theme.strongText)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.cardBackground))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(model.theme.accent.opacity(0.7)))
    }

    private func footer(_ task: SlackTask) -> String {
        var parts: [String] = []
        if let number = task.number { parts.append("#\(number)") }
        parts.append(task.channelName.map { "#\($0)" } ?? task.channelID)
        if let last = task.lastReply { parts.append(Self.ago(last)) }
        return parts.joined(separator: "  ·  ")
    }

    private func tagRow(_ tag: SlackTag) -> some View {
        let key = SlackTasksModel.syncKey(tag: tag.id)
        let count = board.tasks.filter { $0.tag == tag.id && HomeBoard.isActive($0) }.count
        return HStack(spacing: 10) {
            Button { openTasks(on: tag) } label: {
                HStack(spacing: 8) {
                    Text(tagTitle(tag)).foregroundStyle(model.theme.segmentTextSelected)
                    Text("\(count)").foregroundStyle(model.theme.subtitleText)
                    Spacer(minLength: 0)
                    if let signal = HomeBoard.tagSignal(board.tasks, tag: tag, now: Date()) { HomeChip(text: signal, attention: true) }
                }
                .font(.system(size: 13)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { board.sync(tags: [tag], key: key) } label: {
                Group {
                    if board.syncing.contains(key) || board.syncing.contains("tag:*") { ProgressView().controlSize(.mini) } else { Image(systemName: "arrow.clockwise") }
                }
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(model.theme.segmentText).frame(width: 22, height: 22)
            }
            .buttonStyle(.plain).help("Sync \(tag.name)")
            .disabled(!board.online || board.syncing.contains(key) || board.syncing.contains("tag:*"))
        }
        .padding(.horizontal, 14).frame(height: 44)
    }

    /// Opens Tasks on the tag's page: the Tasks page for a board tag, its own page for a list tag.
    private func openTasks(on tag: SlackTag) {
        UserDefaults.standard.set(tag.kind == .board ? SlackTasksModel.tasksPage : tag.id, forKey: "slackTagSelected")
        model.openTasks()
    }

    // MARK: Vaults

    private var vaultsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Vaults")
            ChipWrap(spacing: 8) {
                ForEach(model.vaults) { vault in
                    let selected = vault.path == model.activeVault?.path
                    Button { if !selected { model.switchVault(vault) } } label: {
                        Text(vault.name).font(.system(size: 12, weight: .medium))
                            .foregroundStyle(selected ? model.theme.segmentTextSelected : model.theme.strongText)
                            .padding(.horizontal, 10).frame(height: 26)
                            .background(RoundedRectangle(cornerRadius: 7).fill(selected ? model.theme.segmentSelected : Color.clear))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(model.theme.outlineStroke))
                    }
                    .buttonStyle(.plain)
                }
                Button { openSettings(tab: .vaults) } label: {
                    Text("+ New vault").font(.system(size: 12, weight: .medium)).foregroundStyle(model.theme.subtitleText)
                        .padding(.horizontal, 10).frame(height: 26)
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(model.theme.outlineStroke, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Helpers

    static func files(in nodes: [FileNode]) -> [FileNode] {
        nodes.flatMap { $0.isDirectory ? files(in: $0.children ?? []) : [$0] }
    }

    static func glyph(_ name: String) -> String {
        LibraryScanner.markdownExtensions.contains((name as NSString).pathExtension.lowercased()) ? "≡" : "◇"
    }

    static func ago(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private func folder(of url: URL) -> String {
        guard let root = model.rootFolder?.standardizedFileURL.path else { return "" }
        let parent = url.deletingLastPathComponent().standardizedFileURL.path
        return parent == root ? (model.activeVault?.name ?? "") : (parent as NSString).lastPathComponent
    }

    private func modified(_ url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }
}

// MARK: Pieces

private struct SectionTitle: View {
    @EnvironmentObject var model: AppModel
    let title: String
    var link: String?
    var action: (() -> Void)?

    var body: some View {
        HStack {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(model.theme.subtitleText)
            Spacer()
            if let link, let action {
                Button(link, action: action).buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(model.theme.subtitleText)
            }
        }
    }
}

private struct ActionCard: View {
    @EnvironmentObject var model: AppModel
    let symbol: String
    let title: String
    let subtitle: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(model.theme.segmentText)
                    .frame(width: 32, height: 32).background(RoundedRectangle(cornerRadius: 8).fill(model.theme.chipFill))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(model.theme.subtitleText)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.cardBackground))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(hovering ? model.theme.cardBorderHover : model.theme.cardBorder))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct TemplateCard: View {
    @EnvironmentObject var model: AppModel
    let title: String
    let subtitle: String
    let markdown: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                PlaceholderArt(markdown: markdown).frame(height: 96).frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(model.theme.subtitleText)
                }
                .lineLimit(1)
                .padding(12)
            }
            .frame(maxWidth: .infinity)
            .background(model.theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(hovering ? model.theme.cardBorderHover : model.theme.cardBorder))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// A recent file as a card with drawn placeholder art: lanes for a diagram, text bars for a note.
private struct FileCard: View {
    @EnvironmentObject var model: AppModel
    let url: URL
    let folder: String
    let modified: Date?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                PlaceholderArt(markdown: HomeView.glyph(url.lastPathComponent) == "≡")
                    .frame(height: 120).frame(maxWidth: .infinity)
                    .background(model.theme.columnBackground)
                VStack(alignment: .leading, spacing: 3) {
                    Text(url.deletingPathExtension().lastPathComponent).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(model.theme.segmentTextSelected)
                    Text([folder, modified.map(HomeView.ago) ?? ""].filter { !$0.isEmpty }.joined(separator: "  ·  "))
                        .font(.system(size: 11)).foregroundStyle(model.theme.subtitleText)
                }
                .lineLimit(1)
                .padding(12)
            }
            .frame(maxWidth: .infinity)
            .background(model.theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(hovering ? model.theme.cardBorderHover : model.theme.cardBorder))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct PlaceholderArt: View {
    @EnvironmentObject var model: AppModel
    let markdown: Bool

    var body: some View {
        Canvas { context, size in
            let line = GraphicsContext.Shading.color(model.theme.outlineStroke)
            let soft = GraphicsContext.Shading.color(model.theme.chipFill)
            if markdown {
                context.fill(Path(roundedRect: CGRect(x: 16, y: 18, width: size.width * 0.45, height: 7), cornerRadius: 3), with: line)
                let widths: [CGFloat] = [0.85, 0.7, 0.8, 0.55]
                for (index, width) in widths.enumerated() {
                    let bar = CGRect(x: 16, y: 38 + CGFloat(index) * 16, width: (size.width - 32) * width, height: 5)
                    context.fill(Path(roundedRect: bar, cornerRadius: 2), with: soft)
                }
            } else {
                let lanes = 4
                let step = (size.width - 32) / CGFloat(lanes)
                for lane in 0..<lanes {
                    let x = 16 + step * CGFloat(lane)
                    context.stroke(Path(roundedRect: CGRect(x: x + 4, y: 14, width: step - 8, height: 12), cornerRadius: 3), with: line)
                    var stem = Path()
                    stem.move(to: CGPoint(x: x + step / 2, y: 26))
                    stem.addLine(to: CGPoint(x: x + step / 2, y: size.height - 10))
                    context.stroke(stem, with: soft)
                }
                for (index, span) in [(0, 1), (1, 2), (2, 3), (1, 2)].enumerated() {
                    var arrow = Path()
                    let y = 44 + CGFloat(index) * 16
                    arrow.move(to: CGPoint(x: 16 + step * (CGFloat(span.0) + 0.5), y: y))
                    arrow.addLine(to: CGPoint(x: 16 + step * (CGFloat(span.1) + 0.5), y: y))
                    context.stroke(arrow, with: index == 2 ? .color(model.theme.accent.opacity(0.6)) : line)
                }
            }
        }
    }
}

struct HomeChip: View {
    @EnvironmentObject var model: AppModel
    let text: String
    var attention = false

    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium))
            .foregroundStyle(attention ? model.theme.attentionText : model.theme.chipText)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(attention ? model.theme.attentionFill : model.theme.chipFill))
    }
}

struct HomeOutlineButton: View {
    @EnvironmentObject var model: AppModel
    let title: String
    var symbol: String?
    var busy = false
    var filled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if busy { ProgressView().controlSize(.mini) } else if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)) }
                Text(busy ? "Syncing…" : title)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(filled ? model.theme.panelBackground : model.theme.strongText)
            .padding(.horizontal, 12).frame(height: 29)
            .background(RoundedRectangle(cornerRadius: 7).fill(filled ? model.theme.segmentTextSelected : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(filled ? Color.clear : model.theme.outlineStroke))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }
}

/// Lays views out left to right and wraps them onto new lines.
struct ChipWrap: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
