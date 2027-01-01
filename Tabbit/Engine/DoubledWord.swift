/// A little word typed twice in a row ("I went to the the "), offered as a typo fix that leaves it once.
///
/// Only words that hardly ever stand twice on purpose. Not on the list, because they do: "that that", "had had",
/// "is is", "you you", "very very", German "die die", "das das", "sie sie", French "nous nous", "vous vous".
enum DoubledWord {
    static func match(_ candidate: TypoCandidate, prefix: String, declined: Set<String>) -> TypoMatch? {
        let word = candidate.word
        guard slips.contains(word.lowercased()), word.dropFirst().allSatisfy(\.isLowercase) else { return nil }
        let before = prefix.dropLast(word.count + candidate.separator.count)
        guard before.last == " " else { return nil }
        let first = before.dropLast().suffix(word.count)
        // "The the" at the start of a sentence, but not "the The".
        guard first == word || (first.lowercased() == word && first.dropFirst().allSatisfy(\.isLowercase)) else { return nil }
        if let glued = before.dropLast(word.count + 1).last, !glued.isWhitespace, !openingMarks.contains(glued) { return nil }
        let doubled = "\(first) \(word)"
        guard !declined.contains(doubled.lowercased()) else { return nil }
        return TypoMatch(fix: TypoFix(original: doubled + candidate.separator, corrected: first + candidate.separator), word: doubled)
    }

    private static let openingMarks: Set<Character> = ["(", "[", "\"", "'", "“", "‘", "„", "«"]

    private static let slips: Set<String> = [
        // English
        "the", "a", "an", "of", "to", "and", "or", "but", "for", "with", "from", "at", "by", "as", "if", "my", "your", "their",
        "our", "we", "they", "this", "these", "be", "been", "have", "has",
        // German
        "und", "oder", "aber", "ein", "eine", "einen", "einem", "einer", "im", "am", "vom", "zum", "zur", "für", "von", "auf",
        "aus", "bei", "ich", "wir", "nicht", "dass", "wenn", "auch", "noch", "mein", "meine",
        // French, Italian, Spanish
        "le", "les", "des", "du", "et", "un", "une", "dans", "pour", "avec", "sur", "il", "di", "che", "per", "con", "una", "del",
        "della", "el", "los", "las", "por", "para",
    ]
}
