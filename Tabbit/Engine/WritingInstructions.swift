import Foundation

/// What the user wrote about how they write, for one app, on top of the note for all apps.
struct AppInstructions: Codable, Hashable, Identifiable {
    var bundleID: String
    var text: String

    var id: String { bundleID }
}

/// The user's own notes for the model ("I'm an apprentice, I write short and direct"), entered in Settings › Style.
/// They go into the prompt header, so they steer a suggestion like context does; no model is sure to obey them.
enum WritingInstructions {
    /// Longer notes push the text itself out of a small model's focus.
    static let maxLength = 300

    /// One line without template marks, so a note can neither break the header apart nor open a chat turn.
    static func promptSafe(_ raw: String) -> String {
        let line = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(line.filter { !"<>|\"“”`".contains($0) }.prefix(maxLength)).trimmingCharacters(in: .whitespaces)
    }

    /// The notes that apply in an app: the one for all apps first, the app's own after it.
    static func combined(everywhere: String, app: String?) -> String {
        [everywhere, app ?? ""].map(promptSafe).filter { !$0.isEmpty }.map { note in
            CaretPosition.sentenceEnders.contains(note.last!) ? note : note + "."
        }.joined(separator: " ")
    }

    /// The line for the prompt header, or nil without a note. The same on every keystroke in an app, so the cached
    /// header stays put.
    static func promptLine(_ instructions: String) -> String? {
        instructions.isEmpty ? nil : "About the writer and how they write: \(instructions)"
    }
}

extension Preferences {
    func writingInstructions(forBundleID bundleID: String) -> String {
        WritingInstructions.combined(everywhere: writingInstructions, app: appInstructions(bundleID: bundleID))
    }

    /// The app's own note as typed ("" when there is none).
    func appInstructions(bundleID: String) -> String {
        writingInstructionsApps.first { $0.bundleID == bundleID }?.text ?? ""
    }

    /// An empty note removes the entry.
    func setAppInstructions(_ text: String, bundleID: String) {
        guard text != appInstructions(bundleID: bundleID) else { return }
        let index = writingInstructionsApps.firstIndex { $0.bundleID == bundleID }
        if text.isEmpty {
            writingInstructionsApps.removeAll { $0.bundleID == bundleID }
        } else if let index {
            writingInstructionsApps[index].text = text
        } else {
            writingInstructionsApps.append(AppInstructions(bundleID: bundleID, text: text))
        }
    }
}
