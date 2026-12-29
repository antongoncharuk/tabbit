import Foundation

/// What a finished rewrite changed, word by word. Pure logic, unit-tested; `RewriteChangesText` draws it.
///
/// The unchanged and removed segments together are the old text, the unchanged and added ones the new text.
struct RewriteChanges: Equatable {
    let segments: [DiffSegment]
    /// The share of the words of both texts that stayed, 0...1.
    let keptShare: Double

    /// Below this most of the text is new, and the marks are harder to read than the result itself.
    static let minReadableShare = 0.5
    /// The longest comparison, in words of one text times words of the other.
    static let maxTableSize = 6_000_000

    var isEmpty: Bool { segments.allSatisfy { $0.kind == .unchanged } }
    var isMostlyNew: Bool { keptShare < Self.minReadableShare }

    /// nil when the texts are too long to compare. White space around the texts is left out, since replacing the
    /// selection keeps it.
    init?(from old: String, to new: String) {
        let a = Self.tokens(in: old.trimmingCharacters(in: .whitespacesAndNewlines))
        let b = Self.tokens(in: new.trimmingCharacters(in: .whitespacesAndNewlines))
        guard let matches = Self.matches(a.map(\.text), b.map(\.text)) else { return nil }

        let words = a.count(where: \.isWord) + b.count(where: \.isWord)
        let keptWords = matches.count { a[$0.old].isWord }
        keptShare = words == 0 ? 1 : Double(2 * keptWords) / Double(words)
        segments = Self.segments(Self.joined(Self.stretches(a, b, matches: matches)))
    }

    // MARK: Words

    /// A word or a punctuation mark, with the white space before it.
    private struct Token {
        var space: String
        var text: String
        var isWord: Bool
    }

    private static func tokens(in text: String) -> [Token] {
        let characters = Array(text)
        var tokens: [Token] = []
        var space = ""
        var index = 0
        while index < characters.count {
            if characters[index].isWhitespace {
                space.append(characters[index])
                index += 1
                continue
            }
            var end = index + 1
            let isWord = isWordCharacter(characters[index])
            if isWord {
                while end < characters.count {
                    // "hasn't", "follow-up" and "3.5" are one word each.
                    let joinsWord = "'’-.,".contains(characters[end]) && end + 1 < characters.count
                        && isWordCharacter(characters[end + 1])
                        && (!".,".contains(characters[end]) || (characters[end - 1].isNumber && characters[end + 1].isNumber))
                    guard isWordCharacter(characters[end]) || joinsWord else { break }
                    end += 1
                }
            }
            tokens.append(Token(space: space, text: String(characters[index..<end]), isWord: isWord))
            space = ""
            index = end
        }
        return tokens
    }

    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }

    // MARK: Comparing

    /// The longest common subsequence of `a` and `b`, as pairs of positions. nil when the table would be too large.
    private static func matches(_ a: [String], _ b: [String]) -> [(old: Int, new: Int)]? {
        // Most rewrites leave the start and the end alone, which keeps the table small.
        var start = 0
        while start < min(a.count, b.count), a[start] == b[start] { start += 1 }
        var end = 0
        while end < min(a.count, b.count) - start, a[a.count - 1 - end] == b[b.count - 1 - end] { end += 1 }

        // Numbers compare much faster than strings.
        var numbers: [String: Int32] = [:]
        func number(_ text: String) -> Int32 {
            if let known = numbers[text] { return known }
            let next = Int32(numbers.count)
            numbers[text] = next
            return next
        }
        let x = a[start..<(a.count - end)].map(number)
        let y = b[start..<(b.count - end)].map(number)
        guard x.count * y.count <= maxTableSize else { return nil }

        // table[i * width + j] = length of the longest common subsequence of x[i...] and y[j...].
        let width = y.count + 1
        var table = [Int32](repeating: 0, count: (x.count + 1) * width)
        for i in x.indices.reversed() {
            for j in y.indices.reversed() {
                table[i * width + j] = x[i] == y[j]
                    ? table[(i + 1) * width + j + 1] + 1
                    : max(table[(i + 1) * width + j], table[i * width + j + 1])
            }
        }

        var pairs = (0..<start).map { (old: $0, new: $0) }
        var i = 0
        var j = 0
        while i < x.count, j < y.count {
            if x[i] == y[j] {
                pairs.append((old: start + i, new: start + j))
                i += 1
                j += 1
            } else if table[i * width + j + 1] > table[(i + 1) * width + j] {
                j += 1
            } else {
                i += 1
            }
        }
        pairs += (0..<end).reversed().map { (old: a.count - 1 - $0, new: b.count - 1 - $0) }
        return pairs
    }

    // MARK: Stretches

    /// A run of the text that stayed, or one that was replaced. `count` is its length in words and marks.
    private struct Stretch {
        var isChange: Bool
        var old = ""
        var new = ""
        var oldCount = 0
        var newCount = 0

        var count: Int { max(oldCount, newCount) }

        mutating func append(_ other: Stretch) {
            old += other.old
            new += other.new
            oldCount += other.oldCount
            newCount += other.newCount
        }
    }

    private static func stretches(_ a: [Token], _ b: [Token], matches: [(old: Int, new: Int)]) -> [Stretch] {
        var result: [Stretch] = []
        func append(_ stretch: Stretch) {
            guard !stretch.old.isEmpty || !stretch.new.isEmpty else { return }
            if let last = result.last, last.isChange == stretch.isChange {
                result[result.count - 1].append(stretch)
            } else {
                result.append(stretch)
            }
        }
        func appendChange(_ old: ArraySlice<Token>, _ new: ArraySlice<Token>) {
            append(Stretch(isChange: true, old: old.map { $0.space + $0.text }.joined(), new: new.map { $0.space + $0.text }.joined(),
                           oldCount: old.count, newCount: new.count))
        }

        var i = 0
        var j = 0
        for match in matches {
            appendChange(a[i..<match.old], b[j..<match.new])
            let old = a[match.old]
            let new = b[match.new]
            if old.space == new.space {
                append(Stretch(isChange: false, old: old.space + old.text, new: new.space + new.text, oldCount: 1, newCount: 1))
            } else {
                append(Stretch(isChange: true, old: old.space, new: new.space))
                append(Stretch(isChange: false, old: old.text, new: new.text, oldCount: 1, newCount: 1))
            }
            i = match.old + 1
            j = match.new + 1
        }
        appendChange(a[i...], b[j...])
        return result
    }

    /// Joins two changes when less than half as much stayed between them as either one changed, so a rephrased sentence reads as one
    /// change instead of a patchwork around an "a" or a "the". Two fixed typos stay two changes, and so do paragraphs.
    private static func joined(_ stretches: [Stretch]) -> [Stretch] {
        var result: [Stretch] = []
        for stretch in stretches {
            result.append(stretch)
            while result.count >= 3, let last = result.last, last.isChange {
                let kept = result[result.count - 2]
                let before = result[result.count - 3]
                guard kept.count * 2 < min(before.count, last.count), !kept.new.contains(where: \.isNewline) else { break }
                result.removeLast(2)
                result[result.count - 1].append(kept)
                result[result.count - 1].append(last)
            }
        }
        return result
    }

    private static func segments(_ stretches: [Stretch]) -> [DiffSegment] {
        stretches.flatMap { stretch -> [DiffSegment] in
            guard stretch.isChange else { return [DiffSegment(kind: .unchanged, text: stretch.new)] }
            return [DiffSegment(kind: .removed, text: stretch.old), DiffSegment(kind: .added, text: stretch.new)]
                .filter { !$0.text.isEmpty }
        }
    }
}
