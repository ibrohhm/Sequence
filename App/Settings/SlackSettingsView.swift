import SwiftUI
import StudioCore

/// Settings > Slack: the tags with their counts and sync, board options, and what the sync runs on.
struct SlackSettingsView: View {
    @StateObject private var board = SlackTasksModel()
    @ObservedObject private var vaults = VaultStore.shared
    @AppStorage("groupTasksByTag") private var grouped = true
    @AppStorage("theme") private var rawTheme = "light"
    @Environment(\.openWindow) private var openWindow
    @State private var claude: URL?
    private var theme: Theme { Theme(rawValue: rawTheme) ?? .light }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SettingsPageHeader(title: "Slack",
                               subtitle: "Tag a thread with an emoji reaction and it becomes a task.\nSync runs only when you press it, per tag or per task.") {
                let busy = board.syncing.contains("tag:*")
                Button { board.sync(tags: board.tags, key: "tag:*") } label: {
                    HStack(spacing: 6) {
                        if busy { ProgressView().controlSize(.mini) } else { Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .semibold)) }
                        Text(busy ? "Syncing…" : "Sync all tags")
                    }
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.colorScheme == .dark ? Color.black : Color.white)
                    .padding(.horizontal, 12).frame(height: 29)
                    .background(RoundedRectangle(cornerRadius: 7).fill(theme.segmentTextSelected))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(busy || board.tags.isEmpty)
            }
            if let notice = board.notice {
                Text(notice).font(.system(size: 12)).foregroundStyle(theme.attentionText).textSelection(.enabled)
            }
            SettingsGroup(title: "Tags", trailing: {
                Button("Edit tags…") { openWindow(id: "slack-tags") }
                    .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.strongText)
            }) {
                ForEach(board.tags) { tagRow($0) }
            }
            SettingsGroup(title: "Board") {
                SettingsRow(title: "Group tasks by tag", detail: "Each tag gets its own section with Todo, In progress, Blocked and Done") {
                    Toggle("", isOn: $grouped).toggleStyle(.switch).labelsHidden().controlSize(.small)
                }
                SettingsRow(title: "Pasted links go to", detail: "Default for the \"Add to\" menu on the board") {
                    Menu {
                        ForEach(board.boardTags) { tag in Button(tag.name) { board.setAddTag(tag.id) } }
                    } label: {
                        Text("\(board.addTag?.name ?? "—")  ⌄").font(.system(size: 12, weight: .medium)).foregroundStyle(theme.strongText)
                            .padding(.horizontal, 10).frame(height: 26)
                            .background(RoundedRectangle(cornerRadius: 6).fill(theme.tabTrack))
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                }
            }
            SettingsGroup(title: "Sync engine") {
                SettingsRow(title: "Claude Code", detail: claude?.path ?? "Not found. Install Claude Code to sync Slack.") {
                    if claude != nil {
                        SettingsChip(text: "✓ Ready", colors: theme.statusColors(SlackColumns.done))
                    } else {
                        SettingsChip(text: "Missing", colors: (theme.attentionFill, theme.attentionText))
                    }
                }
                SettingsRow(title: "Slack access", detail: "Reads Slack through Workbench; direct Slack access is off during sync") { EmptyView() }
                SettingsRow(title: "Time limit", detail: "A sync that runs longer is stopped") {
                    Text("10 min").font(.system(size: 13)).foregroundStyle(theme.strongText)
                }
            }
            Text("Tasks live in the open vault's .sequence/tasks/ folder, one file per tag. Nothing syncs in the background.")
                .font(.system(size: 12)).foregroundStyle(theme.subtitleText)
        }
        .onAppear {
            board.start()
            claude = try? ToolLocator(searchDirs: ToolLocator.claudeDirs).claude()
        }
        .task(id: vaults.activePath) { board.setRoot(vaults.activePath.map { URL(fileURLWithPath: $0, isDirectory: true) }) }
        .onDisappear { board.stop() }
    }

    private func tagRow(_ tag: SlackTag) -> some View {
        let key = SlackTasksModel.syncKey(tag: tag.id)
        let syncing = board.syncing.contains(key) || board.syncing.contains("tag:*")
        let count = SlackBoard.activeCount(board.tasks, tags: [tag.id])
        let synced = SlackBoard.lastSynced(board.tasks, tag: tag.id)
        let glyph = tag.reactions.first.flatMap(SlackEmoji.glyph(for:)) ?? "#"
        return HStack(spacing: 12) {
            Text(glyph).font(.system(size: 14)).frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 8).fill(theme.chipFill))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(tag.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.segmentTextSelected)
                    let badges = [tag.builtin ? "Built-in" : nil, tag.kind == .list ? "list view" : nil].compactMap { $0 }
                    if !badges.isEmpty { SettingsChip(text: badges.joined(separator: " · ")) }
                }
                let source = SlackBoard.source(of: tag)
                if !source.isEmpty { Text(source).font(.system(size: 12)).foregroundStyle(theme.subtitleText) }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 3) {
                Text("\(count) \(count == 1 ? "task" : "tasks")").font(.system(size: 12)).foregroundStyle(theme.strongText)
                Text(syncing ? "syncing…" : synced.map { "synced " + Self.ago.localizedString(for: $0, relativeTo: Date()) } ?? "never synced")
                    .font(.system(size: 11)).foregroundStyle(theme.subtitleText)
            }
            Button { board.sync(tags: [tag], key: key) } label: {
                Group {
                    if syncing { ProgressView().controlSize(.mini) } else { Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold)) }
                }
                .foregroundStyle(theme.strongText)
                .frame(width: 30, height: 30)
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(syncing ? Color.clear : theme.outlineStroke))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(syncing).help("Sync \(tag.name)")
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .settingsRowDivider(theme)
    }

    private static let ago: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()
}
