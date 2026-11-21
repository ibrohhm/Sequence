import SwiftUI
import StudioCore

/// Caret position of one editor, kept out of `AppModel` so typing does not redraw the whole window.
final class EditorStatus: ObservableObject {
    @Published var position = TextPosition(line: 1, column: 1)
}

/// The code editor with its status bar: render state, caret position and the save hint.
struct EditorPane: View {
    @EnvironmentObject var model: AppModel
    @Binding var text: String
    var highlightsPlantUML = true
    @StateObject private var status = EditorStatus()

    var body: some View {
        VStack(spacing: 0) {
            CodeEditor(text: $text, highlightsPlantUML: highlightsPlantUML, status: status)
            EditorStatusBar(status: status, showsRender: highlightsPlantUML)
        }
    }
}

private struct EditorStatusBar: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var status: EditorStatus
    let showsRender: Bool

    private var renderText: String? {
        guard showsRender else { return nil }
        if model.renderError != nil { return "Render failed" }
        if model.isRendering { return "Rendering…" }
        return model.renderMillis.map { "Rendered in \($0) ms" }
    }

    var body: some View {
        HStack(spacing: 16) {
            if let renderText { Text("●  " + renderText) }
            Text("Ln \(status.position.line), Col \(status.position.column)")
            Text("⌘S to save")
            Spacer(minLength: 0)
        }
        .font(.system(size: 11)).foregroundStyle(model.theme.subtitleText).lineLimit(1)
        .padding(.horizontal, 16).frame(height: 36)
        .background(Color(nsColor: model.theme.editorBackground))
        .overlay(alignment: .top) { Rectangle().fill(model.theme.border).frame(height: 1) }
    }
}
