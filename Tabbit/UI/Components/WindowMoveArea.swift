import SwiftUI

/// Moves its window when dragged. SwiftUI content does not let `isMovableByWindowBackground` do that.
/// Put it behind the content, and turn hit testing off for what should move the window too.
struct WindowMoveArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { MoveView() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class MoveView: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }
}
