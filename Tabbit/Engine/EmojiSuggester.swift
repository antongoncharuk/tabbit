import Foundation

/// Offers a fitting emoji right after a finished sentence ("Happy birthday!" → 🎂), a spot where the model is never
/// asked. A fixed list, no model: a wrong emoji is worse than none, and the list says nothing where it is not sure.
enum EmojiSuggester {
    /// - Parameter style: the app's writing style. Professional gets none. Without a style (documents, code), only a
    ///   sentence with "!" gets one, unless the text already has emoji.
    /// - Returns: what goes in at the caret, with the space before it.
    static func suggestion(prefix: String, suffix: String, style: WritingStyle) -> String? {
        guard style != .professional, let mark = prefix.last, mark != "?", CaretPosition.sentenceEnders.contains(mark),
              suffix.prefix(while: { !$0.isNewline }).allSatisfy(\.isWhitespace) else { return nil }
        if style == .automatic, mark != "!", !hasEmoji(prefix.suffix(600)) { return nil }
        let sentence = lastSentence(of: prefix)
        guard !hasEmoji(sentence) else { return nil }
        return emoji(for: sentence).map { " " + $0 }
    }

    /// A longer sentence is seldom about its one happy word.
    private static let maxWords = 12

    /// The emoji of the last phrase of the list in the sentence, the longest one where two end at the same word.
    static func emoji(for sentence: Substring) -> String? {
        let words = sentence.lowercased().split { !$0.isLetter && $0 != "'" && $0 != "’" }
            .map { $0.replacingOccurrences(of: "’", with: "'") }
        guard (1...maxWords).contains(words.count), words.allSatisfy({ !negations.contains($0) }) else { return nil }
        for end in words.indices.reversed() {
            for start in max(0, end - longestPhrase + 1)...end {
                if let emoji = phrases[words[start...end].joined(separator: " ")] { return emoji }
            }
        }
        return nil
    }

    private static func lastSentence(of prefix: String) -> Substring {
        let window = prefix.suffix(160)
        let body = window[..<(window.lastIndex { !CaretPosition.sentenceEnders.contains($0) } ?? window.startIndex)]
        let start = body.lastIndex { CaretPosition.sentenceEnders.contains($0) || $0.isNewline }
        return window[(start.map(window.index(after:)) ?? window.startIndex)...]
    }

    private static func hasEmoji(_ text: Substring) -> Bool {
        text.unicodeScalars.contains(where: SuggestionGuard.isEmoji)
    }

    /// "not happy", "kein Glück": the opposite of what the list would say.
    private static let negations: Set<String> = [
        "not", "no", "never", "don't", "didn't", "isn't", "wasn't", "can't", "won't", "without",
        "nicht", "kein", "keine", "keinen", "nie", "ohne", "leider",
        "pas", "jamais", "sans", "non", "senza", "mai", "nunca", "sin",
    ]

    private static let longestPhrase = phrases.keys.map { $0.split(separator: " ").count }.max() ?? 1

    private static let phrases: [String: String] = {
        let groups: [(String, [String])] = [
            ("🎂", ["happy birthday", "alles gute zum geburtstag", "joyeux anniversaire", "buon compleanno", "feliz cumpleaños"]),
            ("🎉", ["congratulations", "congrats", "gratuliere", "herzlichen glückwunsch", "gratulation", "félicitations",
                    "congratulazioni", "auguri", "felicidades", "we did it", "let's celebrate", "geschafft"]),
            ("🥳", ["happy new year", "frohes neues jahr", "guten rutsch", "bonne année", "buon anno", "feliz año nuevo"]),
            ("🎄", ["merry christmas", "frohe weihnachten", "joyeux noël", "buon natale", "feliz navidad"]),
            ("🙏", ["thank you", "thanks", "thank you so much", "danke", "vielen dank", "merci", "grazie", "gracias"]),
            ("🍀", ["good luck", "fingers crossed", "viel glück", "viel erfolg", "bonne chance", "buona fortuna", "in bocca al lupo",
                    "buena suerte"]),
            ("❤️", ["love you", "i love you", "miss you", "ich liebe dich", "hab dich lieb", "je t'aime", "ti amo", "te amo",
                    "te quiero"]),
            ("😂", ["haha", "hahaha", "hahahaha", "lol", "so funny", "hilarious", "jajaja", "mdr"]),
            ("😅", ["oops", "my bad", "hoppla"]),
            ("👍", ["sounds good", "sounds great", "works for me", "klingt gut", "passt", "passt für mich", "ça marche",
                    "va bene", "suena bien"]),
            ("👋", ["see you", "see you soon", "see you tomorrow", "bis bald", "bis morgen", "bis später", "à bientôt", "à demain",
                    "a presto", "a domani", "hasta luego", "hasta mañana", "nos vemos"]),
            ("😴", ["good night", "sleep well", "gute nacht", "schlaf gut", "bonne nuit", "buona notte", "buonanotte", "buenas noches"]),
            ("☀️", ["good morning", "guten morgen", "buongiorno", "buenos días"]),
            ("🤒", ["get well soon", "gute besserung", "bon rétablissement", "guarisci presto", "que te mejores"]),
            ("🌴", ["enjoy your holiday", "enjoy your vacation", "schöne ferien", "schönen urlaub", "bonnes vacances",
                    "buone vacanze", "felices vacaciones"]),
            ("😋", ["bon appétit", "enjoy your meal", "guten appetit", "en guete", "buon appetito", "buen provecho", "so tasty",
                    "delicious", "so lecker"]),
            ("🍻", ["cheers", "prost"]),
            ("🤞", ["hope so", "i hope so", "hoffentlich", "j'espère", "speriamo", "ojalá"]),
            ("😍", ["so cute", "so beautiful", "so süss", "so süß", "wunderschön", "trop mignon", "bellissimo", "bellissima"]),
            ("🔥", ["amazing", "awesome", "so cool", "incroyable", "fantastico", "increíble"]),
            ("😢", ["so sad", "so traurig", "trop triste", "che triste", "qué triste"]),
        ]
        var phrases: [String: String] = [:]
        for (emoji, list) in groups {
            for phrase in list { phrases[phrase] = emoji }
        }
        return phrases
    }()
}
