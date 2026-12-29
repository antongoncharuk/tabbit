import AppKit

/// Text rules for the floating pill: it repeats the part of the word already typed (in ink), then the
/// suggestion (in grey), so it reads as one phrase even though it floats away from the caret.
enum SuggestionPill {
    /// The most typed letters repeated in the pill; a longer word keeps its end, nearest the caret.
    static let maxTypedPrefixLength = 24

    /// The letters of the word being typed: everything after the last space or punctuation before the caret,
    /// capped to `maxTypedPrefixLength`. Empty right after a space, a newline or punctuation.
    static func typedPrefix(before textBeforeCaret: String) -> String {
        var letters: [Character] = []
        for character in textBeforeCaret.reversed() {
            guard TypedWordTracker.isWordCharacter(character) else { break }
            letters.append(character)
            if letters.count == maxTypedPrefixLength { break }
        }
        return String(letters.reversed())
    }

    /// The completion as the pill shows it after `typedPrefix`: with no typed letters in front, its leading
    /// spaces are dropped, since nothing precedes it inside the pill.
    static func completionText(_ text: String, typedPrefix: String) -> String {
        guard typedPrefix.isEmpty else { return text }
        return String(text.drop { $0.isWhitespace })
    }

    /// `text` cut at a word boundary with "…" so that `prefix + text` fits in `maxWidth`, so a long pill ends on
    /// whole words ("…go through them…") instead of mid-word. Unchanged when it fits, or when not even its
    /// first word fits (the view's tail truncation then takes over).
    static func fitted(_ text: String, after prefix: String = "", font: NSFont, maxWidth: CGFloat) -> String {
        guard TextMeasurer.width(of: prefix + text, font: font) > maxWidth else { return text }
        var end = text.endIndex
        while let space = text[..<end].lastIndex(where: \.isWhitespace) {
            end = space
            var head = String(text[..<space])
            while head.last?.isWhitespace == true {
                head.removeLast()
            }
            guard head.contains(where: { !$0.isWhitespace }) else { break }
            let candidate = head + "…"
            if TextMeasurer.width(of: prefix + candidate, font: font) <= maxWidth { return candidate }
        }
        return text
    }

    /// The most lines the pill gets: room for a sentence, without covering a paragraph.
    static let maxLines = 3

    struct Wrapped: Equatable {
        /// The suggestion with a line break in place of a space wherever a new line starts.
        var text: String
        /// Width of the widest line, the typed prefix included.
        var width: CGFloat
        var lineCount: Int
    }

    /// `text` broken at spaces into at most `maxLines` lines that fit in `maxWidth`, `prefix` in front of the first
    /// one. What is left for the last line is cut like `fitted`.
    static func wrapped(_ text: String, after prefix: String = "", font: NSFont, maxWidth: CGFloat) -> Wrapped {
        var lines: [String] = []
        var rest = text[...]
        while true {
            let lead = lines.isEmpty ? prefix : ""
            if lines.count == maxLines - 1 || TextMeasurer.width(of: lead + rest, font: font) <= maxWidth { break }
            // The last space that leaves a line that fits, with something on it.
            var end: Substring.Index?
            for index in rest.indices where rest[index].isWhitespace && !(lead + rest[..<index]).allSatisfy(\.isWhitespace) {
                guard TextMeasurer.width(of: lead + rest[..<index], font: font) <= maxWidth else { break }
                end = index
            }
            guard let end else { break }
            lines.append(String(rest[..<end]))
            rest = rest[rest.index(after: end)...]
        }
        lines.append(fitted(String(rest), after: lines.isEmpty ? prefix : "", font: font, maxWidth: maxWidth))
        let widths = lines.enumerated().map { TextMeasurer.width(of: ($0.offset == 0 ? prefix : "") + $0.element, font: font) }
        return Wrapped(text: lines.joined(separator: "\n"), width: widths.max() ?? 0, lineCount: lines.count)
    }

    /// The text before the caret that the pill's text starts under: for a completion the typed prefix, for a
    /// typo fix the misspelled word and whatever follows it (usually one space).
    static func alignedText(before textBeforeCaret: String, typoOriginal: String?) -> String {
        guard let typoOriginal else { return typedPrefix(before: textBeforeCaret) }
        guard !typoOriginal.isEmpty,
              let range = textBeforeCaret.range(of: typoOriginal, options: .backwards)
        else { return "" }
        return String(textBeforeCaret[range.lowerBound...])
    }
}
