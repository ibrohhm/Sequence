import SwiftUI
import StudioCore

/// The header of the detail panel: file name and folder on the left; find, mode switch and save on the right.
struct PageHeader: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var session: DocumentSession
    @FocusState private var findFocused: Bool
    @State private var findOpen = false

    private var title: String {
        guard model.inPlayground else { return session.url.lastPathComponent }
        return model.playgroundKind == .markdown ? "Markdown Playground" : "PlantUML Playground"
    }

    private var subtitle: String {
        guard !model.inPlayground else { return "Scratch editor, remembered between launches" }
        guard let root = model.rootFolder else { return session.url.deletingLastPathComponent().lastPathComponent }
        let folder = session.url.deletingLastPathComponent().path
        let prefix = root.path + "/"
        let path = folder.hasPrefix(prefix) ? root.lastPathComponent + "/" + String(folder.dropFirst(prefix.count)) : root.lastPathComponent
        let kind = DocumentKind(url: session.url) == .markdown ? "Markdown" : "PlantUML"
        return ([path, kind] + [edited].compactMap { $0 }).joined(separator: "  ·  ")
    }

    private var edited: String? {
        guard let date = (try? session.url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else { return nil }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return "edited " + formatter.localizedString(for: date, relativeTo: Date())
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                        if !model.inPlayground { DirtyDot(session: session) }
                    }
                    HStack(spacing: 4) {
                        Text(subtitle).font(.system(size: 12)).foregroundStyle(model.theme.subtitleText).lineLimit(1)
                        if !model.inPlayground {
                            copyButton(symbol: "doc.on.doc", help: "Copy name", text: session.url.lastPathComponent)
                            copyButton(symbol: "link", help: "Copy path", text: session.url.path)
                        }
                    }
                }
                Spacer(minLength: 12)
                if findOpen { findField } else { ChromeIconButton(symbol: "magnifyingglass", help: "Find in file (⌘F)", size: 28, tip: .aboveTrailing) { openFind() } }
                if model.inPlayground {
                    Button { model.saveCopyOfPlayground() } label: {
                        Text("Save to folder…").font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 14).frame(height: 28)
                            .background(RoundedRectangle(cornerRadius: 8).fill(model.theme.panelBackground))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(model.theme.border))
                    }
                    .buttonStyle(.plain)
                } else {
                    ModeSwitch()
                    ExportMenu(kind: DocumentKind(url: session.url))
                }
            }
            .padding(.horizontal, 24)
            .frame(height: 64)
            Rectangle().fill(model.theme.border).frame(height: 1)
        }
        .onChange(of: model.findQuery) { _, query in model.find(query) }
        .onChange(of: model.findFocusTick) { _, _ in openFind() }
        .onChange(of: findFocused) { _, focused in
            if !focused && model.findQuery.isEmpty { findOpen = false }
        }
    }

    private var findField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(.secondary)
            TextField("Find in file", text: $model.findQuery)
                .textFieldStyle(.plain).font(.system(size: 13))
                .focused($findFocused)
                .onSubmit { model.find(model.findQuery, advance: true); findFocused = true }
                .onExitCommand { model.findQuery = ""; findFocused = false; findOpen = false }
        }
        .padding(.horizontal, 10)
        .frame(width: 200, height: 28)
        .onAppear { findFocused = true }
        .background(RoundedRectangle(cornerRadius: 8).fill(model.theme.panelBackground))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(model.theme.border))
    }

    private func openFind() {
        findOpen = true
        findFocused = true
    }

    private func copyButton(symbol: String, help: String, text: String) -> some View {
        ChromeIconButton(symbol: symbol, help: help, size: 18, glyph: 11, tip: .aboveTrailing) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }
}

private struct DirtyDot: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var session: DocumentSession

    var body: some View {
        if session.isDirty { Circle().fill(model.theme.accent).frame(width: 7, height: 7) }
    }
}

/// Read / Split / Edit segmented control.
private struct ModeSwitch: View {
    @EnvironmentObject var model: AppModel

    private let modes: [(mode: ViewMode, label: String)] = [(.view, "Read"), (.editPreview, "Split"), (.edit, "Edit")]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(modes, id: \.label) { item in
                let selected = model.mode == item.mode
                Button { model.mode = item.mode } label: {
                    Text(item.label).font(.system(size: 12, weight: .medium))
                        .foregroundStyle(selected ? model.theme.segmentTextSelected : model.theme.segmentText)
                        .padding(.horizontal, 12).frame(height: 25)
                        .background(RoundedRectangle(cornerRadius: 6).fill(selected ? model.theme.segmentSelected : Color.clear)
                            .shadow(color: selected ? model.theme.segmentShadow : .clear, radius: 1, y: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 8).fill(model.theme.tabTrack))
    }
}

/// Outlined Export button: SVG/PNG for diagrams, PDF for markdown.
private struct ExportMenu: View {
    @EnvironmentObject var model: AppModel
    let kind: DocumentKind

    var body: some View {
        Menu {
            if kind == .markdown {
                Button("Export PDF…") { model.exportPDF() }
            } else {
                Button("Export SVG…") { model.exportSVG() }
                Button("Export PNG…") { model.exportPNG() }
            }
        } label: {
            Text("Export").font(.system(size: 12, weight: .medium)).foregroundStyle(model.theme.outlineText)
                .padding(.horizontal, 14).frame(height: 31)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(model.theme.outlineStroke))
                .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }
}
