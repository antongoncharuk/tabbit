import Foundation

/// How the last request for a suggestion in an app ended, for the "Not working here?" report. The check-up reads a field
/// that nobody is typing in, so it cannot see what goes wrong while typing. Fixed words only, never text from the field.
struct SuggestionTry: Equatable {
    enum Outcome: Equatable {
        case shown
        /// No text field, or one that could not be read.
        case unreadable
        /// The field never showed the key that was just typed.
        case typedTextMissing
        case rejected(GateRejection)
        case modelNotReady
        /// The model was asked. Stays when the next key came before the answer.
        case waitingForModel
        /// The model was asked, and nothing it wrote was good enough to show.
        case nothingToShow
        case failed
        /// The field changed while the model was writing.
        case fieldChanged
        case turnedDown

        var words: String {
            switch self {
            case .shown: return "suggestion shown"
            case .unreadable: return "field not readable"
            case .typedTextMissing: return "the typed text did not show up in the field"
            case .rejected(let rejection): return "not a spot for a suggestion (\(rejection.rawValue))"
            case .modelNotReady: return "no model ready"
            case .waitingForModel: return "the model had not answered yet"
            case .nothingToShow: return "nothing good enough to show"
            case .failed: return "the model failed"
            case .fieldChanged: return "the field changed meanwhile"
            case .turnedDown: return "turned down here before"
            }
        }
    }

    var outcome: Outcome
    var at: Date

    var summary: String { "\(outcome.words), \(max(0, Int(Date().timeIntervalSince(at)))) s ago" }
}
