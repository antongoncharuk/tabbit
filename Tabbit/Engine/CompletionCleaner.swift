/// Fits a suggestion onto the caret: the caret-side work that the backend cannot know about.
///
/// What the model says is cut by the backend's `ContinuationFilter` (line breaks, word and length limits, confidence,
/// content). This only avoids a double space after a typed space, drops a suggestion the text after the caret already
/// starts with, and caps learned phrases (which do not come through a filter) at the word limit.
enum CompletionCleaner {
    struct Cleaned: Equatable {
        var text: String
        /// True when the text reached the word limit, so nothing more will be shown.
        var isFinal: Bool
    }

    /// `maxWords`: cap for text that did not come through a `ContinuationFilter` (learned phrases); nil for model output.
    static func clean(_ raw: String, prefix: String, suffix: String, maxWords: Int? = nil) -> Cleaned? {
        guard !hidesCharacters(raw) else { return nil }
        var text = collapsingSpaces(raw.replacingOccurrences(of: "\r", with: ""))
        if prefix.last.map(\.isWhitespace) ?? true {
            text = String(text.drop(while: \.isWhitespace))
        }

        var isFinal = false
        if let maxWords {
            var kept = ""
            var rest = Substring(text)
            var words = 0
            while true {
                let chunk = WordChunker.nextChunk(of: rest)
                guard chunk.contains(where: { !$0.isWhitespace }) else { break }
                if words == max(1, maxWords) {
                    isFinal = true
                    break
                }
                kept += chunk
                words += 1
                rest = rest[chunk.endIndex...]
            }
            text = kept
        } else {
            while text.last == " " { text.removeLast() }
        }

        let visible = text.drop(while: \.isWhitespace)
        guard !visible.isEmpty else { return nil }
        let upcoming = suffix.drop(while: \.isWhitespace)
        if !upcoming.isEmpty, upcoming.hasPrefix(visible) { return nil }
        return Cleaned(text: text, isFinal: isFinal)
    }

    /// True for text that would put something in the field the user can not see: characters without a shape, or ones that
    /// show the text in another order than it is stored. A web page can talk a model into writing them. The joiners in
    /// emoji and in Persian or Hindi words, and the direction marks of Arabic and Hebrew, are normal writing.
    static func hidesCharacters(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x202A...0x202E, 0x2066...0x2069: return true // reorder the text
            case 0x200B, 0x2060...0x2064, 0xFEFF, 0x180E: return true // no width
            case 0xE0000...0xE007F: return !text.unicodeScalars.contains("\u{1F3F4}") // tags, fine in a flag
            case 0x00...0x08, 0x0B, 0x0C, 0x0E...0x1F, 0x7F...0x9F: return true // control characters
            default: return false
            }
        }
    }

    private static func collapsingSpaces(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        var previousWasSpace = false
        for character in text {
            let isSpace = character == " " || character == "\t" || character == "\u{00A0}"
            if isSpace {
                if !previousWasSpace { result.append(" ") }
            } else {
                result.append(character)
            }
            previousWasSpace = isSpace
        }
        return result
    }
}
