/// The end of what the user typed (or accepted) in one go: letters, spaces and marks, with nothing else (an arrow, a
/// click, a paste) in between. It tells whether a field already shows the last key, before the engine's usual wait is
/// over. In memory only.
struct TypedRun {
    /// Characters kept.
    static let limit = 16
    /// How many of the last keys an app may still be behind at that moment, on the safe side.
    static let mayBeMissing = 3

    private(set) var text = ""

    mutating func type(_ typed: String) { text = String((text + typed).suffix(Self.limit)) }
    mutating func deleteBackward() { text = String(text.dropLast()) }
    mutating func reset() { text = "" }

    /// Whether a field that ends with the run has all of it for certain. The last letter alone does not tell: "hel" ends
    /// with "l" before the second one of "hell" is in, and so does "bana" with "na". A run that looks the same without
    /// its last keys ("lll", "nana"), or a short one, tells nothing.
    var canProveArrival: Bool {
        let units = Array(TextRules.normalized(text))
        guard units.count > Self.mayBeMissing else { return false }
        return (1...Self.mayBeMissing).allSatisfy { missing in units.dropLast(missing) != units.dropFirst(missing) }
    }

    /// `text` (before the caret) certainly holds everything typed so far.
    func hasArrived(in text: String) -> Bool {
        canProveArrival && TextRules.text(text, endsWith: self.text)
    }
}
