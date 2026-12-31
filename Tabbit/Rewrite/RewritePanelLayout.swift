import CoreGraphics
import Observation

/// The size the user gave the rewrite panel. The panel's height follows its content, so what is kept is the
/// height the result may take, not the height of the window.
struct RewritePanelSize: Equatable {
    var width: CGFloat
    var resultHeight: CGFloat

    static let standard = RewritePanelSize(width: 392, resultHeight: 220)
    /// Narrow enough to be useful, wide enough for the three buttons under the result.
    static let minWidth: CGFloat = 340
    static let minResultHeight: CGFloat = 60

    /// Values from disk may be anything; too small ones become the smallest size.
    init(width: CGFloat, resultHeight: CGFloat) {
        self.width = width.isFinite ? max(width, Self.minWidth) : Self.minWidth
        self.resultHeight = resultHeight.isFinite ? max(resultHeight, Self.minResultHeight) : Self.minResultHeight
    }
}

/// The edges a drag moves. A corner is two of them.
struct RewritePanelEdges: OptionSet {
    let rawValue: Int
    static let left = RewritePanelEdges(rawValue: 1)
    static let right = RewritePanelEdges(rawValue: 2)
    static let top = RewritePanelEdges(rawValue: 4)
    static let bottom = RewritePanelEdges(rawValue: 8)
}

/// How large the open panel draws itself. The window follows the view (`RewritePanelView.onSizeChange`), so a
/// resize changes this and never the window.
@MainActor
@Observable
final class RewritePanelLayout {
    /// What the user asked for. It stays as it is on a screen that is too small for it.
    var size: RewritePanelSize
    /// True once the user dragged the height: the result area then keeps it, also with a short result.
    var keepsResultHeight = false
    /// The most the screen has room for.
    var limit = CGSize(width: CGFloat.infinity, height: .infinity)
    /// The height of the result area right now, nil while there is none.
    @ObservationIgnored var shownResultHeight: CGFloat?

    init(size: RewritePanelSize = .standard) {
        self.size = size
    }

    var width: CGFloat { max(min(size.width, limit.width), RewritePanelSize.minWidth) }
    var resultHeight: CGFloat { max(min(size.resultHeight, limit.height), RewritePanelSize.minResultHeight) }
}

/// One drag of an edge or a corner. Pure, so it is unit-tested. AppKit coordinates (y grows up).
struct RewritePanelResize {
    let edges: RewritePanelEdges
    let startFrame: CGRect
    let visible: CGRect

    /// - Parameters:
    ///   - translation: how far the pointer is from where the drag began.
    ///   - otherHeight: the height of everything but the result area, nil without one: then only the width changes.
    func size(from current: RewritePanelSize, translation: CGSize, otherHeight: CGFloat?) -> RewritePanelSize {
        let margin = RewritePlacement.screenMargin
        var width = current.width
        if edges.contains(.right) {
            width = min(startFrame.width + translation.width, visible.maxX - margin - startFrame.minX)
        } else if edges.contains(.left) {
            width = min(startFrame.width - translation.width, startFrame.maxX - visible.minX - margin)
        }
        var resultHeight = current.resultHeight
        if let otherHeight {
            if edges.contains(.bottom) {
                resultHeight = min(startFrame.height - translation.height, startFrame.maxY - visible.minY - margin) - otherHeight
            } else if edges.contains(.top) {
                resultHeight = min(startFrame.height + translation.height, visible.maxY - margin - startFrame.minY) - otherHeight
            }
        }
        return RewritePanelSize(width: width, resultHeight: resultHeight)
    }
}
