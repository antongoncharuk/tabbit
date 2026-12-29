import AppKit

/// The user's clipboard while Tabbit needs the pasteboard, to paste text or to copy a selection.
///
/// After a paste the user's clipboard is away for a moment. Whoever needs the pasteboard in that time takes the same
/// loan over: a new snapshot would hold Tabbit's own text, and that would come back as the user's clipboard.
@MainActor
final class PasteboardLoan {
    /// The loans that wait for their moment to give the clipboard back.
    private static var pending: [NSPasteboard.Name: PasteboardLoan] = [:]

    private let pasteboard: NSPasteboard
    private let saved: PasteboardSnapshot
    private var restore: Task<Void, Never>?
    /// The change count of Tabbit's own text, once it is on the pasteboard.
    private var ownChangeCount: Int?

    /// Whether the pasteboard holds Tabbit's text now, rather than something the user or another app put there.
    var holdsOwnText: Bool { ownChangeCount == pasteboard.changeCount }

    private init(pasteboard: NSPasteboard, saved: PasteboardSnapshot) {
        self.pasteboard = pasteboard
        self.saved = saved
    }

    /// nil when macOS does not let Tabbit read the clipboard. It could not be put back then, so leave it alone.
    static func take(_ pasteboard: NSPasteboard, refusal: ClipboardAccess.Refusal) -> PasteboardLoan? {
        if let loan = pending.removeValue(forKey: pasteboard.name) {
            loan.restore?.cancel()
            if loan.holdsOwnText { return loan }
            // The user copied something since: that is their clipboard now.
        }
        ClipboardContext.willBorrow(pasteboard)
        let saved = PasteboardSnapshot(of: pasteboard, refusal: refusal)
        return saved.isReadable ? PasteboardLoan(pasteboard: pasteboard, saved: saved) : nil
    }

    /// Call when Tabbit's text is on the pasteboard.
    func didWriteOwnText() {
        ownChangeCount = pasteboard.changeCount
        ClipboardContext.didBorrow(pasteboard)
    }

    func giveBack() {
        saved.restore(to: pasteboard)
        ClipboardContext.didRestore(pasteboard)
    }

    /// Gives the clipboard back later, unless something else was copied by then.
    func giveBack(after delay: TimeInterval) {
        Self.pending[pasteboard.name] = self
        restore = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            Self.pending[pasteboard.name] = nil
            if holdsOwnText { giveBack() }
        }
    }
}
