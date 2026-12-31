import AppKit
import os

/// Shows numbered synonyms on screen.
@MainActor
protocol SynonymPresenting: AnyObject {
    var isVisible: Bool { get }
    func show(_ words: [String], for field: FieldSnapshot)
    func hide()
}

/// Lists synonyms under a word the user selected; ⌃1 to ⌃5 swaps it. The model on this Mac finds them.
@MainActor
final class SynonymController {
    private let focus: FocusReading
    private let inserter: TextInserting
    private let presenter: SynonymPresenting
    private let backend: () -> CompletionBackend?
    private let preferences: Preferences
    private let pause: Duration
    private let logger = Logger(subsystem: Brand.bundleID, category: "Synonyms")

    private var task: Task<Void, Never>?
    private var words: [String] = []
    private var field: FieldSnapshot?

    /// - Parameter pause: how long a selection has to rest, so a word that is selected to be deleted, copied or typed
    ///   over costs nothing.
    init(focus: FocusReading, inserter: TextInserting, presenter: SynonymPresenting,
         backend: @escaping () -> CompletionBackend?, preferences: Preferences, pause: Duration = .milliseconds(450)) {
        self.focus = focus
        self.inserter = inserter
        self.presenter = presenter
        self.backend = backend
        self.preferences = preferences
        self.pause = pause
    }

    /// Call after a mouse-up or a Shift-arrow selection.
    func selectionMayHaveChanged() {
        hide()
        guard preferences.showSynonyms, preferences.isActive else { return }
        task = Task { [weak self, pause] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            await self?.find()
        }
    }

    /// Runs inside the event tap: decides at once, the field is touched afterwards. Any other key hides the list.
    func handle(_ key: KeyStroke) -> KeyDecision {
        guard let index = KeyClassifier.choiceIndex(of: key), presenter.isVisible, words.indices.contains(index), let field else {
            hide()
            return .passThrough
        }
        let word = words[index]
        hide()
        DispatchQueue.main.async { [weak self] in self?.replace(field, with: word) }
        return .swallow
    }

    func hide() {
        task?.cancel()
        task = nil
        words = []
        field = nil
        presenter.hide()
    }

    private func find() async {
        // Blocked apps (terminals) are never read.
        if let app = focus.frontmostApp(), preferences.isBlocked(bundleID: app.bundleID) { return }
        guard let field = focus.snapshot(), !field.selectedText.isEmpty,
              RequestGate.eligibility(of: field, preferences: preferences) == nil,
              let request = Synonyms.request(selection: field.selectedText, before: field.textBeforeCaret, after: field.textAfterCaret),
              let backend = backend(), backend.isReady else { return }
        var answer = ""
        do {
            for try await piece in backend.synonyms(request) { answer += piece }
        } catch {
            if !(error is CancellationError) { logger.error("Synonyms failed: \(error.localizedDescription)") }
            return
        }
        let words = Synonyms.parse(answer, for: request.word, swissSpelling: preferences.swissSpelling)
        guard !Task.isCancelled, !words.isEmpty, isStillSelected(field) else { return }
        self.words = words
        self.field = field
        presenter.show(words, for: field)
    }

    private func replace(_ field: FieldSnapshot, with word: String) {
        guard isStillSelected(field),
              inserter.replaceSelection(with: RewriteOutputCleaner.restoringSurroundingWhitespace(of: field.selectedText, to: word),
                                        in: field) else {
            logger.error("Could not swap the selected word")
            return
        }
    }

    private func isStillSelected(_ field: FieldSnapshot) -> Bool {
        guard let current = focus.snapshot() else { return false }
        return current.pid == field.pid && CFEqual(current.element, field.element) && !current.isSecure
            && current.selectedText == field.selectedText && TextRules.sameEnding(current.textBeforeCaret, field.textBeforeCaret)
    }
}

/// The strip of the numbered next words, under the selection.
@MainActor
final class SynonymStrip: SynonymPresenting {
    private var panel: OverlayPanel<ChoicesStripView>?

    var isVisible: Bool { panel.map { $0.isVisible && $0.isOnActiveSpace } ?? false }

    func show(_ words: [String], for field: FieldSnapshot) {
        hide()
        guard let selection = RewriteSelectionGeometry.selectionRect(in: field),
              let screen = OverlayLayout.screenFrame(for: CGPoint(x: selection.midX, y: selection.midY), in: NSScreen.screens.map(\.frame))
        else { return }
        let metrics = OverlayMetrics(fontSize: field.fontSize, caretHeight: selection.height).pill
        let strip = ChoicesStrip(words: words, metrics: metrics, scheme: .system)
        let frame = ChoicesStrip.frame(size: strip.size, startX: selection.minX - metrics.bubbleHorizontalPadding,
                                       avoiding: selection, screen: screen, metrics: metrics)
        // A new panel each time: macOS can leave an old one on another desktop (`OverlayController`).
        let panel = OverlayPanel(rootView: ChoicesStripView(strip: strip))
        panel.present(ChoicesStripView(strip: strip), frame: OverlayLayout.pillPanelFrame(frame, metrics: metrics))
        self.panel = panel
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}
