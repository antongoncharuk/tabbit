import SwiftUI

/// Draws `RewriteChanges`: removed words red and struck through, added ones green and underlined, so the meaning does
/// not rest on colour alone. The same language as a typo fix (`TypoDiffText`).
enum RewriteChangesText {
    static func attributed(_ changes: RewriteChanges, scheme: ColorScheme) -> AttributedString {
        let removed = removedColor(scheme)
        let added = addedColor(scheme)
        var result = AttributedString()
        for run in runs(changes.segments) {
            var text = AttributedString(run.text)
            switch run.kind {
            case .unchanged:
                break
            case .removed:
                text.foregroundColor = removed
                text.backgroundColor = removed.opacity(0.1)
                text[AttributeScopes.SwiftUIAttributes.StrikethroughStyleAttribute.self] = Text.LineStyle(pattern: .solid, color: removed)
            case .added:
                text.foregroundColor = added
                text.backgroundColor = added.opacity(0.12)
                text[AttributeScopes.SwiftUIAttributes.UnderlineStyleAttribute.self] = Text.LineStyle(pattern: .solid, color: added)
            }
            result += text
        }
        return result
    }

    /// The segments as they are drawn: the space around a change carries no marks, a removed line break shows as ↵
    /// and does not break the line, and a removed word never touches the one that replaces it.
    static func runs(_ segments: [DiffSegment]) -> [DiffSegment] {
        var runs: [DiffSegment] = []
        func append(_ kind: DiffSegment.Kind, _ text: some StringProtocol) {
            guard !text.isEmpty else { return }
            if let last = runs.last, last.kind == kind {
                runs[runs.count - 1].text += text
            } else {
                runs.append(DiffSegment(kind: kind, text: String(text)))
            }
        }

        for (index, segment) in segments.enumerated() {
            guard segment.kind != .unchanged else {
                append(.unchanged, segment.text)
                continue
            }
            var text = segment.text
            if segment.kind == .removed {
                text = text.replacing(/\s*\n\s*/, with: " ↵ ")
            } else if index > 0, segments[index - 1].kind == .removed,
                      let first = text.first, first.isLetter || first.isNumber,
                      let last = runs.last?.text.last, !last.isWhitespace {
                append(.unchanged, " ")
            }
            let core = text.trimmingCharacters(in: .whitespacesAndNewlines)
            append(.unchanged, text.prefix(while: \.isWhitespace))
            append(segment.kind, core)
            if !core.isEmpty {
                append(.unchanged, String(text.reversed().prefix(while: \.isWhitespace).reversed()))
            }
        }
        return runs
    }

    /// What VoiceOver reads, since it does not say what is struck through.
    static func spoken(_ changes: RewriteChanges) -> String {
        runs(changes.segments).map { run in
            switch run.kind {
            case .unchanged: return run.text
            case .removed: return "[removed: \(run.text.replacing("↵", with: "line break"))]"
            case .added: return "[added: \(run.text)]"
            }
        }.joined()
    }

    // A little darker than the overlay's in light mode: the panel is grey, and whole words need the contrast.

    private static func removedColor(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? OverlayPalette(.dark).removed : Color(red: 0.72, green: 0.11, blue: 0.1)
    }

    private static func addedColor(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? OverlayPalette(.dark).added : Color(red: 0.04, green: 0.4, blue: 0.15)
    }
}
