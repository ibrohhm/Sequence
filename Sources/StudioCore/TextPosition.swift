import Foundation

/// A 1-based line and column in editor text.
public struct TextPosition: Equatable {
    public let line: Int
    public let column: Int

    public init(line: Int, column: Int) {
        self.line = line
        self.column = column
    }

    /// The line and column of a UTF-16 offset, as NSTextView reports selections.
    public static func lineAndColumn(in text: String, utf16Offset: Int) -> TextPosition {
        let units = Array(text.utf16.prefix(max(0, utf16Offset)))
        let newline = UInt16(UInt8(ascii: "\n"))
        let line = units.reduce(1) { $1 == newline ? $0 + 1 : $0 }
        let lineStart = (units.lastIndex(of: newline) ?? -1) + 1
        return TextPosition(line: line, column: units.count - lineStart + 1)
    }
}
