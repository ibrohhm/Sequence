import Testing
@testable import StudioCore

@Suite struct TextPositionTests {
    @Test func startOfTextIsLineOneColumnOne() {
        #expect(TextPosition.lineAndColumn(in: "abc", utf16Offset: 0) == TextPosition(line: 1, column: 1))
    }

    @Test func countsLinesAndColumnsAfterTheLastNewline() {
        let text = "@startuml\nA -> B\n@enduml"
        #expect(TextPosition.lineAndColumn(in: text, utf16Offset: 13) == TextPosition(line: 2, column: 4))
        #expect(TextPosition.lineAndColumn(in: text, utf16Offset: 17) == TextPosition(line: 3, column: 1))
    }

    // NSTextView selections are UTF-16 offsets; an emoji before the caret must not shift the line.
    @Test func usesUTF16OffsetsLikeNSTextView() {
        #expect(TextPosition.lineAndColumn(in: "😀\nx", utf16Offset: 3) == TextPosition(line: 2, column: 1))
    }

    @Test func clampsOffsetsPastTheEnd() {
        #expect(TextPosition.lineAndColumn(in: "ab\nc", utf16Offset: 99) == TextPosition(line: 2, column: 2))
    }
}
