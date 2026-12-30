import SwiftUI

/// The numbered next words under the suggestion: "ctrl +" once, then each word behind its number.
struct ChoicesStrip: Equatable {
    var words: [String]
    /// The pill's metrics, so the strip looks like the pill.
    var metrics: OverlayMetrics
    var scheme: OverlayScheme

    static let empty = ChoicesStrip(words: [], metrics: OverlayMetrics(fontSize: 13, caretHeight: 17).pill, scheme: .dark)
    /// The word on the key: alone at the front, the symbol does not say that it belongs to the numbers.
    static let modifier = "ctrl"

    var numberCapWidth: CGFloat { metrics.chipHeight + 2 }
    var modifierCapWidth: CGFloat { TextMeasurer.width(of: Self.modifier, font: metrics.font) }
    var plusWidth: CGFloat { TextMeasurer.width(of: "+", font: metrics.font) }
    var capGap: CGFloat { 5 }
    var wordGap: CGFloat { 12 }

    var size: CGSize {
        let items = words.reduce(CGFloat(0)) { $0 + wordGap + numberCapWidth + capGap + TextMeasurer.width(of: $1, font: metrics.font) }
        return CGSize(width: modifierCapWidth + capGap + plusWidth + items + 2 * metrics.bubbleHorizontalPadding,
                      height: metrics.rowHeight + 2 * metrics.bubbleVerticalPadding)
    }

    /// Under the caret line, and under the pill when the suggestion is in one; above them when there is no room below.
    static func frame(size: CGSize, startX: CGFloat, avoiding occupied: CGRect, screen: CGRect, metrics: OverlayMetrics) -> CGRect {
        var origin = CGPoint(x: startX, y: occupied.minY - metrics.bubbleOffset - size.height)
        if origin.y < screen.minY { origin.y = occupied.maxY + metrics.bubbleOffset }
        return OverlayLayout.clamp(CGRect(origin: origin, size: size), to: screen)
    }
}

struct ChoicesStripView: View {
    let strip: ChoicesStrip

    var body: some View {
        let palette = OverlayPalette(strip.scheme)
        let metrics = strip.metrics
        HStack(spacing: strip.wordGap) {
            HStack(spacing: strip.capGap) {
                cap(ChoicesStrip.modifier, width: strip.modifierCapWidth, palette)
                Text(verbatim: "+")
                    .font(Font(metrics.font as CTFont))
                    .foregroundStyle(palette.bubbleGhost)
                    .frame(width: strip.plusWidth)
            }
            ForEach(Array(strip.words.enumerated()), id: \.offset) { index, word in
                HStack(spacing: strip.capGap) {
                    cap(String(index + 1), width: strip.numberCapWidth, palette)
                    Text(verbatim: word)
                        .font(Font(metrics.font as CTFont))
                        .foregroundStyle(palette.ink)
                        .frame(width: TextMeasurer.width(of: word, font: metrics.font), alignment: .leading)
                }
            }
        }
        .lineLimit(1)
        .frame(width: strip.size.width, height: strip.size.height)
        .modifier(PillBackground(shape: RoundedRectangle(cornerRadius: strip.size.height / 2, style: .continuous), palette: palette))
        .padding(metrics.bubbleShadowMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func cap(_ label: String, width: CGFloat, _ palette: OverlayPalette) -> some View {
        let key = RoundedRectangle(cornerRadius: strip.metrics.chipCornerRadius, style: .continuous)
        return Text(verbatim: label)
            .font(.system(size: strip.metrics.fontSize * 0.75, weight: .semibold, design: .rounded))
            .foregroundStyle(palette.bubbleGhost)
            .frame(width: width, height: strip.metrics.chipHeight + 2)
            .background(key.fill(palette.bubbleGhost.opacity(0.08)))
            .overlay(key.strokeBorder(palette.bubbleGhost.opacity(0.6), lineWidth: 1))
    }
}

/// The fill, hairlines and soft shadow the pill and the word choices share.
struct PillBackground: ViewModifier {
    let shape: RoundedRectangle
    let palette: OverlayPalette

    func body(content: Content) -> some View {
        content
            .background(
                shape
                    .fill(palette.bubbleFill)
                    .shadow(color: palette.bubbleContactShadow, radius: 1, x: 0, y: 0.5)
                    .shadow(color: palette.bubbleShadow, radius: 6, x: 0, y: 3)
            )
            .overlay(shape.strokeBorder(palette.bubbleBorder, lineWidth: 0.5))
            .overlay(shape.stroke(palette.bubbleOuterRing, lineWidth: 0.5).padding(-0.25))
    }
}
