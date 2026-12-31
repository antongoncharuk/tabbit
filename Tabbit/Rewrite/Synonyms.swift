import Foundation

/// A word the user selected, with the sentence it stands in.
struct SynonymRequest: Equatable {
    var word: String
    var sentence: String
}

/// The prompt for synonyms and the reading of the answer.
enum Synonyms {
    static let maxTokens = 48
    private static let maxWords = 3
    private static let maxLength = 40
    private static let maxSentenceLength = 300

    /// For a model that only continues text: it goes on with the list for the last sentence. One example per language
    /// Tabbit knows, so the answer stays in the language of the sentence.
    static let examples = [
        ("The food was good and the staff were friendly.", "good", "great, tasty, excellent, delicious, lovely"),
        ("Das ist ein wichtiger Punkt für unser Team.", "wichtiger", "zentraler, wesentlicher, entscheidender, bedeutender, relevanter"),
        ("She quickly finished the report.", "quickly", "rapidly, swiftly, promptly, speedily, hastily"),
        ("Merci pour ton aide, c'était très utile.", "utile", "précieux, pratique, bénéfique, profitable, efficace"),
        ("Dobbiamo iniziare il progetto domani.", "iniziare", "cominciare, avviare, lanciare, intraprendere, aprire"),
        ("Fue un viaje bonito con mis amigos.", "bonito", "hermoso, lindo, precioso, agradable, encantador"),
    ].map { question(SynonymRequest(word: $0.1, sentence: $0.0)) + " \($0.2)\n\n" }.joined()

    static let system = """
    You are a thesaurus. For a word in a sentence, reply with up to 5 words that can take its place in that sentence: \
    same language, same grammatical form, same meaning. Reply with the words only, separated by commas.
    """

    static func question(_ request: SynonymRequest) -> String {
        "Sentence: \(request.sentence)\nWord: \(request.word)\nSynonyms that fit the sentence:"
    }

    /// The request for a selection, or nil when it is not a word or a short phrase (at most three words).
    static func request(selection: String, before: String, after: String) -> SynonymRequest? {
        let word = selection.trimmingCharacters(in: .whitespaces)
        guard word.filter(\.isLetter).count >= 3, word.count <= maxLength,
              word.split(separator: " ").count <= maxWords,
              word.allSatisfy({ $0.isLetter || $0 == " " || $0 == "-" || $0 == "'" || $0 == "’" }),
              // Part of a word, an acronym or a link: nothing to swap.
              selection.first?.isLetter != true || before.last?.isLetter != true && before.last?.isNumber != true,
              selection.last?.isLetter != true || after.first?.isLetter != true && after.first?.isNumber != true,
              word != word.uppercased() else { return nil }
        let start = before.suffix(maxSentenceLength / 2).split(omittingEmptySubsequences: false, whereSeparator: endsSentence).last ?? ""
        let end = after.prefix(maxSentenceLength / 2).split(omittingEmptySubsequences: false, whereSeparator: endsSentence).first ?? ""
        let sentence = (start + selection + end).trimmingCharacters(in: .whitespaces) + "."
        return SynonymRequest(word: word, sentence: sentence)
    }

    /// The words of the answer's first line that can take the word's place, in order.
    static func parse(_ answer: String, for word: String, swissSpelling: Bool) -> [String] {
        let line = answer.split(whereSeparator: \.isNewline).first ?? ""
        var seen: Set<String> = [word.lowercased()]
        var words: [String] = []
        for part in line.split(whereSeparator: { ",;".contains($0) }) {
            var synonym = part.trimmingCharacters(in: CharacterSet.letters.inverted)
            if swissSpelling { synonym = SwissSpelling.applied(to: synonym) }
            guard synonym.count >= 2, synonym.count <= maxLength, synonym.split(separator: " ").count <= maxWords,
                  seen.insert(synonym.lowercased()).inserted else { continue }
            words.append(TypoDetector.matchingCase(of: word, applied: synonym))
            if words.count == WordChoiceSearch.maxWords { break }
        }
        return words
    }

    private static func endsSentence(_ character: Character) -> Bool {
        character.isNewline || CaretPosition.sentenceEnders.contains(character)
    }
}
