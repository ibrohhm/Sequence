import SwiftUI
import StudioCore

/// The Tasks page (every board tag as a section, or all merged into one board), one page per list tag, and Archived.
struct SlackTasksView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var board = SlackTasksModel()
    @Environment(\.openWindow) private var openWindow
    @AppStorage("groupTasksByTag") private var grouped = true
    @State private var link = ""
    @FocusState private var linkFocused: Bool
    /// Cards shown per column, keyed by section and column; columns start at `pageSize`.
    @State private var limits: [String: Int] = [:]
    @State private var highlighted: String?

    private static let pageSize = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            titleBar
            if !board.online { offlineBanner }
            if let notice = board.notice { noticeBanner(notice) }
            if !board.hasVault {
                noTasksState(title: "Open a vault to see its tasks.", create: false)
            } else if board.tagsLoaded && board.tags.isEmpty && board.awaitingMigration {
                noTasksState(title: "Your Slack tasks have not moved into this vault yet.", create: false,
                             detail: board.migrationSkipped.map { "The move was skipped: \($0). Sequence retries at the next launch." })
            } else if board.tagsLoaded && board.tags.isEmpty {
                noTasksState(title: "This vault has no tasks yet.", create: true)
            } else {
                ScrollViewReader { scroller in
                    VStack(alignment: .leading, spacing: 14) {
                        if !board.showArchived { addField(scroller) }
                        if board.showArchived {
                            ScrollView { archived }
                        } else if board.tasks.isEmpty {
                            emptyState
                        } else {
                            ScrollView {
                                if board.isTasksPage {
                                    if grouped { sectionsPage } else { mergedPage }
                                } else {
                                    listPage
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottom) { if let card = board.lastArchived { undoToast(card) } }
        .onAppear { board.start() }
        .task(id: model.rootFolder) {
            board.setRoot(model.rootFolder)
            await board.refreshNotes(root: model.rootFolder)
        }
        .onDisappear { board.stop() }
    }

    // MARK: Header

    private var titleBar: some View {
        HStack(spacing: 16) {
            Text("Tasks").font(.system(size: 20, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
            HStack(spacing: 2) {
                ForEach(board.pages, id: \.id) { page in
                    PageTab(name: page.title, count: count(page: page.id), selected: !board.showArchived && page.id == board.selectedPage) {
                        board.showArchived = false
                        board.select(page: page.id)
                    }
                }
                PageTab(name: "Archived", count: nil, selected: board.showArchived) { board.showArchived = true }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 8).fill(model.theme.tabTrack))
            Spacer(minLength: 0)
            let sync = headerSync
            OutlineButton(title: sync.title, symbol: "arrow.clockwise", busy: board.syncing.contains(sync.key),
                          onCancel: { board.cancelSync(key: sync.key) }) {
                board.sync(tags: sync.tags, key: sync.key)
            }
            .disabled(sync.tags.isEmpty || !board.online)
            OutlineButton(title: "Edit tags…") { openWindow(id: "slack-tags") }
        }
    }

    /// A list page syncs its own tag; the Tasks and Archived pages sync every tag.
    private var headerSync: (tags: [SlackTag], key: String, title: String) {
        if let list = board.currentListTag, !board.showArchived { return ([list], SlackTasksModel.syncKey(tag: list.id), "Sync \(list.name)") }
        return (board.tags, "tag:*", "Sync all Slack tags")
    }

    private func count(page: String) -> Int {
        let ids = page == SlackTasksModel.tasksPage ? Set(board.boardTags.map(\.id)) : [page]
        return SlackBoard.activeCount(board.tasks, tags: ids)
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(spacing: 12) {
            Text("!").font(.system(size: 13, weight: .bold)).foregroundStyle(model.theme.attentionText)
            Text(text).font(.system(size: 12)).foregroundStyle(model.theme.segmentTextSelected).textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.attentionFill))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(model.theme.accent.opacity(0.4)))
    }

    private var offlineBanner: some View {
        HStack(spacing: 10) {
            Text("Offline").font(.system(size: 12, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
            Text("Tasks still save on this Mac. Slack sync is off until you're back online.")
                .font(.system(size: 12)).foregroundStyle(model.theme.strongText).lineLimit(1)
            Spacer(minLength: 0)
            if let last = board.lastSynced {
                Text("Last synced " + RelativeDateTimeFormatter.abbreviated.localizedString(for: last, relativeTo: Date()))
                    .font(.system(size: 12)).foregroundStyle(model.theme.subtitleText).lineLimit(1)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.cardBackground))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(model.theme.cardBorder))
    }

    private func undoToast(_ card: SlackTask) -> some View {
        HStack(spacing: 14) {
            Text("Archived" + (card.number.map { " #\($0)" } ?? "") + "  " + TaskCard.title(card))
                .font(.system(size: 13)).foregroundStyle(model.theme.segmentTextSelected).lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: 360, alignment: .leading)
            Button(action: board.undoArchive) {
                HStack(spacing: 8) {
                    Text("Undo").foregroundStyle(model.theme.segmentTextSelected)
                    Text("⌘Z").foregroundStyle(model.theme.subtitleText)
                }
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 10).frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(model.theme.chipFill))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("z", modifiers: .command)
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.cardBackground).shadow(color: model.theme.cardShadow, radius: 8, y: 2))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(model.theme.cardBorder))
        .padding(.bottom, 20)
    }

    private var linkInput: SlackLinkInput { SlackLinkInput.classify(link) }

    /// The active card already tracking the pasted thread in the add target.
    private var trackedCard: SlackTask? {
        guard case .thread(let parsed) = linkInput, let target = board.addTargetID,
              let card = SlackBoard.tracked(parsed, tag: target, in: board.tasks), !card.archived else { return nil }
        return card
    }

    /// Return is blocked for a channel link and for text that is not a Slack message link.
    private var addBlocked: Bool {
        if case .thread = linkInput { return false }
        return true
    }

    private func addField(_ scroller: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                Text("+").font(.system(size: 16, weight: .medium)).foregroundStyle(model.theme.segmentText)
                TextField(board.currentListTag.map { "Paste a Slack link to add to \($0.name)" } ?? "Paste a Slack link", text: $link)
                    .textFieldStyle(.plain).font(.system(size: 14)).focused($linkFocused)
                    .onSubmit { addLink(scroller) }
                if board.isTasksPage, let target = board.addTag {
                    Menu {
                        ForEach(board.boardTags) { tag in Button(tag.name) { board.setAddTag(tag.id) } }
                    } label: {
                        Text("Add to  \(target.name)  ⌄").font(.system(size: 11, weight: .medium)).foregroundStyle(model.theme.strongText)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 6).fill(model.theme.tabTrack))
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                }
                Button { addLink(scroller) } label: {
                    Text("⏎").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(addBlocked ? model.theme.subtitleText.opacity(0.5) : model.theme.segmentText)
                }
                .buttonStyle(.plain).help("Add").disabled(addBlocked)
            }
            addHint(scroller).padding(.leading, 24)
        }
        .padding(.leading, 14).padding(.trailing, 12).padding(.top, 10).padding(.bottom, 9)
        .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.cardBackground))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(linkFocused ? model.theme.subtitleText : model.theme.cardBorder))
        .contentShape(Rectangle())
        .onTapGesture { linkFocused = true }
    }

    /// Explains what Return will do with the field's text, checked on every keystroke.
    private func addHint(_ scroller: ScrollViewProxy) -> some View {
        HStack(spacing: 6) {
            switch linkInput {
            case .empty:
                hintText("Paste a Slack link to track that thread. It is added right away, without a sync.")
            case .channel:
                hintText("This links to a channel. In Slack, open the message's ⋯ menu and choose Copy link.")
                Chip(text: "Not a thread link", attention: true)
            case .notMessage:
                hintText("Only Slack message links can be added. In Slack, open the message's ⋯ menu and choose Copy link.")
                Chip(text: "Not a Slack link", attention: true)
            case .thread(let parsed):
                if let card = trackedCard {
                    let label = card.number.map { "#\($0)" } ?? "a card"
                    hintText("Already tracked as \(label) in \(board.tagName(card.tag) ?? card.tag). Return opens it.")
                    Button { show(card, scroller) } label: { Chip(text: "Show \(label)") }.buttonStyle(.plain)
                } else {
                    hintText("Will add:")
                    Chip(text: "Track this thread")
                    if let channel = board.tasks.first(where: { $0.channelID == parsed.channelID })?.channelName { Chip(text: "#\(channel)") }
                }
            }
        }
        .lineLimit(1)
    }

    private func hintText(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(model.theme.subtitleText)
    }

    private func addLink(_ scroller: ScrollViewProxy) {
        guard case .thread(let parsed) = linkInput else { return }
        if let card = trackedCard { return show(card, scroller) }
        if board.add(parsed) { link = "" }
    }

    /// Expands the card's section and column, scrolls to it and outlines it for a moment.
    private func show(_ card: SlackTask, _ scroller: ScrollViewProxy) {
        link = ""
        if board.collapsed.contains(card.tag) { board.toggleCollapsed(card.tag) }
        let section: String? = board.isTasksPage && grouped ? card.tag : nil
        let columns = section == nil ? board.mergedColumns : board.sections.first { $0.tag.id == card.tag }?.columns ?? []
        if board.isTasksPage, let column = columns.first(where: { $0.tasks.contains { $0.id == card.id } }),
           let index = column.tasks.firstIndex(where: { $0.id == card.id }) {
            let key = limitKey(section, column.name)
            limits[key] = max(limits[key] ?? Self.pageSize, index + 1)
        }
        highlighted = card.id
        DispatchQueue.main.async { withAnimation { scroller.scrollTo(card.id, anchor: .center) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { if highlighted == card.id { highlighted = nil } }
    }

    // MARK: Pages

    /// Each board tag is a collapsible section with its own four columns.
    private var sectionsPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(board.sections, id: \.tag.id) { section in
                VStack(alignment: .leading, spacing: 10) {
                    sectionHeader(section.tag, count: section.columns.reduce(0) { $0 + $1.tasks.count })
                    if !board.collapsed.contains(section.tag.id) {
                        columnsRow(section.columns, section: section.tag.id)
                    }
                }
            }
        }
    }

    /// Every board tag's cards in one set of four columns.
    private var mergedPage: some View {
        columnsRow(board.mergedColumns, section: nil)
    }

    private func columnsRow(_ columns: [(name: String, tasks: [SlackTask])], section: String?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(columns, id: \.name) { column in
                let key = limitKey(section, column.name)
                let page = SlackBoard.page(column.tasks, limit: limits[key] ?? Self.pageSize)
                BoardColumn(name: column.name, count: column.tasks.count,
                            onDrop: { ids in drop(ids, on: column.name, section: section) }) {
                    ForEach(page.shown) { card($0, list: false) }
                    if page.hidden > 0 {
                        ShowMoreButton(count: min(page.hidden, Self.pageSize * 2)) {
                            limits[key] = (limits[key] ?? Self.pageSize) + Self.pageSize * 2
                        }
                    }
                }
            }
        }
    }

    private func limitKey(_ section: String?, _ column: String) -> String { (section ?? "*") + "/" + column }

    private func sectionHeader(_ tag: SlackTag, count: Int) -> some View {
        let isCollapsed = board.collapsed.contains(tag.id)
        let key = SlackTasksModel.syncKey(tag: tag.id)
        let newReplies = SlackBoard.newReplies(board.tasks, tag: tag.id)
        let busy = board.syncing.contains(key) || board.syncing.contains("tag:*")
        return HStack(spacing: 10) {
            Button { board.toggleCollapsed(tag.id) } label: {
                HStack(spacing: 10) {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(model.theme.segmentText).frame(width: 12)
                    Text(sectionTitle(tag)).font(.system(size: 14, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
                    Text("\(count)").font(.system(size: 13, weight: .medium)).foregroundStyle(model.theme.subtitleText)
                    Chip(text: "Slack")
                    Text(sectionMeta(tag, syncing: busy)).font(.system(size: 12)).foregroundStyle(model.theme.subtitleText).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(tag.name), \(count) tasks, \(isCollapsed ? "collapsed" : "expanded")")
            if newReplies > 0 { Chip(text: "\(newReplies) new", attention: true) }
            OutlineButton(title: "Sync \(tag.name)", symbol: "arrow.clockwise", busy: board.syncing.contains(key),
                          onCancel: { board.cancelSync(key: key) }) {
                board.sync(tags: [tag], key: key)
            }
            .disabled(!board.online || board.syncing.contains("tag:*"))
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.columnBackground))
        .overlay(alignment: .bottom) {
            if busy { ProgressView().progressViewStyle(.linear).controlSize(.small).tint(model.theme.strongText).padding(.horizontal, 4).offset(y: 3) }
        }
    }

    /// The tag name, led by its first reaction's emoji when it has a glyph.
    private func sectionTitle(_ tag: SlackTag) -> String {
        guard let first = tag.reactions.first, let glyph = SlackEmoji.glyph(for: first) else { return tag.name }
        return glyph + "  " + tag.name
    }

    private func sectionMeta(_ tag: SlackTag, syncing: Bool) -> String {
        let synced = syncing ? "asking Claude to read threads…" : SlackBoard.lastSynced(board.tasks, tag: tag.id)
            .map { "synced " + RelativeDateTimeFormatter.abbreviated.localizedString(for: $0, relativeTo: Date()) } ?? "never synced"
        let network = board.online ? "" : "waiting for network"
        return [SlackBoard.source(of: tag), synced, network].filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }

    private var listPage: some View {
        VStack(spacing: 8) {
            ForEach(board.listCards) { card($0, list: true) }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.columnBackground))
        .frame(maxWidth: 720).frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var archived: some View {
        VStack(alignment: .leading, spacing: 8) {
            if board.archivedTasks.isEmpty {
                Text("Nothing archived.").font(.system(size: 13)).foregroundStyle(model.theme.subtitleText).padding(.vertical, 8)
            }
            ForEach(board.archivedTasks) { task in
                HStack(spacing: 10) {
                    if let number = task.number {
                        Text("#\(number)").font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(model.theme.subtitleText)
                    }
                    if board.hasNote(task, root: model.rootFolder) { NoteIcon() }
                    Chip(text: SlackColumns.canonical(task.status) ?? SlackColumns.all[0], colors: model.theme.statusColors(task.status))
                    Chip(text: board.tagName(task.tag) ?? task.tag)
                    Text(TaskCard.channelLabel(task)).font(.system(size: 11)).foregroundStyle(model.theme.subtitleText)
                    Text(TaskCard.title(task)).font(.system(size: 13, weight: .medium)).foregroundStyle(model.theme.segmentTextSelected).lineLimit(1)
                        .strikethrough(SlackColumns.canonical(task.status) == SlackColumns.done)
                    Spacer(minLength: 0)
                    OpenLink(permalink: task.permalink)
                    OutlineButton(title: "Restore") { board.restore(task.id) }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 9).fill(model.theme.cardBackground))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(model.theme.cardBorder))
                .contentShape(Rectangle())
                .onTapGesture { model.openSlackNote(for: task, board: board) }
            }
        }
    }

    private func card(_ task: SlackTask, list: Bool) -> some View {
        TaskCard(task: task, list: list, doneColumn: list ? nil : SlackColumns.done, tagName: list ? nil : board.tagName(task.tag),
                 syncing: board.syncing.contains(SlackTasksModel.syncKey(task: task.id)), online: board.online,
                 highlighted: highlighted == task.id, hasNote: board.hasNote(task, root: model.rootFolder),
                 onOpen: { model.openSlackNote(for: task, board: board) },
                 onSync: { board.sync(task: task) }, onCancelSync: { board.cancelSync(key: SlackTasksModel.syncKey(task: task.id)) },
                 onArchive: { board.archive(task.id) })
            .id(task.id)
    }

    private func drop(_ ids: [String], on column: String, section: String?) -> Bool {
        ids.forEach { board.move($0, to: column, inSection: section) }
        return !ids.isEmpty
    }

    private func noTasksState(title: String, create: Bool, detail: String? = nil) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "checklist").font(.system(size: 15)).foregroundStyle(model.theme.segmentText)
                .frame(width: 44, height: 44).background(RoundedRectangle(cornerRadius: 10).fill(model.theme.chipFill))
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
            if let detail {
                Text(detail).font(.system(size: 13)).foregroundStyle(model.theme.strongText).multilineTextAlignment(.center)
                    .frame(maxWidth: 420).textSelection(.enabled)
            }
            if create {
                Text("Tasks live in this vault's tasks/ folder, one file per tag.")
                    .font(.system(size: 13)).foregroundStyle(model.theme.strongText)
                OutlineButton(title: "Create Queue and Saved") { board.createBuiltins() }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(model.theme.cardBorder, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "checklist").font(.system(size: 15)).foregroundStyle(model.theme.segmentText)
                .frame(width: 44, height: 44).background(RoundedRectangle(cornerRadius: 10).fill(model.theme.chipFill))
            Text(board.currentListTag.map { "Nothing in \($0.name) yet" } ?? "No tasks yet")
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
            Text(emptyText).font(.system(size: 13)).foregroundStyle(model.theme.strongText).multilineTextAlignment(.center).frame(maxWidth: 420)
            Text("Or paste a Slack link above to add one thread right away.").font(.system(size: 12)).foregroundStyle(model.theme.subtitleText)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(model.theme.cardBorder, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
    }

    private var emptyText: String {
        if let list = board.currentListTag {
            var parts: [String] = []
            if !list.reactions.isEmpty { parts.append("React with \(list.reactions.map { ":\($0):" }.joined(separator: " ")) on a Slack message") }
            if list.slackList == .saved { parts.append("save a message in Slack") }
            let how = parts.isEmpty ? "Add this tag's emoji in Edit tags" : parts.joined(separator: " or ")
            return "\(how), then press Sync \(list.name)."
        }
        return "Tag a Slack thread with one of your task emoji (see Edit tags…), then press Sync all Slack tags. Claude reads each thread and adds a card with the next action."
    }
}

// MARK: Pieces

private struct PageTab: View {
    @EnvironmentObject var model: AppModel
    let name: String
    let count: Int?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(name).foregroundStyle(selected ? model.theme.segmentTextSelected : model.theme.segmentText)
                if let count { Text("\(count)").foregroundStyle(selected ? model.theme.segmentText : model.theme.subtitleText).monospacedDigit() }
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10).frame(height: 23)
            .background(RoundedRectangle(cornerRadius: 6).fill(selected ? model.theme.segmentSelected : Color.clear)
                .shadow(color: selected ? model.theme.segmentShadow : .clear, radius: 1, y: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// An outlined text button; while `busy` a spinner replaces the icon and the label says "Cancel sync" (with `onCancel`) or "Syncing…".
private struct OutlineButton: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.isEnabled) private var enabled
    let title: String
    var symbol: String?
    var busy = false
    var onCancel: (() -> Void)?
    let action: () -> Void

    var body: some View {
        Button { if busy { onCancel?() } else { action() } } label: {
            HStack(spacing: 6) {
                if busy {
                    ProgressView().controlSize(.mini)
                    Text(onCancel == nil ? "Syncing…" : "Cancel sync")
                } else {
                    if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)) }
                    Text(title)
                }
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(model.theme.strongText)
            .padding(.horizontal, 12).frame(height: 29)
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(model.theme.outlineStroke))
            .opacity(enabled || busy ? 1 : 0.45)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(busy && onCancel == nil)
    }
}

private struct ShowMoreButton: View {
    @EnvironmentObject var model: AppModel
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Show \(count) more").font(.system(size: 12, weight: .medium)).foregroundStyle(model.theme.strongText)
                .frame(maxWidth: .infinity).frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(model.theme.cardBackground))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(model.theme.cardBorder))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct OpenLink: View {
    @EnvironmentObject var model: AppModel
    let permalink: String

    var body: some View {
        Button("Open ↗") { if let url = URL(string: permalink) { NSWorkspace.shared.open(url) } }
            .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(model.theme.strongText)
            .help("Open in Slack")
    }
}

private struct BoardColumn<Cards: View>: View {
    @EnvironmentObject var model: AppModel
    let name: String
    let count: Int
    let onDrop: ([String]) -> Bool
    @ViewBuilder let cards: () -> Cards
    @State private var targeted = false

    /// Circle for Todo, half circle for In progress, a slashed circle for Blocked and a check for Done, in the status colour.
    private var icon: String {
        switch SlackColumns.canonical(name) {
        case "In progress": return "circle.lefthalf.filled"
        case "Blocked": return "nosign"
        case SlackColumns.done: return "checkmark"
        default: return "circle"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 10, weight: .semibold)).foregroundStyle(model.theme.statusColors(name).text)
                Text(name).font(.system(size: 12, weight: .semibold)).foregroundStyle(model.theme.strongText).lineLimit(1)
                CountChip(count: count)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4).padding(.bottom, 2)
            cards()
        }
        .padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 8)
        .frame(maxWidth: .infinity, minHeight: 280, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.columnBackground))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(targeted ? model.theme.accent : Color.clear, lineWidth: 1.5))
        .dropDestination(for: String.self) { ids, _ in onDrop(ids) } isTargeted: { targeted = $0 }
    }
}

private struct CountChip: View {
    @EnvironmentObject var model: AppModel
    let count: Int

    var body: some View {
        Text("\(count)").font(.system(size: 11, weight: .medium)).foregroundStyle(model.theme.segmentText)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(model.theme.chipFill))
    }
}

private struct Chip: View {
    @EnvironmentObject var model: AppModel
    let text: String
    var attention = false
    var colors: (fill: Color, text: Color)?

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(colors?.text ?? (attention ? model.theme.attentionText : model.theme.chipText))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(colors?.fill ?? (attention ? model.theme.attentionFill : model.theme.chipFill)))
    }
}

/// Lays chips out left to right and wraps them onto new lines.
private struct ChipFlow: Layout {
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

/// Marks a task that has a note in the open vault.
private struct NoteIcon: View {
    var body: some View {
        Image(systemName: "note.text").font(.system(size: 11)).help("Has a note")
    }
}

private struct TaskCard: View {
    @EnvironmentObject var model: AppModel
    let task: SlackTask
    let list: Bool
    let doneColumn: String?
    var tagName: String?
    let syncing: Bool
    let online: Bool
    var highlighted = false
    var hasNote = false
    var onOpen: () -> Void = {}
    let onSync: () -> Void
    let onCancelSync: () -> Void
    let onArchive: () -> Void
    @State private var hovering = false

    static func channelLabel(_ task: SlackTask) -> String { task.channelName.map { "#\($0)" } ?? task.channelID }
    static func title(_ task: SlackTask) -> String {
        (task.summary ?? task.snippet ?? task.permalink).replacingOccurrences(of: "\n", with: " ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Self.title(task)).font(.system(size: 13, weight: .medium)).foregroundStyle(model.theme.segmentTextSelected).lineLimit(3)
                .strikethrough(!list && SlackColumns.canonical(task.status) == SlackColumns.done)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !list, let next = task.nextAction, !next.isEmpty {
                Text("→  \(next)").font(.system(size: 12, weight: .semibold)).foregroundStyle(model.theme.strongText).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if hasChips {
                ChipFlow(spacing: 5) {
                    if !list { Chip(text: SlackColumns.canonical(task.status) ?? SlackColumns.all[0], colors: model.theme.statusColors(task.status)) }
                    ForEach(task.reactions, id: \.self) { Chip(text: SlackEmoji.label(for: $0)) }
                    if let tagName { Chip(text: tagName) }
                    if task.synced == nil {
                        Chip(text: "Waiting for sync")
                    } else if !list, let replies = task.replies {
                        Chip(text: "\(replies) \(replies == 1 ? "reply" : "replies")")
                    }
                    if let new = task.newReplies { Chip(text: "\(new) new", attention: true) }
                    if !list, let days = task.quietDays(now: Date(), doneColumn: doneColumn) {
                        Chip(text: "quiet \(days)d", attention: true)
                    }
                }
            }
            HStack(spacing: 8) {
                if let number = task.number {
                    Text("#\(number)").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                }
                if hasNote { NoteIcon() }
                Text(footerText).lineLimit(1)
                Spacer(minLength: 0)
                if syncing {
                    ProgressView().controlSize(.mini)
                    Text("Syncing").font(.system(size: 11, weight: .medium)).foregroundStyle(model.theme.strongText)
                }
                Menu {
                    if syncing {
                        Button("Cancel sync", action: onCancelSync)
                    } else {
                        Button("Sync this task", action: onSync).disabled(!online)
                    }
                    Button("Archive", action: onArchive)
                } label: {
                    Text("⋯").font(.system(size: 14, weight: .bold)).foregroundStyle(model.theme.segmentText)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("More")
                OpenLink(permalink: task.permalink)
            }
            .font(.system(size: 11)).foregroundStyle(model.theme.subtitleText)
        }
        .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 10)
        .background(RoundedRectangle(cornerRadius: 9).fill(model.theme.cardBackground))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(highlighted ? model.theme.accent : hovering ? model.theme.cardBorderHover : model.theme.cardBorder,
                                                                  lineWidth: highlighted ? 1.5 : 1))
        .shadow(color: model.theme.cardShadow, radius: 2, y: 1)
        .contentShape(Rectangle())
        .onHover { inside in
            guard inside != hovering else { return }
            hovering = inside
            if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
        .onDisappear { if hovering { hovering = false; NSCursor.pop() } }
        .onTapGesture(perform: onOpen)
        .draggable(task.id)
    }

    private var footerText: String {
        let channel = Self.channelLabel(task)
        guard let last = task.lastReply else { return channel }
        return channel + "  ·  " + RelativeDateTimeFormatter.abbreviated.localizedString(for: last, relativeTo: Date())
    }

    private var hasChips: Bool {
        !list || !task.reactions.isEmpty || tagName != nil || task.synced == nil || (!list && task.replies != nil) || task.newReplies != nil || (!list && task.quietDays(now: Date(), doneColumn: doneColumn) != nil)
    }
}

private extension RelativeDateTimeFormatter {
    static let abbreviated: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()
}
