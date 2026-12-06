import SwiftUI
import StudioCore

/// One entry of a checklist ⋯ menu.
struct ChecklistMenuEntry {
    var title: String
    var enabled = true
    var destructive = false
    let action: () -> Void
}

/// A ⋯ button that opens a small menu styled like the page (destructive entries in the Blocked red).
struct ChecklistMenuButton: View {
    @EnvironmentObject var model: AppModel
    let entries: [ChecklistMenuEntry]
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).foregroundStyle(model.theme.subtitleText)
                .frame(width: 22, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                    MenuRow(entry: entry) { open = false; entry.action() }
                }
            }
            .padding(5)
            .frame(minWidth: 190)
            .background(model.theme.cardBackground)
        }
    }

    private struct MenuRow: View {
        @EnvironmentObject var model: AppModel
        let entry: ChecklistMenuEntry
        let run: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: run) {
                Text(entry.title).font(.system(size: 13))
                    .foregroundStyle(entry.destructive ? model.theme.statusColors("Blocked").text : (entry.enabled ? model.theme.strongText : model.theme.subtitleText))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 5).fill(hovering && entry.enabled ? model.theme.hoverRow : Color.clear))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!entry.enabled)
            .onHover { hovering = $0 }
        }
    }
}

/// A small label for Claude's changes: orange for "new" marks, neutral for counts.
struct ChecklistMarkChip: View {
    @EnvironmentObject var model: AppModel
    let text: String
    let new: Bool

    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium))
            .foregroundStyle(new ? model.theme.accent : model.theme.chipText)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Capsule().fill(new ? model.theme.attentionFill : model.theme.chipFill))
    }
}

/// One item: a checkbox that ticks on click, then the text; checked items are struck through and muted. Double-click renames.
struct ChecklistItemRow: View {
    @EnvironmentObject var model: AppModel
    let item: ChecklistItem
    let current: Bool
    let readOnly: Bool
    /// When Claude added or un-checked this item since the checklist was last seen.
    var mark: Date?
    let menu: [ChecklistMenuEntry]
    let onTick: () -> Void
    let onSelect: () -> Void
    let onRename: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Button(action: onTick) { ChecklistBox(checked: item.checked, dimmed: readOnly) }
                .buttonStyle(.plain)
                .disabled(readOnly)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
            Text(item.text).font(.system(size: 13))
                .foregroundStyle(item.checked ? model.theme.subtitleText : model.theme.strongText)
                .strikethrough(item.checked, color: model.theme.subtitleText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let mark { ChecklistMarkChip(text: ChecklistMarks.newChip(mark, now: Date()), new: true) }
            if !menu.isEmpty { ChecklistMenuButton(entries: menu).opacity(hovering || current ? 1 : 0) }
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(current ? model.theme.selectedRow : (hovering ? model.theme.hoverRow : Color.clear)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { if !readOnly { onRename() } }
        .onTapGesture(perform: onSelect)
        .padding(.leading, CGFloat(item.depth) * 25)
    }
}

/// The checkbox square; filled with a check mark when ticked.
struct ChecklistBox: View {
    @EnvironmentObject var model: AppModel
    let checked: Bool
    var dimmed = false

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .strokeBorder(checked ? Color.clear : model.theme.iconMuted, lineWidth: 1.5)
            .background(RoundedRectangle(cornerRadius: 4).fill(checked ? model.theme.subtitleText : Color.clear))
            .overlay {
                if checked {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(model.theme.columnBackground)
                }
            }
            .frame(width: 15, height: 15)
            .opacity(dimmed ? 0.5 : 1)
            .contentShape(Rectangle())
    }
}

/// An outlined inline text field for adding or renaming; keys are passed back to the detail.
struct ChecklistEditRow: View {
    @EnvironmentObject var model: AppModel
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    enum Marker { case box, plus, none }
    /// What goes in front: a checkbox (item rows), a `+` (add section) or nothing (renames).
    let marker: Marker
    let placeholder: String
    /// Section name the row would add (`# name` typed at the start), shown as a chip.
    let sectionChip: String?
    let hint: String
    let onSubmit: () -> Void
    let onCancel: () -> Void
    let onTab: (_ back: Bool) -> Void
    let onDeleteEmpty: () -> Void
    /// Gets ⌘V text first; returns true when it took the paste (multi-line), false to paste normally.
    let onPaste: (String) -> Bool
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 10) {
            switch marker {
            case .box: ChecklistBox(checked: false)
            case .plus: Text("+").font(.system(size: 13)).foregroundStyle(model.theme.subtitleText).frame(width: 15)
            case .none: EmptyView()
            }
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(model.theme.segmentTextSelected)
                .focused(focused)
                .onSubmit(onSubmit)
                .onExitCommand(perform: onCancel)
                .onKeyPress(keys: [.tab, KeyEquivalent("\u{19}")]) { press in
                    onTab(press.modifiers.contains(.shift) || press.key == KeyEquivalent("\u{19}"))
                    return .handled
                }
                .onKeyPress(.delete) {
                    guard text.isEmpty else { return .ignored }
                    onDeleteEmpty()
                    return .handled
                }
            if let sectionChip {
                Text("Will add section “\(sectionChip)”").font(.system(size: 11, weight: .medium)).foregroundStyle(model.theme.chipText)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4).fill(model.theme.chipFill))
                    .lineLimit(1)
            }
            Text(sectionChip == nil ? hint : "⏎ add section").font(.system(size: 11)).foregroundStyle(model.theme.subtitleText).lineLimit(1)
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).strokeBorder(model.theme.outlineStroke, lineWidth: 1))
        .onAppear {
            // The field editor would flatten or keep newlines unpredictably, so ⌘V is read from the pasteboard before it gets there.
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard focused.wrappedValue, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                      event.charactersIgnoringModifiers == "v", let pasted = NSPasteboard.general.string(forType: .string),
                      onPaste(pasted) else { return event }
                return nil
            }
        }
        .onDisappear {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}

/// A faint "+ Add item" / "+ Add section" row (`title` without the plus) that starts an edit row on click.
struct ChecklistAddRow: View {
    @EnvironmentObject var model: AppModel
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text("+").font(.system(size: 12)).frame(width: 15)
                Text(title).font(.system(size: 12))
                Spacer(minLength: 0)
            }
            .foregroundStyle(hovering ? model.theme.segmentText : model.theme.subtitleText)
            .padding(.horizontal, 6).padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
