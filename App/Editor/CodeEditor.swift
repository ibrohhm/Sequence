import SwiftUI
import AppKit
import Combine
import StudioCore

struct CodeEditor: NSViewRepresentable {
    @EnvironmentObject var model: AppModel
    @Binding var text: String
    var highlightsPlantUML = true
    var status: EditorStatus?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let textView = scroll.documentView as! NSTextView
        textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.allowsUndo = true
        textView.delegate = context.coordinator
        context.coordinator.listen(to: textView, finds: model.findRequests, formats: model.formatRequests)
        textView.string = text
        applyTheme(to: scroll, textView)
        Coordinator.highlight(textView, enabled: highlightsPlantUML, theme: model.theme)
        scroll.verticalRulerView = LineNumberRuler(textView: textView, color: model.theme.gutterText)
        scroll.hasVerticalRuler = true
        scroll.rulersVisible = true
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let textView = scroll.documentView as! NSTextView
        context.coordinator.parent = self
        let themeChanged = context.coordinator.theme != model.theme
        context.coordinator.theme = model.theme
        if themeChanged { applyTheme(to: scroll, textView) }
        let textChanged = textView.string != text
        if textChanged { textView.string = text }
        if textChanged || themeChanged { Coordinator.highlight(textView, enabled: highlightsPlantUML, theme: model.theme) }
    }

    private func applyTheme(to scroll: NSScrollView, _ textView: NSTextView) {
        let theme = model.theme
        scroll.backgroundColor = theme.editorBackground
        textView.backgroundColor = theme.editorBackground
        textView.textColor = theme.editorText
        textView.insertionPointColor = theme.caret
        (scroll.verticalRulerView as? LineNumberRuler)?.textColor = theme.gutterText
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CodeEditor
        var theme: Theme = .light
        private var finds: AnyCancellable?
        private var formats: AnyCancellable?
        init(_ parent: CodeEditor) { self.parent = parent }

        func listen(to textView: NSTextView, finds requests: PassthroughSubject<FindRequest, Never>, formats formatRequests: PassthroughSubject<MarkdownFormat, Never>) {
            formats = formatRequests.sink { [weak self, weak textView] format in
                guard let self, let textView, !self.parent.highlightsPlantUML else { return }
                let edit = MarkdownFormatter.toggle(format, in: textView.string, selection: textView.selectedRange())
                guard textView.shouldChangeText(in: edit.range, replacementString: edit.replacement) else { return }
                textView.replaceCharacters(in: edit.range, with: edit.replacement)
                textView.didChangeText()
                textView.setSelectedRange(edit.selection)
            }
            finds = requests.sink { [weak textView] request in
                guard let textView else { return }
                let selection = textView.selectedRange()
                let from = request.backwards ? selection.location : selection.location + (request.advance ? selection.length : 0)
                guard let range = TextSearch.nextRange(of: request.query, in: textView.string, from: from, backwards: request.backwards) else { return }
                textView.setSelectedRange(range)
                textView.scrollRangeToVisible(range)
                textView.showFindIndicator(for: range)
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
            Self.highlight(textView, enabled: parent.highlightsPlantUML, theme: parent.model.theme)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView, let status = parent.status else { return }
            status.position = TextPosition.lineAndColumn(in: textView.string, utf16Offset: textView.selectedRange().location)
        }

        static func highlight(_ textView: NSTextView, enabled: Bool, theme: Theme) {
            guard enabled else { return }
            guard let storage = textView.textStorage else { return }
            let full = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.setAttributes([.font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular), .foregroundColor: theme.editorText], range: full)
            let rules: [(String, NSColor)] = [
                ("^\\s*@(start|end)\\w*.*$", theme.directive),
                ("^\\s*'.*$", theme.comment),
                ("[<>o]?[-.]+[>\\\\/]+|<[-.]+", theme.arrow),
            ]
            for (pattern, color) in rules {
                guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { continue }
                for match in regex.matches(in: storage.string, range: full) {
                    storage.addAttribute(.foregroundColor, value: color, range: match.range)
                }
            }
            storage.endEditing()
        }
    }
}

final class LineNumberRuler: NSRulerView {
    private weak var textView: NSTextView?
    var textColor: NSColor { didSet { needsDisplay = true } }

    init(textView: NSTextView, color: NSColor) {
        self.textView = textView
        self.textColor = color
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 40
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: NSText.didChangeNotification, object: textView)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: NSView.boundsDidChangeNotification, object: textView.enclosingScrollView?.contentView)
        textView.enclosingScrollView?.contentView.postsBoundsChangedNotifications = true
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func refresh() { needsDisplay = true }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView, let layout = textView.layoutManager, let container = textView.textContainer else { return }
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular), .foregroundColor: textColor]
        let visible = layout.glyphRange(forBoundingRect: textView.visibleRect, in: container)
        let string = textView.string as NSString
        var line = string.substring(to: layout.characterIndexForGlyph(at: visible.location)).components(separatedBy: "\n").count
        var index = visible.location
        while index < NSMaxRange(visible) {
            let charIndex = layout.characterIndexForGlyph(at: index)
            let lineRange = string.lineRange(for: NSRange(location: charIndex, length: 0))
            let glyphRange = layout.glyphRange(forCharacterRange: lineRange, actualCharacterRange: nil)
            let rect = layout.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
            let y = rect.minY + textView.textContainerOrigin.y - textView.visibleRect.minY
            let label = "\(line)" as NSString
            let size = label.size(withAttributes: attrs)
            label.draw(at: NSPoint(x: ruleThickness - size.width - 6, y: y), withAttributes: attrs)
            index = NSMaxRange(glyphRange)
            line += 1
        }
    }
}
