import CoreGraphics

/// Positions a floating window next to an anchor rect (the selection or caret), kept on screen.
/// AppKit coordinates (y grows up). Pure, so it is unit-tested.
enum RewritePlacement {
    enum Side: Equatable { case below, above }

    /// A corner of the window that stays where it is while the size changes, once the user moved or resized it.
    struct Pin: Equatable {
        /// `.top` and `.left`, or the edges across from them.
        var edges: RewritePanelEdges
        var corner: CGPoint

        init(_ edges: RewritePanelEdges, of frame: CGRect) {
            self.edges = edges
            corner = CGPoint(x: edges.contains(.right) ? frame.maxX : frame.minX,
                             y: edges.contains(.bottom) ? frame.minY : frame.maxY)
        }
    }

    static let screenMargin: CGFloat = 8

    /// Below the anchor when the tallest expected window fits there or there is more room below than above.
    static func side(forHeight expectedHeight: CGFloat, anchor: CGRect, visible: CGRect, gap: CGFloat) -> Side {
        let roomBelow = anchor.minY - gap - visible.minY
        let roomAbove = visible.maxY - (anchor.maxY + gap)
        return roomBelow >= expectedHeight || roomBelow >= roomAbove ? .below : .above
    }

    /// The window frame for `size` on `side` of `anchor`. The edge facing the anchor stays put as the
    /// window grows, and the frame is clamped into `visible`.
    static func frame(size: CGSize, anchor: CGRect, side: Side, visible: CGRect, gap: CGFloat, leadingInset: CGFloat = 0) -> CGRect {
        let y: CGFloat
        switch side {
        case .below: y = anchor.minY - gap - size.height
        case .above: y = anchor.maxY + gap
        }
        return clamped(CGRect(origin: CGPoint(x: anchor.minX - leadingInset, y: y), size: size), into: visible)
    }

    /// The window frame for `size` with one corner where the user left it, clamped into `visible`.
    static func frame(size: CGSize, pin: Pin, visible: CGRect) -> CGRect {
        let x = pin.edges.contains(.right) ? pin.corner.x - size.width : pin.corner.x
        let y = pin.edges.contains(.bottom) ? pin.corner.y : pin.corner.y - size.height
        return clamped(CGRect(origin: CGPoint(x: x, y: y), size: size), into: visible)
    }

    /// A small window centred horizontally on `anchor`, just above it (or below when there is no room above).
    static func centeredFrame(size: CGSize, anchor: CGRect, preferred: Side, visible: CGRect, gap: CGFloat) -> CGRect {
        var side = preferred
        if side == .above, anchor.maxY + gap + size.height > visible.maxY - screenMargin { side = .below }
        if side == .below, anchor.minY - gap - size.height < visible.minY + screenMargin { side = .above }
        let centered = CGRect(x: anchor.midX - size.width / 2, y: anchor.minY, width: 0, height: anchor.height)
        return frame(size: size, anchor: centered, side: side, visible: visible, gap: gap)
    }

    private static func clamped(_ frame: CGRect, into visible: CGRect) -> CGRect {
        let x = clamp(frame.minX, min: visible.minX + screenMargin, max: visible.maxX - screenMargin - frame.width)
        let y = clamp(frame.minY, min: visible.minY + screenMargin, max: visible.maxY - screenMargin - frame.height)
        return CGRect(origin: CGPoint(x: x, y: y), size: frame.size)
    }

    private static func clamp(_ value: CGFloat, min lower: CGFloat, max upper: CGFloat) -> CGFloat {
        guard upper >= lower else { return lower }
        return Swift.min(Swift.max(value, lower), upper)
    }
}
