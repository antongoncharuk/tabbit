import AppKit
import SwiftUI

/// Shows the rewrite panel next to the selection and routes its keyboard shortcuts.
///
/// The panel is non-activating: it becomes key so number keys, Return and Esc reach it, but Tabbit never
/// becomes the active app, so the app the user is writing in stays frontmost with its selection intact.
@MainActor
final class RewritePanelController: NSObject, NSWindowDelegate {
    /// Called when the panel lost key status because the user clicked somewhere else.
    var onResignKey: (() -> Void)?

    private var panel: RewritePanelWindow?
    private var session: RewriteSession?
    private var actions: RewritePanelActions = .inert
    private var keyMonitor: Any?
    private var firstResponderObservation: NSKeyValueObservation?
    /// The session's last focus request before the latest key press, see `firstResponderChanged`.
    private var settledFocusRequest = 0
    private var anchor: CGRect = .zero
    private var side: RewritePlacement.Side = .below

    private static let gap: CGFloat = 8
    /// Height the panel reaches with a long result; used to pick a side it will not outgrow.
    private static let tallestExpectedHeight: CGFloat = 440
    /// The panel's content is inset by its padding; shift it left so the text lines up with the selection.
    private static let leadingInset: CGFloat = 14

    var isVisible: Bool { panel?.isVisible ?? false }

    /// - Parameter anchor: the selection in AppKit global coordinates.
    func show(session: RewriteSession, actions: RewritePanelActions, anchor: CGRect) {
        close()
        self.session = session
        self.actions = actions
        self.anchor = anchor

        let hostingView = NSHostingView(
            rootView: RewritePanelView(session: session, actions: actions) { [weak self] size in
                self?.contentSizeChanged(size)
            }
        )
        let size = hostingView.fittingSize
        let visible = RewriteSelectionGeometry.visibleFrame(containing: anchor)
        side = RewritePlacement.side(forHeight: Self.tallestExpectedHeight, anchor: anchor, visible: visible, gap: Self.gap)
        let frame = placement(for: size, visible: visible)

        let panel = RewritePanelWindow(contentRect: frame, allowsKey: true)
        panel.setContent(hostingView, cornerRadius: RewritePanelView.cornerRadius)
        panel.delegate = self
        panel.setAccessibilityTitle("Rewrite")
        self.panel = panel

        panel.makeKeyAndOrderFront(nil)
        // Keep keyboard focus off the instruction field so number keys pick presets; typing still lands in it.
        panel.makeFirstResponder(nil)
        followFirstResponder(of: panel, for: session)
        installKeyMonitor()
    }

    /// Internal for tests, which use a window of their own.
    func followFirstResponder(of panel: NSWindow, for session: RewriteSession) {
        settledFocusRequest = session.instructionFocusRequest
        firstResponderObservation = panel.observe(\.firstResponder) { [weak self, weak session] panel, _ in
            MainActor.assumeIsolated {
                guard let session else { return }
                self?.firstResponderChanged(in: panel, session: session)
            }
        }
    }

    func close() {
        removeKeyMonitor()
        firstResponderObservation = nil
        guard let panel else { return }
        panel.delegate = nil
        panel.orderOut(nil)
        self.panel = nil
        session = nil
        actions = .inert
    }

    // MARK: NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        onResignKey?()
    }

    // MARK: Layout

    private func contentSizeChanged(_ size: CGSize) {
        guard let panel, size.width > 0, size.height > 0 else { return }
        let visible = RewriteSelectionGeometry.visibleFrame(containing: anchor)
        let frame = placement(for: size, visible: visible)
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    private func placement(for size: CGSize, visible: CGRect) -> CGRect {
        RewritePlacement.frame(size: size, anchor: anchor, side: side, visible: visible, gap: Self.gap, leadingInset: Self.leadingInset)
    }

    // MARK: Keyboard

    /// AppKit selects the whole field when it takes focus, so the next key would replace what was just typed. When the
    /// session asked for the focus, the caret goes after the text instead. That holds until the next key, not just for
    /// the first field: on Return the name field takes the focus once more before the instruction field gets it.
    /// The select-all happens after the responder changes, hence the extra turn of the run loop.
    private func firstResponderChanged(in panel: NSWindow, session: RewriteSession) {
        guard settledFocusRequest != session.instructionFocusRequest, let editor = panel.firstResponder as? NSTextView else { return }
        DispatchQueue.main.async {
            editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        }
    }

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return handle(event) ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    /// Returns true when the event was a panel shortcut and must not reach the responder chain.
    private func handle(_ event: NSEvent) -> Bool {
        guard let panel, let session, event.window === panel else { return false }
        settledFocusRequest = session.instructionFocusRequest
        let command = RewriteKeyCommand.command(
            keyCode: event.keyCode,
            characters: event.characters,
            modifiers: event.modifierFlags,
            isRepeat: event.isARepeat,
            isEditingText: panel.firstResponder is NSText,
            hasResult: session.result != nil,
            canRetry: session.lastInstruction != nil && !session.isStreaming,
            canShowChanges: session.canShowChanges,
            isNaming: session.isNamingPreset,
            presets: session.presets,
            languages: session.isPickingLanguage ? session.offeredLanguages : nil
        )
        switch command {
        case .choosePreset(let id): session.choose(id)
        case .toggleLanguages: session.toggleLanguages()
        case .chooseLanguage(let language): session.translate(into: language)
        case .replace: actions.replace()
        case .copy: actions.copy()
        case .retry: session.retry()
        case .toggleChanges: session.showsChanges.toggle()
        case .close: actions.close()
        case .cancelNaming: session.cancelNamingPreset()
        case .typeInstruction(let characters): session.typeIntoInstruction(characters)
        case .ignore: break
        case nil: return false
        }
        return true
    }
}
