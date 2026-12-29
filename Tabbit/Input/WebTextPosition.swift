import Foundation

/// Where the selection of a web editor is in the editor's text.
///
/// Chromium counts a rich editor's text in two ways. `AXValue` has a line break between two paragraphs, but
/// `AXSelectedTextRange` and `AXStringForRange` leave it out. So with every paragraph the reported caret falls one
/// character further behind: after 20 paragraphs, "I was wondering if you|" reads as "…I|". Plain text areas and
/// line breaks typed with Shift-Return are counted the same way in both.
///
/// The text up to the selection's end, as the app gives it for its own range, tells where the selection really is: it is
/// the value without some of its line breaks.
enum WebTextPosition {
    /// The place of `selection` in `value`, or nil when `text` is not `value` with line breaks left out.
    ///
    /// - Parameters:
    ///   - text: The app's text for `0..<selection.upperBound`, in its own count.
    ///   - selection: The range the app reports.
    static func selection(_ selection: Range<Int>, of text: String, in value: String) -> Range<Int>? {
        let text = Array(text.utf16), value = Array(value.utf16)
        guard text.count == selection.upperBound else { return nil }
        var position = 0
        var start: Int?
        for (index, unit) in text.enumerated() {
            while position < value.count, value[position] != unit, isBreak(value[position]) { position += 1 }
            guard position < value.count, value[position] == unit else { return nil }
            // Selected text starts at its first character, not at the line breaks left out before it.
            if index == selection.lowerBound { start = position }
            position += 1
        }
        return (start ?? position)..<position
    }

    /// True when the app's range fits both the end of a line and the start of the next one: a line break that may have
    /// been left out follows the caret.
    static func mayBeOnNextLine(_ caret: Int, in value: String) -> Bool {
        let value = value as NSString
        guard caret > 0, caret < value.length else { return false }
        return isBreak(value.character(at: caret)) && !isBreak(value.character(at: caret - 1))
    }

    private static func isBreak(_ unit: UInt16) -> Bool { unit == 0x0A || unit == 0x0D }
}
