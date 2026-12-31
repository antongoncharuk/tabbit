import AppKit

/// The edges and corners of the rewrite panel. It lies over the whole panel and only takes the mouse at the rim, where
/// the panel has nothing but padding.
///
/// The panel does not use `.resizable`: AppKit would set the window's size, while here the view decides its own height
/// (chips wrap, a result arrives) and the window follows.
final class RewriteResizeArea: NSView {
    var onBegin: ((RewritePanelEdges) -> Void)?
    /// How far the pointer is from where the drag began, in screen coordinates.
    var onDrag: ((CGSize) -> Void)?
    var onEnd: (() -> Void)?
    /// Without a result there is nothing to make taller.
    var resizesHeight = false {
        didSet { if resizesHeight != oldValue { window?.invalidateCursorRects(for: self) } }
    }

    private static let edgeWidth: CGFloat = 5
    private static let cornerLength: CGFloat = 14
    private var dragStart: CGPoint?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        edges(at: convert(point, from: superview)).isEmpty ? nil : self
    }

    /// Internal for tests.
    func edges(at point: CGPoint) -> RewritePanelEdges {
        zones().first { $0.rect.contains(point) }?.edges ?? []
    }

    /// Corners first, so they win where they overlap an edge.
    private func zones() -> [(rect: CGRect, edges: RewritePanelEdges)] {
        let edge = Self.edgeWidth, corner = Self.cornerLength
        let sides: [(CGRect, RewritePanelEdges)] = [
            (CGRect(x: 0, y: 0, width: edge, height: bounds.height), .left),
            (CGRect(x: bounds.maxX - edge, y: 0, width: edge, height: bounds.height), .right),
        ]
        guard resizesHeight else { return sides }
        let right = bounds.maxX - corner, top = bounds.maxY - corner
        let corners: [(CGRect, RewritePanelEdges)] = [
            (CGRect(x: 0, y: 0, width: corner, height: corner), [.left, .bottom]),
            (CGRect(x: right, y: 0, width: corner, height: corner), [.right, .bottom]),
            (CGRect(x: 0, y: top, width: corner, height: corner), [.left, .top]),
            (CGRect(x: right, y: top, width: corner, height: corner), [.right, .top]),
        ]
        return corners + sides + [
            (CGRect(x: 0, y: 0, width: bounds.width, height: edge), .bottom),
            (CGRect(x: 0, y: bounds.maxY - edge, width: bounds.width, height: edge), .top),
        ]
    }

    // MARK: Pointer

    override func resetCursorRects() {
        // The last rect wins where two overlap, so the corners go last.
        for zone in zones().reversed() {
            addCursorRect(zone.rect, cursor: Self.cursor(for: zone.edges))
        }
    }

    private static func cursor(for edges: RewritePanelEdges) -> NSCursor {
        if #available(macOS 15, *) {
            let position: NSCursor.FrameResizePosition
            switch edges {
            case .left: position = .left
            case .right: position = .right
            case .top: position = .top
            case .bottom: position = .bottom
            case [.left, .top]: position = .topLeft
            case [.right, .top]: position = .topRight
            case [.left, .bottom]: position = .bottomLeft
            default: position = .bottomRight
            }
            return .frameResize(position: position, directions: .all)
        }
        return edges.isDisjoint(with: [.left, .right]) ? .resizeUpDown : .resizeLeftRight
    }

    // MARK: Dragging

    // The view moves with the window it resizes, so the pointer is read in screen coordinates.

    override func mouseDown(with event: NSEvent) {
        let edges = edges(at: convert(event.locationInWindow, from: nil))
        guard !edges.isEmpty else { return }
        dragStart = NSEvent.mouseLocation
        onBegin?(edges)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart else { return }
        let point = NSEvent.mouseLocation
        onDrag?(CGSize(width: point.x - dragStart.x, height: point.y - dragStart.y))
    }

    override func mouseUp(with event: NSEvent) {
        guard dragStart != nil else { return }
        dragStart = nil
        onEnd?()
    }
}
