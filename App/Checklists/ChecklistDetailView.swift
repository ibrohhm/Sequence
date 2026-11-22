import SwiftUI
import StudioCore

/// One checklist: title, progress, meta line and its sections, edited in place from the keyboard and ⋯ menus.
struct ChecklistDetailView: View {
    @EnvironmentObject var model: AppModel
    let entry: ChecklistEntry
    let vaultName: String
    let readOnly: Bool
    /// Claude's changes since the checklist was last seen.
    let marks: ChecklistMarks?
    /// Folded section titles (`""` = implicit group).
    @State private var folded: Set<String> = []
    /// Sections whose checked items are shown.
    @State private var doneShown: Set<String> = []
    /// Line of the item the keyboard acts on.
    @State private var cursor: Int?
    @State private var editing: Editing?
    @State private var text = ""
    @State private var confirm: Confirm?
    @FocusState private var listFocused: Bool
    @FocusState private var editFocused: Bool

    /// Read live from the model so closures kept by AppKit (the ⌘V monitor) never act on an older parse.
    private var checklist: Checklist { model.checklists.entries.first { $0.relPath == entry.relPath }?.checklist ?? entry.checklist }

    /// What the inline field edits; items are addressed by section title and index.
    private enum Editing: Equatable {
        case item(section: String?, index: Int)
        case draft(section: String?, after: Int?)
        case section(String)
        case newSection
        case title
    }

    private enum Confirm: Equatable {
        case item(ItemRef)
        case section(String, items: Int)
        case checklist
    }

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
                if !checklist.sections.contains(where: { $0.title == nil }) {
                    if editing == .draft(section: nil, after: nil) { editRow() } else if checklist.sections.isEmpty && !readOnly {
                        ChecklistAddRow(title: "Add item") { start(.draft(section: nil, after: nil)) }
                    }
                }
                ForEach(Array(checklist.sections.enumerated()), id: \.offset) { index, section in
                    sectionView(section, index: index)
                }
                if !readOnly {
                    if editing == .newSection { editRow() } else { ChecklistAddRow(title: "Add section") { start(.newSection) } }
                }
                hint
            }
            .padding(.horizontal, 22).padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($listFocused)
        .onKeyPress(.space) { listKey { tick(cursor) } }
        .onKeyPress(.upArrow) { listKey { moveCursor(-1); return true } }
        .onKeyPress(.downArrow) { listKey { moveCursor(1); return true } }
        .onKeyPress(.return) {
            listKey {
                guard let hit = at(cursor) else { return false }
                start(.draft(section: hit.section.title, after: hit.index))
                return true
            }
        }
        .onKeyPress(keys: [.tab, KeyEquivalent("\u{19}")]) { press in
            listKey {
                guard let hit = at(cursor) else { return false }
                move(hit.section, hit.index, press.modifiers.contains(.shift) || press.key != .tab ? .outToNext : .intoAbove)
                return true
            }
        }
        .onKeyPress(.delete) {
            listKey {
                guard let hit = at(cursor), hit.section.items[hit.index].text.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
                run(.deleteItem(hit.section.ref(hit.index)))
                return true
            }
        }
        .onAppear {
            folded = ChecklistsModel.folded(vault: model.activeVault?.id, relPath: entry.relPath)
            seedCursor()
            if model.checklists.startDraft == entry.relPath {
                model.checklists.startDraft = nil
                start(.draft(section: nil, after: nil))
            } else {
                listFocused = true
            }
        }
        .onChange(of: checklist) { seedCursor() }
        .onChange(of: text) { _, value in
            guard value.contains(where: \.isNewline) else { return }
            switch editing {
            case .item, .draft, .newSection:
                commit()
                // A failed write keeps the row open; drop the line break so the next keystroke does not commit again.
                if editing != nil, text.contains(where: \.isNewline) { text = text.components(separatedBy: .newlines).joined(separator: " ") }
            default: break
            }
        }
        .alert(confirmTitle, isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), presenting: confirm) { target in
            Button(target == .checklist ? "Move to Trash" : "Delete", role: .destructive) { perform(target) }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                if editing == .title { editRow() } else {
                    Text(checklist.title).font(.system(size: 18, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
                        .lineLimit(1).truncationMode(.tail)
                        .onTapGesture(count: 2) { if !readOnly { start(.title) } }
                }
                Spacer(minLength: 0)
                Text("\(checklist.done) of \(checklist.total) done").font(.system(size: 12, weight: .medium)).foregroundStyle(model.theme.segmentText)
                ChecklistMenuButton(entries: [
                    ChecklistMenuEntry(title: "Rename", enabled: !readOnly) { start(.title) },
                    ChecklistMenuEntry(title: "Reveal in sidebar") { model.revealInSidebar(entry.url) },
                    ChecklistMenuEntry(title: "Open as file") { model.select(entry.url) },
                    ChecklistMenuEntry(title: "Delete…", destructive: true) { confirm = .checklist },
                ])
            }
            Text(meta).font(.system(size: 11)).foregroundStyle(model.theme.subtitleText).lineLimit(1)
        }
    }

    private var meta: String {
        let groups = checklist.sections.filter { $0.title != nil }.count
        return ([vaultName, "\(groups) \(groups == 1 ? "group" : "groups")"] + [marks?.summary].compactMap { $0 }).joined(separator: "  ·  ")
    }

    private var readOnlyNotice: some View {
        Text("Unsaved changes in the editor. Save to edit here.")
            .font(.system(size: 12)).foregroundStyle(model.theme.chipText)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 6).fill(model.theme.chipFill))
            .padding(.top, 8)
    }

    private var hint: some View {
        Text("Space tick · ↑↓ move · ⏎ new item · Tab into section above · ⇧Tab back · ⌫ delete empty")
            .font(.system(size: 11, weight: .medium)).foregroundStyle(model.theme.subtitleText)
            .padding(.top, 12)
    }

    // MARK: Sections

    @ViewBuilder private func sectionView(_ section: ChecklistSection, index: Int) -> some View {
        let key = section.title ?? ""
        if let title = section.title {
            if editing == .section(title) { editRow() } else { sectionHeader(title, section: section, key: key) }
        }
        if !folded.contains(key) {
            ForEach(section.items.indices.filter { !section.items[$0].checked }, id: \.self) { i in
                itemRow(section, index: i)
            }
            if section.done > 0 {
                doneRow(section.done, byClaude: marks?.claudeChecks[key] ?? 0, shown: doneShown.contains(key)) {
                    if doneShown.contains(key) { doneShown.remove(key) } else { doneShown.insert(key) }
                    listFocused = true
                }
                if doneShown.contains(key) {
                    ForEach(section.items.indices.filter { section.items[$0].checked }, id: \.self) { i in
                        itemRow(section, index: i)
                    }
                }
            }
            if editing == .draft(section: section.title, after: nil) { editRow() } else if !readOnly {
                ChecklistAddRow(title: "Add item") { start(.draft(section: section.title, after: nil)) }
            }
        }
    }

    private func sectionHeader(_ title: String, section: ChecklistSection, key: String) -> some View {
        let named = checklist.sections.compactMap(\.title)
        return HStack(spacing: 8) {
            Button { toggleFold(key); listFocused = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: folded.contains(key) ? "chevron.right" : "chevron.down")
                        .font(.system(size: 9, weight: .semibold)).foregroundStyle(model.theme.subtitleText).frame(width: 10)
                    Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(model.theme.strongText).lineLimit(1)
                    Text("\(section.done)/\(section.total)").font(.system(size: 11, weight: .medium)).foregroundStyle(model.theme.subtitleText)
                    if folded.contains(key), let new = marks?.newPerSection[key], new > 0 { ChecklistMarkChip(text: "\(new) new", new: true) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !readOnly {
                ChecklistMenuButton(entries: [
                    ChecklistMenuEntry(title: "Rename section") { start(.section(title)) },
                    ChecklistMenuEntry(title: "Add item") { folded.remove(key); start(.draft(section: title, after: nil)) },
                    ChecklistMenuEntry(title: "Move up", enabled: named.first != title) { run(.moveSection(title, .up)) },
                    ChecklistMenuEntry(title: "Move down", enabled: named.last != title) { run(.moveSection(title, .down)) },
                    ChecklistMenuEntry(title: "Delete section and \(section.total) items…", destructive: true) { confirm = .section(title, items: section.total) },
                ])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4).padding(.top, 10).padding(.bottom, 4)
    }

    private func doneRow(_ count: Int, byClaude: Int, shown: Bool, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Text("✓").font(.system(size: 11, weight: .bold)).foregroundStyle(model.theme.segmentText).frame(width: 15)
                Text("\(count) done  ·  \(shown ? "hide" : "show")").font(.system(size: 13)).foregroundStyle(model.theme.subtitleText)
                if byClaude > 0 { ChecklistMarkChip(text: "\(byClaude) by Claude", new: false) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6).padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func itemRow(_ section: ChecklistSection, index: Int) -> some View {
        let item = section.items[index]
        if editing == .item(section: section.title, index: index) { editRow() } else {
            ChecklistItemRow(item: item, current: cursor == item.line && listFocused, readOnly: readOnly,
                             mark: marks?.newItems[ItemKey(section: section.title, text: item.text)],
                             menu: readOnly ? [] : itemMenu(section, index),
                             onTick: { tick(item.line) },
                             onSelect: { cursor = item.line; listFocused = true },
                             onRename: { cursor = item.line; start(.item(section: section.title, index: index)) })
        }
        if editing == .draft(section: section.title, after: index) { editRow() }
    }

    private func itemMenu(_ section: ChecklistSection, _ index: Int) -> [ChecklistMenuEntry] {
        [
            ChecklistMenuEntry(title: "Rename") { start(.item(section: section.title, index: index)) },
            ChecklistMenuEntry(title: "Add item") { start(.draft(section: section.title, after: index)) },
            ChecklistMenuEntry(title: "Move up", enabled: index > 0) { move(section, index, .up) },
            ChecklistMenuEntry(title: "Move down", enabled: index + 1 < section.items.count) { move(section, index, .down) },
            ChecklistMenuEntry(title: "Delete…", destructive: true) { confirm = .item(section.ref(index)) },
        ]
    }

    /// The inline field for the current `editing`.
    private func editRow() -> some View {
        let isItem: Bool
        switch editing {
        case .item, .draft: isItem = true
        default: isItem = false
        }
        let chip: String?
        if case .draft = editing { chip = ChecklistPaste.sectionName(text) } else { chip = nil }
        return ChecklistEditRow(text: $text, focused: $editFocused, marker: isItem ? .box : (editing == .newSection ? .plus : .none),
                                placeholder: editing == .newSection ? "Section name" : (isItem ? "New item" : "Name"),
                                sectionChip: chip,
                                hint: isItem ? "⏎ next item  ·  Tab into section above" : (editing == .newSection ? "⏎ add section" : "⏎ save  ·  esc cancel"),
                                onSubmit: commit, onCancel: leave, onTab: tab, onDeleteEmpty: deleteEmpty, onPaste: paste)
    }

    // MARK: Editing

    private func start(_ target: Editing) {
        switch target {
        case .item(let title, let index): text = group(title).flatMap { index < $0.items.count ? $0.items[index].text : nil } ?? ""
        case .section(let title): text = title
        case .title: text = checklist.title
        case .draft, .newSection: text = ""
        }
        editing = target
        DispatchQueue.main.async { editFocused = true }
    }

    private func leave() {
        editing = nil
        text = ""
        listFocused = true
    }

    /// ⏎ (or a multi-line paste): writes the field and, for item rows, opens the next empty item below.
    private func commit() {
        guard let target = editing else { return }
        let value = text
        switch target {
        case .draft(let title, let after):
            if let name = ChecklistPaste.sectionName(value) {
                if run(.addSection(title: name, after: title)) != nil { start(.draft(section: name, after: nil)) }
                return
            }
            let lines = ChecklistPaste.lines(value)
            guard !lines.isEmpty else { leave(); return }
            var next: (section: String?, after: Int?) = (title, after)
            if edit({ let r = try Checklist.paste(lines, section: title, after: after, into: $0); next = (r.section, r.after); return r.text }) != nil {
                start(.draft(section: next.section, after: next.after))
            }
        case .item(let title, let index):
            var lines = ChecklistPaste.lines(value)
            guard let section = group(title), index < section.items.count, !lines.isEmpty else { leave(); return }
            var next: (section: String?, after: Int?) = (title, index)
            let ok = edit { file in
                var file = file
                if case .item(let name, _) = lines.first {
                    file = try Checklist.apply(.renameItem(section.ref(index), to: name), to: file)
                    lines.removeFirst()
                }
                let r = try Checklist.paste(lines, section: title, after: index, into: file)
                next = (r.section, r.after)
                return r.text
            }
            if ok != nil { start(.draft(section: next.section, after: next.after)) }
        case .section(let title):
            if run(.renameSection(title, to: value)) != nil { leave() }
        case .newSection:
            if value.contains(where: \.isNewline) {
                let lines = ChecklistPaste.lines(value)
                guard !lines.isEmpty else { leave(); return }
                let last = checklist.sections.last?.title
                var next: (section: String?, after: Int?) = (last, nil)
                if edit({ let r = try Checklist.paste(lines, section: last, after: nil, into: $0); next = (r.section, r.after); return r.text }) != nil {
                    start(.draft(section: next.section, after: next.after))
                }
                return
            }
            let name = ChecklistPaste.sectionName(value) ?? value.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { leave(); return }
            if run(.addSection(title: name, after: nil)) != nil { start(.draft(section: name, after: nil)) }
        case .title:
            if run(.renameTitle(value)) != nil { leave() }
        }
    }

    /// Tab / ⇧Tab in the field: an empty row moves to the group above / below; an item is saved and moved there.
    private func tab(_ back: Bool) {
        switch editing {
        case .draft(let title, _):
            let groups = checklist.sections.map(\.title)
            guard let at = groups.firstIndex(where: { $0 == title }) else { return }
            let to = back ? at + 1 : at - 1
            if groups.indices.contains(to) { editing = .draft(section: groups[to], after: nil) }
        case .item(let title, let index):
            guard let section = group(title), index < section.items.count else { return }
            let name = text
            let before = checklist.sections.map(\.title)
            let updated = edit {
                let renamed = try Checklist.apply(.renameItem(section.ref(index), to: name), to: $0)
                guard let moved = Checklist.parse(renamed, fileStem: "").sections.first(where: { $0.title == title }) else { return renamed }
                return try Checklist.apply(.moveItem(moved.ref(index), back ? .outToNext : .intoAbove), to: renamed)
            }
            if let updated { leave(); follow(from: title, back ? .outToNext : .intoAbove, before: before, in: updated) }
        default: break
        }
    }

    /// ⌫ in an empty field: deletes an item whose stored text is empty; otherwise leaves the row (a renamed item keeps its old text).
    private func deleteEmpty() {
        if case .item(let title, let index) = editing, let section = group(title), index < section.items.count,
           section.items[index].text.trimmingCharacters(in: .whitespaces).isEmpty {
            if run(.deleteItem(section.ref(index))) != nil { leave() }
        } else {
            leave()
        }
    }

    /// A paste into the field: multi-line text is written as items and sections at once; one line is ordinary typing.
    private func paste(_ pasted: String) -> Bool {
        guard pasted.contains(where: \.isNewline) else { return false }
        switch editing {
        case .item, .draft, .newSection:
            text += pasted
            commit()
            if editing != nil, text.contains(where: \.isNewline) { text = text.components(separatedBy: .newlines).joined(separator: " ") }
            return true
        default: return false
        }
    }

    private func perform(_ target: Confirm) {
        switch target {
        case .item(let ref): run(.deleteItem(ref))
        case .section(let title, _): run(.deleteSection(title))
        case .checklist:
            model.delete(entry.url)
            if !FileManager.default.fileExists(atPath: entry.url.path) { model.checklists.remove(entry.relPath) }
        }
    }

    private var confirmTitle: String {
        switch confirm {
        case .item(let ref): return "Delete “\(ref.item)”?"
        case .section(let title, let items): return "Delete section “\(title)” and \(items) \(items == 1 ? "item" : "items")?"
        case .checklist: return "Move \(entry.url.lastPathComponent) to Trash?" + (readOnly ? " Unsaved changes in the editor will be lost." : "")
        case nil: return ""
        }
    }

    // MARK: Writes

    /// Writes one op; returns the updated checklist.
    @discardableResult private func run(_ op: ChecklistOp) -> Checklist? {
        edit { try Checklist.apply(op, to: $0) }
    }

    @discardableResult private func edit(_ change: (String) throws -> String) -> Checklist? {
        guard !readOnly else { return nil }
        return model.checklists.edit(entry, failed: { model.notice = $0 }, change)
    }

    private func group(_ title: String?) -> ChecklistSection? { checklist.sections.first { $0.title == title } }

    /// The section and index of the item on `line`.
    private func at(_ line: Int?) -> (section: ChecklistSection, index: Int)? {
        guard let line else { return nil }
        for section in checklist.sections {
            if let index = section.items.firstIndex(where: { $0.line == line }) { return (section, index) }
        }
        return nil
    }

    /// Runs a list-only key when nothing is being edited.
    private func listKey(_ action: () -> Bool) -> KeyPress.Result {
        editing == nil && !readOnly && action() ? .handled : .ignored
    }

    private func move(_ section: ChecklistSection, _ index: Int, _ direction: MoveDirection) {
        let before = checklist.sections.map(\.title)
        guard let updated = run(.moveItem(section.ref(index), direction)) else { return }
        if direction == .up || direction == .down {
            cursor = updated.sections.first(where: { $0.title == section.title }).flatMap { s in
                let to = index + (direction == .up ? -1 : 1)
                return s.items.indices.contains(to) ? s.items[to].line : nil
            } ?? cursor
        } else {
            follow(from: section.title, direction, before: before, in: updated)
        }
    }

    /// Puts the cursor on an item that moved into the group above (its last item) or below (its first).
    private func follow(from title: String?, _ direction: MoveDirection, before: [String?], in updated: Checklist) {
        guard let from = before.firstIndex(where: { $0 == title }) else { return }
        let near = from + (direction == .intoAbove ? -1 : 1)
        let groups = updated.sections
        guard before.indices.contains(near), let to = groups.firstIndex(where: { $0.title == before[near] }) else { return }
        cursor = (direction == .intoAbove ? groups[to].items.last : groups[to].items.first)?.line
    }

    private func toggleFold(_ key: String) {
        if folded.contains(key) { folded.remove(key) } else { folded.insert(key) }
        ChecklistsModel.setFolded(folded, vault: model.activeVault?.id, relPath: entry.relPath)
    }

    /// Puts the cursor on the first visible open item when it points at nothing.
    private func seedCursor() {
        let spots = visible.map { checklist.sections[$0.section].items[$0.item] }
        if let cursor, spots.contains(where: { $0.line == cursor }) { return }
        cursor = (spots.first { !$0.checked } ?? spots.first)?.line
    }

    /// Ticks or unticks the item on `line`; false when nothing was sent.
    @discardableResult private func tick(_ line: Int?) -> Bool {
        guard !readOnly, let hit = at(line) else { return false }
        cursor = line
        run(.setChecked(hit.section.ref(hit.index), !hit.section.items[hit.index].checked))
        return true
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
