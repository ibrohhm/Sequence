import SwiftUI
import StudioCore

/// The Checklists page: the vault's checklists on the left, the selected one on the right.
struct ChecklistsView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var list: ChecklistsModel
    @State private var doneOpen = false

    private var vaultName: String { model.activeVault?.name ?? model.rootFolder?.lastPathComponent ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Checklists").font(.system(size: 20, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
                .frame(height: 29)
            if model.rootFolder == nil {
                message("Open a vault to keep checklists.")
            } else if list.loaded && list.entries.isEmpty {
                message("No checklists in \(vaultName) yet. A checklist is a markdown file with checklist: true in its front matter.")
            } else {
                HStack(alignment: .top, spacing: 12) {
                    sidebar.frame(width: 300).frame(maxHeight: .infinity, alignment: .top).pane(model.theme)
                    Group {
                        if let entry = list.current {
                            ChecklistDetailView(entry: entry, vaultName: vaultName, readOnly: editorHasUnsavedChanges(entry)) { op in
                                if let failure = list.apply(op, to: entry) { model.notice = failure }
                            }
                            .id(entry.relPath)
                        } else {
                            Color.clear
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .pane(model.theme)
                }
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { list.refresh(root: model.rootFolder) }
    }

    /// True when the editor holds this file with edits that are not saved, so ticks would fight them.
    private func editorHasUnsavedChanges(_ entry: ChecklistEntry) -> Bool {
        guard let session = model.session, session.isDirty else { return false }
        return session.url.resolvingSymlinksInPath().path == entry.url.resolvingSymlinksInPath().path
    }

    private func message(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(model.theme.subtitleText)
            .multilineTextAlignment(.center).frame(maxWidth: 420)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(vaultName)  ·  \(list.entries.count) \(list.entries.count == 1 ? "checklist" : "checklists")")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(model.theme.subtitleText).lineLimit(1)
                    .padding(.horizontal, 8).padding(.bottom, 2)
                ForEach(list.active, id: \.relPath) { row($0) }
                if !list.done.isEmpty {
                    Button { doneOpen.toggle() } label: {
                        HStack(spacing: 8) {
                            Image(systemName: doneOpen ? "chevron.down" : "chevron.right")
                                .font(.system(size: 9, weight: .semibold)).foregroundStyle(model.theme.subtitleText).frame(width: 10)
                            Text("Done").font(.system(size: 12, weight: .semibold)).foregroundStyle(model.theme.strongText)
                            Text("\(list.done.count)").font(.system(size: 11, weight: .medium)).foregroundStyle(model.theme.subtitleText)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if doneOpen { ForEach(list.done, id: \.relPath) { row($0) } }
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 12)
        }
    }

    private func row(_ entry: ChecklistEntry) -> some View {
        ChecklistRow(entry: entry, selected: entry.relPath == list.selected) { list.selected = entry.relPath }
    }
}

/// One checklist in the left list: title, done/total and a neutral progress bar.
private struct ChecklistRow: View {
    @EnvironmentObject var model: AppModel
    let entry: ChecklistEntry
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let checklist = entry.checklist
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(checklist.title).font(.system(size: 13, weight: selected ? .medium : .regular))
                    .foregroundStyle(selected ? model.theme.segmentTextSelected : model.theme.strongText)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                Text("\(checklist.done)/\(checklist.total)").font(.system(size: 11, weight: .medium)).foregroundStyle(model.theme.segmentText)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(model.theme.cardBorderHover)
                    Capsule().fill(model.theme.segmentText)
                        .frame(width: checklist.total == 0 ? 0 : proxy.size.width * CGFloat(checklist.done) / CGFloat(checklist.total))
                }
            }
            .frame(height: 3)
        }
        .padding(.horizontal, 10).padding(.top, 9).padding(.bottom, 10)
        .background(RoundedRectangle(cornerRadius: 7).fill(selected ? model.theme.chipFill : (hovering ? model.theme.hoverRow : Color.clear)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: action)
    }
}

private extension View {
    /// A rounded pane on the page, like the board columns.
    func pane(_ theme: Theme) -> some View {
        background(RoundedRectangle(cornerRadius: 10).fill(theme.columnBackground))
    }
}
