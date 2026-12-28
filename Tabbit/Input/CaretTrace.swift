import ApplicationServices
import CoreGraphics

/// How each caret lookup of one read ended, for the log and the "Not working here?" report: fixed words, box
/// sizes in whole points and Accessibility error codes. Never text from the field.
struct CaretTrace: Equatable {
    /// The lookups in the order `AXFocusReader` tries them.
    enum Lookup: String, CaseIterable {
        /// `AXBoundsForRange` of the empty range at the caret.
        case range
        /// `AXBoundsForRange` of the character before or after the caret.
        case character
        /// `AXBoundsForTextMarkerRange` of the caret marker.
        case marker
        /// `AXBoundsForTextMarkerRange` of the character before the caret marker.
        case markerCharacter = "marker character"
        case line
        case lastKnown = "last known"
        case textRun = "text run"
        case fieldFrame = "field frame"
    }

    enum Outcome: Equatable {
        case found(CGSize)
        case rejected(CaretRectResolver.Rejection, CGSize)
        /// No usable value; the raw `AXError` (0: an answer of another kind).
        case noAnswer(Int32)
        /// The app has no text markers.
        case unsupported
        /// Not asked: it failed a moment ago (`CaretProbeHistory`).
        case paused
        /// Not asked: the time for one read was used up.
        case outOfTime
        case unusable

        /// A lookup that came back empty: because the app was too slow, or else for `reason`.
        static func miss(isTimedOut: Bool, otherwise reason: Outcome) -> Outcome {
            isTimedOut ? .noAnswer(AXError.cannotComplete.rawValue) : reason
        }
    }

    private(set) var outcomes: [Lookup: Outcome] = [:]

    /// True when the app has the caret's text but every box of it came back without a height: Chromium with its text
    /// geometry switched off (see `WebAccessibilityRequests`).
    var hasNoGeometry: Bool {
        guard case .rejected(.noHeight, _)? = outcomes[.marker] else { return false }
        return ![Lookup.range, .character, .markerCharacter].contains { lookup in
            if case .found? = outcomes[lookup] { return true } else { return false }
        }
    }

    /// Keeps the first outcome of a lookup, which decided it; later questions only check it.
    mutating func note(_ lookup: Lookup, _ outcome: Outcome) {
        if outcomes[lookup] == nil { outcomes[lookup] = outcome }
    }

    /// Notes an answer and whether `resolver` takes it; true when it does.
    @discardableResult
    mutating func note(
        _ lookup: Lookup, rect: CGRect?, error: AXError, shape: CaretRectResolver.Shape, resolver: CaretRectResolver
    ) -> Bool {
        guard let rect else {
            note(lookup, .noAnswer(error.rawValue))
            return false
        }
        if let rejection = resolver.rejection(of: rect, shape: shape) {
            note(lookup, .rejected(rejection, rect.size))
            return false
        }
        note(lookup, .found(rect.size))
        return true
    }

    /// E.g. "range 0x0 no height; marker 600x18 too wide; line no answer (-25212)".
    var summary: String {
        let parts = Lookup.allCases.compactMap { lookup in outcomes[lookup].map { "\(lookup.rawValue) \(Self.words($0))" } }
        return parts.isEmpty ? "none" : parts.joined(separator: "; ")
    }

    private static func words(_ outcome: Outcome) -> String {
        switch outcome {
        case .found(let size): return "\(text(size)) found"
        case .rejected(let rejection, let size): return "\(text(size)) \(rejection.rawValue)"
        case .noAnswer(AXError.cannotComplete.rawValue): return "timed out"
        case .noAnswer(let code): return "no answer (\(code))"
        case .unsupported: return "not supported"
        case .paused: return "paused"
        case .outOfTime: return "out of time"
        case .unusable: return "not usable"
        }
    }

    private static func text(_ size: CGSize) -> String { "\(points(size.width))x\(points(size.height))" }

    /// Whole points; apps can answer anything, also infinity.
    private static func points(_ value: CGFloat) -> String {
        guard value.isFinite, abs(value) < 100_000 else { return "?" }
        return String(Int(value.rounded()))
    }
}
