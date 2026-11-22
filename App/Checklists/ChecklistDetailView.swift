import SwiftUI
import StudioCore

/// One checklist: title, progress, meta line and its sections with foldable groups and a folded done row.
struct ChecklistDetailView: View {
    @EnvironmentObject var model: AppModel
    let entry: ChecklistEntry
    let vaultName: String
    let readOnly: Bool
    let apply: (ChecklistOp) -> Void
    /// Folded section titles (`""` = implicit group).
    @State private var folded: Set<String> = []
    /// Sections whose checked items are shown.
    @State private var doneShown: Set<String> = []
    /// Line of the item the keyboard acts on.
    @State private var cursor: Int?
    @FocusState private var focused: Bool

    private var checklist: Checklist { entry.checklist }

    private struct Spot { let section: Int; let item: Int }

    /// Items in screen order: open items, then checked ones when their done row is open; folded sections skipped.
    private var visible: [Spot] {
        checklist.sections.enumerated().flatMap { s, section -> [Spot] in
            let key = section.title ?? ""
            guard !folded.contains(key) else { return [] }
            let open = section.items.indices.filter { !section.items[$0].checked }
            let done = doneShown.contains(key) ? section.items.indices.filter { section.items[$0].checked } : []
            return (open + done).map { Spot(section: s, item: $0) }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                header
                if readOnly { readOnlyNotice }
                ForEach(Array(checklist.sections.enumerated()), id: \.offset) { index, section in
                    sectionView(section, index: index)
                }
                hint
            }
            .padding(.horizontal, 22).padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(.space) { tick(cursor) ? .handled : .ignored }
        .onKeyPress(.upArrow) { moveCursor(-1); return .handled }
        .onKeyPress(.downArrow) { moveCursor(1); return .handled }
        .onAppear {
            folded = ChecklistsModel.folded(vault: model.activeVault?.id, relPath: entry.relPath)
            focused = true
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text(checklist.title).font(.system(size: 18, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                Text("\(checklist.done) of \(checklist.total) done").font(.system(size: 12, weight: .medium)).foregroundStyle(model.theme.segmentText)
            }
            Text(meta).font(.system(size: 11)).foregroundStyle(model.theme.subtitleText).lineLimit(1)
        }
    }

    private var meta: String {
        let groups = checklist.sections.filter { $0.title != nil }.count
        return [vaultName, "\(groups) \(groups == 1 ? "group" : "groups")"].joined(separator: "  ·  ")
    }

    private var readOnlyNotice: some View {
        Text("Unsaved changes in the editor. Save to edit here.")
            .font(.system(size: 12)).foregroundStyle(model.theme.chipText)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 6).fill(model.theme.chipFill))
            .padding(.top, 8)
    }

    private var hint: some View {
        Text("Space tick  ·  ↑↓ move").font(.system(size: 11, weight: .medium)).foregroundStyle(model.theme.subtitleText)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.top, 12)
    }

    @ViewBuilder private func sectionView(_ section: ChecklistSection, index: Int) -> some View {
        let key = section.title ?? ""
        if let title = section.title { sectionHeader(title, section: section, key: key) }
        if !folded.contains(key) {
            ForEach(section.items.indices.filter { !section.items[$0].checked }, id: \.self) { i in
                itemRow(section, index: i)
            }
            if section.done > 0 {
                doneRow(section.done, shown: doneShown.contains(key)) {
                    if doneShown.contains(key) { doneShown.remove(key) } else { doneShown.insert(key) }
                }
                if doneShown.contains(key) {
                    ForEach(section.items.indices.filter { section.items[$0].checked }, id: \.self) { i in
                        itemRow(section, index: i)
                    }
                }
            }
        }
    }

    private func sectionHeader(_ title: String, section: ChecklistSection, key: String) -> some View {
        Button { toggleFold(key) } label: {
            HStack(spacing: 8) {
                Image(systemName: folded.contains(key) ? "chevron.right" : "chevron.down")
                    .font(.system(size: 9, weight: .semibold)).foregroundStyle(model.theme.subtitleText).frame(width: 10)
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(model.theme.strongText).lineLimit(1)
                Text("\(section.done)/\(section.total)").font(.system(size: 11, weight: .medium)).foregroundStyle(model.theme.subtitleText)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4).padding(.top, 10).padding(.bottom, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func doneRow(_ count: Int, shown: Bool, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Text("✓").font(.system(size: 11, weight: .bold)).foregroundStyle(model.theme.segmentText).frame(width: 15)
                Text("\(count) done  ·  \(shown ? "hide" : "show")").font(.system(size: 13)).foregroundStyle(model.theme.subtitleText)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6).padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func itemRow(_ section: ChecklistSection, index: Int) -> some View {
        let item = section.items[index]
        return ChecklistItemRow(item: item, current: cursor == item.line && focused, readOnly: readOnly,
                                onTick: { tick(item.line) },
                                onSelect: { cursor = item.line; focused = true })
    }

    private func toggleFold(_ key: String) {
        if folded.contains(key) { folded.remove(key) } else { folded.insert(key) }
        ChecklistsModel.setFolded(folded, vault: model.activeVault?.id, relPath: entry.relPath)
    }

    /// Ticks or unticks the item on `line`; false when nothing was sent.
    @discardableResult private func tick(_ line: Int?) -> Bool {
        guard !readOnly, let line else { return false }
        for section in checklist.sections {
            guard let index = section.items.firstIndex(where: { $0.line == line }) else { continue }
            cursor = line
            apply(.setChecked(ChecklistsModel.ref(section, index), !section.items[index].checked))
            return true
        }
        return false
    }

    private func moveCursor(_ step: Int) {
        let lines = visible.map { checklist.sections[$0.section].items[$0.item].line }
        guard !lines.isEmpty else { return }
        guard let cursor, let at = lines.firstIndex(of: cursor) else {
            self.cursor = cursor.flatMap { c in lines.min { abs($0 - c) < abs($1 - c) } } ?? (step > 0 ? lines.first : lines.last)
            return
        }
        self.cursor = lines[min(max(at + step, 0), lines.count - 1)]
    }
}

/// One item: a checkbox that ticks on click, then the text; checked items are struck through and muted.
private struct ChecklistItemRow: View {
    @EnvironmentObject var model: AppModel
    let item: ChecklistItem
    let current: Bool
    let readOnly: Bool
    let onTick: () -> Void
    let onSelect: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Button(action: onTick) { box }
                .buttonStyle(.plain)
                .disabled(readOnly)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
            Text(item.text).font(.system(size: 13))
                .foregroundStyle(item.checked ? model.theme.subtitleText : model.theme.strongText)
                .strikethrough(item.checked, color: model.theme.subtitleText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(current ? model.theme.selectedRow : (hovering ? model.theme.hoverRow : Color.clear)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: onSelect)
    }

    private var box: some View {
        RoundedRectangle(cornerRadius: 4)
            .strokeBorder(item.checked ? Color.clear : model.theme.iconMuted, lineWidth: 1.5)
            .background(RoundedRectangle(cornerRadius: 4).fill(item.checked ? model.theme.subtitleText : Color.clear))
            .overlay {
                if item.checked {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(model.theme.columnBackground)
                }
            }
            .frame(width: 15, height: 15)
            .opacity(readOnly ? 0.5 : 1)
            .contentShape(Rectangle())
    }
}
