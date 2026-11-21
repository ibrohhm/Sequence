import SwiftUI

/// Drives a diagram web view from SwiftUI: zoom level and Copy image.
final class DiagramController: ObservableObject {
    weak var view: DiagramWebView?
    @Published var zoom: CGFloat = 1

    func zoom(by factor: CGFloat) {
        guard let view else { return }
        view.pageZoom = min(max(view.pageZoom * factor, 0.2), 4)
        zoom = view.pageZoom
    }

    func copyImage() { view?.copyDiagram() }
}

/// Bottom-right pill on the diagram canvas: zoom out, zoom level, zoom in, Copy image.
struct ZoomPill: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var controller: DiagramController

    var body: some View {
        HStack(spacing: 14) {
            button("−", help: "Zoom out") { controller.zoom(by: 1 / 1.25) }
            Text("\(Int((controller.zoom * 100).rounded()))%").foregroundStyle(model.theme.rowText).monospacedDigit()
            button("+", help: "Zoom in") { controller.zoom(by: 1.25) }
            Button("Copy image") { controller.copyImage() }.buttonStyle(.plain).foregroundStyle(model.theme.rowText)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 12).frame(height: 29)
        .background(RoundedRectangle(cornerRadius: 8).fill(model.theme.pillFill))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(model.theme.outlineStroke))
    }

    private func button(_ label: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(label).foregroundStyle(model.theme.segmentText).frame(width: 12).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(help)
    }
}
