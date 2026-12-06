import SwiftUI
import StudioCore

private struct RenamePrompt: Identifiable {
    let url: URL
    var id: String { url.path }
}

struct SidebarView: View {
    @EnvironmentObject var model: AppModel
    @State private var prompt: RenamePrompt?
    @State private var promptText = ""
    @State private var deleteTarget: URL?
    @FocusState private var searchFocused: Bool
    @State private var vaultHover = false
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 0) {
            header
            searchField
            ScrollView {
                list.padding(.horizontal, 10).padding(.bottom, 8)
                    .frame(maxWidth: .infinity, minHeight: 300, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .onTapGesture { model.sidebarFocus = nil }
                    .dropDestination(for: URL.self) { urls, _ in
                        guard let root = model.rootFolder else { return false }
                        model.move(urls, into: root)
                        return true
                    }
            }
        }
        .onChange(of: model.searching) { _, on in searchFocused = on }
        .onChange(of: searchFocused) { _, focused in
            if !focused && model.query.isEmpty { model.searching = false }
        }
        .alert("Rename", isPresented: Binding(get: { prompt != nil }, set: { if !$0 { prompt = nil } }), presenting: prompt) { p in
            TextField("Name", text: $promptText)
            Button("OK") { model.rename(p.url, to: promptText) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Move to Trash?", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }), presenting: deleteTarget) { url in
            Button("Move \(url.lastPathComponent) to Trash", role: .destructive) { model.delete(url) }
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Menu {
                    ForEach(model.vaults) { vault in
                        Button {
                            model.switchVault(vault)
                        } label: {
                            if vault.id == model.activeVault?.id { Label(vault.name, systemImage: "checkmark") } else { Text(vault.name) }
                        }
                    }
                    Divider()
                    Button("Manage Vaults…") { openSettings(tab: .vaults) }
                } label: {
                    HStack(spacing: 6) {
                        Text(model.activeVault?.name ?? model.rootFolder?.lastPathComponent ?? "Vault")
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(model.theme.iconActive).lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(model.theme.subtitleText)
                    }
                    .background(RoundedRectangle(cornerRadius: 6).fill(vaultHover ? model.theme.hoverRow : Color.clear).padding(-4))
                    .onHover { vaultHover = $0 }
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                Text("Vault · \(fileCount) diagrams & notes").font(.system(size: 12)).foregroundStyle(model.theme.subtitleText).lineLimit(1)
            }
            Spacer(minLength: 0)
            ChromeIconButton(symbol: "doc.badge.plus", help: "New file", size: 26, glyph: 13) { model.beginNew(.file) }
            ChromeIconButton(symbol: "folder.badge.plus", help: "New folder", size: 26, glyph: 13) { model.beginNew(.folder) }
        }
        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 12)
    }

    private var fileCount: Int { LibraryScanner.fileCount(model.tree) }

    private var searchField: some View {
        HStack(spacing: 6) {
            TextField("Jump to file", text: $model.query)
                .textFieldStyle(.plain).font(.system(size: 13))
                .focused($searchFocused)
                .onSubmit { if let first = matches.first { model.select(first.id) } }
                .onExitCommand { model.query = ""; searchFocused = false }
            if !searchFocused && model.query.isEmpty {
                Text("⌘P").font(.system(size: 12)).foregroundStyle(model.theme.subtitleText)
            }
        }
        .padding(.horizontal, 10).frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 8).fill(model.theme.tabTrack))
        .contentShape(Rectangle())
        .onTapGesture { searchFocused = true }
        .padding(.horizontal, 10).padding(.bottom, 14)
    }

    private var treePaths: Set<String> {
        func paths(_ nodes: [FileNode]) -> [String] {
            nodes.flatMap { $0.isDirectory ? paths($0.children ?? []) : [$0.id.standardizedFileURL.path] }
        }
        return Set(paths(model.tree))
    }

    private var bookmarkedFiles: [URL] {
        model.bookmarks.shown(among: treePaths).map { URL(fileURLWithPath: $0) }
    }

    private var recentFiles: [URL] {
        let unmarked = treePaths.filter { !model.bookmarks.contains($0) }
        return model.recent.shown(excluding: model.selection?.standardizedFileURL.path, among: unmarked, limit: 3)
            .map { URL(fileURLWithPath: $0) }
    }

    @ViewBuilder private func fileSection(_ title: String, _ urls: [URL]) -> some View {
        if !urls.isEmpty {
            sectionLabel(title)
            ForEach(urls, id: \.self) { url in
                TreeRow(node: FileNode(id: url, name: url.lastPathComponent, isDirectory: false), depth: 0) { menu(for: $0) }
            }
            Color.clear.frame(height: 14)
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(model.theme.subtitleText)
            .padding(.horizontal, 2).padding(.bottom, 2)
    }

    @ViewBuilder private var list: some View {
        VStack(alignment: .leading, spacing: 2) {
            if model.query.isEmpty {
                fileSection("Bookmarks", bookmarkedFiles)
                fileSection("Recent", recentFiles)
                sectionLabel("Files")
                if let item = model.newItem, item.parent.standardizedFileURL.path == model.rootFolder?.standardizedFileURL.path {
                    DraftRow(kind: item.kind)
                }
                ForEach(model.tree.filter { !$0.isDirectory }) { TreeRow(node: $0, depth: 0) { menu(for: $0) } }
                ForEach(model.tree.filter(\.isDirectory)) { TreeRow(node: $0, depth: 0, startsExpanded: true) { menu(for: $0) } }
            } else if matches.isEmpty {
                Text("No matches").font(.system(size: 13)).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.vertical, 6)
            } else {
                ForEach(matches) { TreeRow(node: $0, depth: 0) { menu(for: $0) } }
            }
        }
    }

    private var matches: [FileNode] {
        func files(_ nodes: [FileNode]) -> [FileNode] {
            nodes.flatMap { $0.isDirectory ? files($0.children ?? []) : [$0] }
        }
        return files(model.tree).filter { $0.name.localizedCaseInsensitiveContains(model.query) }
    }

    @ViewBuilder private func menu(for node: FileNode) -> some View {
        if node.isDirectory {
            Button("New File…") { model.beginNew(.file, in: node.id) }
            Button("New Folder…") { model.beginNew(.folder, in: node.id) }
        }
        if !node.isDirectory {
            Button(model.bookmarks.contains(node.id.standardizedFileURL.path) ? "Remove Bookmark" : "Add Bookmark") { model.toggleBookmark(node.id) }
        }
        Button("Copy Name") { copy(node.name) }
        Button("Copy Path") { copy(node.id.path) }
        Divider()
        Button("Rename…") { promptText = node.name; prompt = RenamePrompt(url: node.id) }
        Button("Delete…", role: .destructive) { deleteTarget = node.id }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// Indent per tree level: a chevron (12) plus its gap (8), so a child's first slot sits under its parent's icon.
private let treeIndent: CGFloat = 20

/// One file or folder row with a grey selected state and a lighter grey hover highlight.
private struct TreeRow<Menu: View>: View {
    @EnvironmentObject var model: AppModel
    let node: FileNode
    let depth: Int
    var startsExpanded = false
    @ViewBuilder let menu: (FileNode) -> Menu
    @AppStorage("showFolderIcons") private var showFolderIcons = true
    @AppStorage("showFileIcons") private var showFileIcons = true
    @State private var hovering = false
    @State private var dropTargeted = false

    private var expanded: Bool {
        let opensForSelection = model.selection.map { $0.path.hasPrefix(node.id.path + "/") } ?? false
        return model.isExpanded(node.id, default: startsExpanded || receivesNewItem || opensForSelection)
    }
    private var dropFolder: URL { node.isDirectory ? node.id : node.id.deletingLastPathComponent() }
    private var isSelected: Bool { !node.isDirectory && model.selection == node.id }
    private var isFocusedFolder: Bool { node.isDirectory && model.sidebarFocus == node.id }
    private var receivesNewItem: Bool { model.newItem?.parent.standardizedFileURL.path == node.id.standardizedFileURL.path }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                if node.isDirectory {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(model.theme.subtitleText)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 12)
                    if showFolderIcons { Image(systemName: expanded ? "folder.fill" : "folder").foregroundStyle(model.theme.subtitleText).frame(width: 16) }
                    Text(node.name).fontWeight(.medium).foregroundStyle(model.theme.rowText).lineLimit(1)
                } else {
                    Color.clear.frame(width: 12, height: 1)
                    if showFileIcons {
                        Image(systemName: fileSymbol(node.id)).font(.system(size: 11))
                            .foregroundStyle(isSelected ? model.theme.iconActive : model.theme.subtitleText).frame(width: 16)
                    }
                    Text(node.name).fontWeight(isSelected ? .medium : .regular)
                        .foregroundStyle(isSelected ? model.theme.segmentTextSelected : model.theme.rowText).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 13))
            .frame(height: 28)
            .padding(.leading, 8 + CGFloat(depth) * treeIndent)
            .padding(.trailing, 8)
            .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? model.theme.selectedRow : (hovering || isFocusedFolder || dropTargeted ? model.theme.hoverRow : Color.clear)))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onTapGesture {
                model.sidebarFocus = node.id
                if node.isDirectory { withAnimation(.easeOut(duration: 0.12)) { model.setExpanded(node.id, !expanded) } } else { model.select(node.id) }
            }
            .draggable(node.id)
            .dropDestination(for: URL.self) { urls, _ in
                model.move(urls, into: dropFolder)
                return true
            } isTargeted: { dropTargeted = $0 }
            .contextMenu { menu(node) }

            if expanded, let children = node.children {
                VStack(alignment: .leading, spacing: 2) {
                    if let item = model.newItem, receivesNewItem { DraftRow(kind: item.kind, depth: depth + 1) }
                    ForEach(children) { child in
                        TreeRow(node: child, depth: depth + 1, menu: menu)
                    }
                }
                .overlay(alignment: .leading) {
                    Rectangle().fill(model.theme.border).frame(width: 1).padding(.leading, 14 + CGFloat(depth) * treeIndent)
                }
            }
        }
        .onChange(of: model.newItem) { _, item in
            if item?.parent.standardizedFileURL.path == node.id.standardizedFileURL.path { model.setExpanded(node.id, true) }
        }
    }
}

/// Diamond for diagrams, lines for markdown, as in the mockup.
private func fileSymbol(_ url: URL) -> String {
    DocumentKind(url: url) == .markdown ? "line.3.horizontal" : "diamond"
}

/// A tree row with a text field to name a new file or folder; an empty name drops it.
private struct DraftRow: View {
    @EnvironmentObject var model: AppModel
    let kind: NewItemKind
    var depth = 0
    @AppStorage("showFolderIcons") private var showFolderIcons = true
    @AppStorage("showFileIcons") private var showFileIcons = true
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Color.clear.frame(width: 12, height: 1)
            if kind == .folder ? showFolderIcons : showFileIcons {
                Image(systemName: kind == .folder ? "folder" : "diamond").foregroundStyle(.secondary).frame(width: 16)
            }
            TextField(kind == .folder ? "Folder name" : "File name", text: $name)
                .textFieldStyle(.plain).focused($focused)
                .onSubmit { model.commitNewItem(named: name) }
                .onExitCommand { model.newItem = nil }
        }
        .font(.system(size: 13))
        .frame(height: 28)
        .padding(.leading, 8 + CGFloat(depth) * treeIndent).padding(.trailing, 8)
        .background(RoundedRectangle(cornerRadius: 6).fill(model.theme.hoverRow))
        .onAppear {
            name = model.newItem?.initialName ?? ""
            focused = true
        }
        .onChange(of: model.newItem) { _, item in name = item?.initialName ?? "" }
        .onChange(of: focused) { _, now in
            if !now && model.newItem != nil { model.commitNewItem(named: name) }
        }
    }
}
