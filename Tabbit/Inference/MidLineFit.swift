import Foundation

/// Text put in the middle of a line has to lead into what already follows. The model writes left to right, so the
/// question it can answer is: does the text after the caret become likelier with the suggestion in front of it?
enum MidLineFit {
    /// How many tokens of the text after the caret are looked at: the first few show whether the seam fits.
    static let tokens = 4

    /// "Harder than expected.| I have a good feeling" fits, "harder than expected.| but I have a good feeling" does not: a
    /// sentence end needs a new sentence after it.
    static func endsSentenceTooEarly(_ inserted: String, before after: String) -> Bool {
        guard let last = inserted.last, CaretPosition.sentenceEnders.contains(last) else { return false }
        return after.first { !$0.isWhitespace }?.isLowercase == true
    }

    /// Where the text is split for the question. A space at the seam opens the text after it, as in the model's own tokens.
    static func texts(before: String, inserted: String, after: String) -> (head: String, tail: String) {
        var head = Substring(before + inserted)
        let line = after.prefix { !$0.isNewline }.prefix(60)
        let word = line.drop(while: \.isWhitespace)
        let startsWithWord = word.first.map { $0.isLetter || $0.isNumber } ?? false
        let hasSpace = line.first?.isWhitespace == true || head.last == " " || (!inserted.isEmpty && startsWithWord)
        while head.last == " " { head.removeLast() }
        return (String(head), (hasSpace ? " " : "") + word)
    }
}
