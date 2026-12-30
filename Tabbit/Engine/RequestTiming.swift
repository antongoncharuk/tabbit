import Foundation

/// How long each step of one request for a suggestion took, in milliseconds, and how it ended. Numbers and fixed words
/// only: nothing from the field, its window or its page.
struct RequestTiming: Equatable {
    /// From the key (or the accept) that asked for the suggestion until the field showed it, Tabbit's own wait included.
    /// nil when the next key came first or the field never showed it.
    var settled: Double?
    /// How often the field had to be read again because it did not show the key yet.
    var rereads = 0
    /// Each read of the field, in order: early looks, until it settled, and the one right before the suggestion shows.
    var fieldReads: [Double] = []
    /// Waiting for the screen, page and clipboard context.
    var contextWait: Double?
    /// From when the field and the context are known to the model's first text. Shorter than the model takes when it had
    /// a head start.
    var firstPiece: Double?
    /// From the key to the grey text.
    var total: Double?
    /// nil when the next key came before there was anything to say, or in a form field with nothing to offer.
    var outcome: SuggestionTry.Outcome?
}

/// Times one request while it runs.
struct RequestStopwatch {
    /// The app in front. nil until a field was read that may get suggestions: nothing is kept of a blocked app or site,
    /// a password field or a field that could not be read.
    var bundleID: String?
    private(set) var timing = RequestTiming()
    private let startedAt = Self.now()

    /// Milliseconds on the clock that stands still while the Mac sleeps.
    static func now() -> Double { ProcessInfo.processInfo.systemUptime * 1000 }

    mutating func noteRead(since start: Double) { timing.fieldReads.append(Self.now() - start) }
    mutating func noteSettled() { timing.settled = Self.now() - startedAt }
    mutating func noteContext(since start: Double) { timing.contextWait = Self.now() - start }
    mutating func noteOutcome(_ outcome: SuggestionTry.Outcome) { timing.outcome = outcome }

    mutating func noteReread() { timing.rereads += 1 }

    /// Only the first piece counts.
    mutating func notePiece(since start: Double) {
        if timing.firstPiece == nil { timing.firstPiece = Self.now() - start }
    }

    /// Only the first time something shows counts.
    mutating func noteShown() {
        if timing.total == nil { timing.total = Self.now() - startedAt }
    }
}

/// The last requests in one app, for the "Not working here?" report. Only in memory.
struct RequestTimings: Equatable {
    static let limit = 50

    private(set) var requests: [RequestTiming] = []

    mutating func add(_ request: RequestTiming) {
        if requests.count >= Self.limit { requests.removeFirst(requests.count - Self.limit + 1) }
        requests.append(request)
    }

    /// The middle value and the one that 95 of 100 stay under.
    struct Spread: Equatable {
        let median: Double
        let p95: Double

        /// nil without values. Both are values that were measured (nearest rank), never an average of two.
        init?(_ values: [Double]) {
            guard !values.isEmpty else { return nil }
            let sorted = values.sorted()
            func rank(_ percent: Int) -> Double { sorted[max(0, (sorted.count * percent + 99) / 100 - 1)] }
            median = rank(50)
            p95 = rank(95)
        }
    }

    /// Requests the model answered with something to show. Typo fixes, phrases and saved details need no model.
    private var fromModel: [RequestTiming] { requests.filter { $0.firstPiece != nil && $0.total != nil } }

    /// Key to grey text, e.g. "half of 31 suggestions within 84 ms of the key, 95% within 131 ms (last 50 tries)".
    var speedLine: String {
        let shown = fromModel
        guard let total = Spread(shown.compactMap(\.total)) else {
            return requests.isEmpty ? "not measured yet" : "no suggestion from the model in the last \(Self.tries(requests.count))"
        }
        let what = shown.count == 1 ? "1 suggestion \(Self.ms(total.median)) ms after the key"
            : "half of \(shown.count) suggestions within \(Self.ms(total.median)) ms of the key, 95% within \(Self.ms(total.p95)) ms"
        return "\(what) (last \(Self.tries(requests.count)))"
    }

    /// Where the time went, e.g. "app shows the key 31/58, field read 4/9, context 0/2, model 45/70 ms (half/95% within),
    /// read again in 3 tries".
    var stepsLine: String {
        let steps: [(String, [Double])] = [
            ("app shows the key", requests.compactMap(\.settled)),
            ("field read", requests.flatMap(\.fieldReads)),
            ("context", requests.compactMap(\.contextWait)),
            ("model", requests.compactMap(\.firstPiece)),
        ]
        let parts = steps.compactMap { name, values in
            Spread(values).map { "\(name) \(Self.ms($0.median))/\(Self.ms($0.p95))" }
        }
        guard !parts.isEmpty else { return "not measured yet" }
        let again = requests.filter { $0.rereads > 0 }.count
        return parts.joined(separator: ", ") + " ms (half/95% within)"
            + (again > 0 ? ", read again in \(Self.tries(again))" : "")
    }

    private static func ms(_ value: Double) -> String { String(Int(value.rounded())) }
    private static func tries(_ count: Int) -> String { count == 1 ? "1 try" : "\(count) tries" }
}
