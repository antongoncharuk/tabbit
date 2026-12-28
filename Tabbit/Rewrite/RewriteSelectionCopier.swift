import AppKit
import Carbon.HIToolbox

/// Reads the selection of apps whose Accessibility tree does not expose it,
/// by sending ⌘C and reading the pasteboard. The user's clipboard is restored afterwards.
@MainActor
final class RewriteSelectionCopier {
    /// Stamped into `eventSourceUserData` of the synthetic ⌘C, so Tabbit's own event tap can ignore it ("TBIT").
    static let syntheticEventMarker: Int64 = SyntheticEvent.marker

    private let pasteboard: NSPasteboard
    private let timeout: Duration
    private let sendCopyCommand: @MainActor () -> Void

    init(
        pasteboard: NSPasteboard = .general,
        timeout: Duration = .milliseconds(350),
        sendCopyCommand: @escaping @MainActor () -> Void = RewriteSelectionCopier.postCommandC
    ) {
        self.pasteboard = pasteboard
        self.timeout = timeout
        self.sendCopyCommand = sendCopyCommand
    }

    /// The copied selection, or nil when the frontmost app copied nothing (no selection) within the timeout, or
    /// when macOS does not let Tabbit read the clipboard.
    func copySelection() async -> String? {
        guard let loan = PasteboardLoan.take(pasteboard) else { return nil }
        ClipboardContext.copyingSelection = true
        defer { ClipboardContext.copyingSelection = false }
        let changeCountBefore = pasteboard.changeCount
        sendCopyCommand()

        let deadline = ContinuousClock.now.advanced(by: timeout)
        while pasteboard.changeCount == changeCountBefore, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(15))
        }
        guard pasteboard.changeCount != changeCountBefore else {
            ClipboardContext.mayChangeLate(pasteboard)
            // A paste just before this one left its text there, and its own timer is off.
            if loan.holdsOwnText { loan.giveBack(after: AXTextInserter.pasteboardRestoreDelay) }
            return nil
        }

        let copied = pasteboard.string(forType: .string)
        loan.giveBack()
        return copied
    }

    /// Posts ⌘C to the frontmost app. Uses a private event source so modifiers the user is still holding
    /// (the ⌥ of the rewrite hotkey) do not turn it into ⌥⌘C.
    static func postCommandC() {
        let source = CGEventSource(stateID: .privateState)
        let keyCode = CGKeyCode(kVK_ANSI_C)
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: isDown) else { continue }
            event.flags = .maskCommand
            event.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
            event.post(tap: .cghidEventTap)
        }
    }
}
