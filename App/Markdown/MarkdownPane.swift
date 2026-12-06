import SwiftUI
import StudioCore

struct MarkdownPane: View {
    @EnvironmentObject var model: AppModel
    let url: URL
    @AppStorage(MarkdownView.outlineKey) private var outline = true

    var body: some View {
        VStack(spacing: 0) {
            if let info = model.slackNoteInfo, info.url == url { SlackNoteBar(info: info) }
            MarkdownView(preview: model.markdownPreview, baseDirectory: url.deletingLastPathComponent(), theme: model.theme, outline: outline, finds: model.findRequests)
        }
    }
}

struct MarkdownEditPreview: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var session: DocumentSession

    var body: some View {
        HSplitView {
            EditorPane(text: $session.text, highlightsPlantUML: false).frame(minWidth: 280)
            MarkdownPane(url: session.url).frame(minWidth: 280)
        }
        .onChange(of: session.text) { _, _ in model.scheduleRender(debounce: true) }
    }
}
