import AppKit
import SwiftUI
import XCTest
@testable import Tabbit

/// Answers after a pause, so the panel shows its loading lines first.
private final class SlowRewriteBackend: CompletionBackend {
    let kind: ProviderKind = .llama
    var isReady = true

    func prepare() async throws {}

    func complete(_ request: CompletionRequest) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish() }
    }

    func generate(system: String, user: String, maxTokens: Int) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            Task {
                try await Task.sleep(for: .milliseconds(150))
                continuation.yield("Could you send me the Q3 numbers?")
                continuation.finish()
            }
        }
    }

    func cancelAll() {}
    func unload() {}
}

/// Moving and resizing the rewrite panel.
@MainActor
final class RewritePanelLayoutTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1_440, height: 900)
    private let frame = CGRect(x: 400, y: 300, width: 392, height: 400)
    private let start = RewritePanelSize(width: 392, resultHeight: 200)

    private func resized(_ edges: RewritePanelEdges, by translation: CGSize, otherHeight: CGFloat? = 200) -> RewritePanelSize {
        RewritePanelResize(edges: edges, startFrame: frame, visible: screen)
            .size(from: start, translation: translation, otherHeight: otherHeight)
    }

    func testEdgesFollowThePointer() {
        XCTAssertEqual(resized(.right, by: CGSize(width: 50, height: 30)), RewritePanelSize(width: 442, resultHeight: 200))
        XCTAssertEqual(resized(.left, by: CGSize(width: -50, height: 30)), RewritePanelSize(width: 442, resultHeight: 200))
        XCTAssertEqual(resized(.bottom, by: CGSize(width: 50, height: -30)), RewritePanelSize(width: 392, resultHeight: 230))
        XCTAssertEqual(resized(.top, by: CGSize(width: 50, height: 30)), RewritePanelSize(width: 392, resultHeight: 230))
        XCTAssertEqual(resized([.right, .bottom], by: CGSize(width: 50, height: -30)), RewritePanelSize(width: 442, resultHeight: 230))
    }

    func testChipsThatWrapDoNotMoveTheEdgeAwayFromThePointer() {
        // Narrower, one more row of chips: the result gives the height back.
        XCTAssertEqual(resized([.right, .bottom], by: CGSize(width: -40, height: -50), otherHeight: 231).resultHeight, 219)
    }

    func testWithoutAResultOnlyTheWidthChanges() {
        XCTAssertEqual(resized([.right, .bottom], by: CGSize(width: 50, height: -30), otherHeight: nil),
                       RewritePanelSize(width: 442, resultHeight: 200))
    }

    func testStaysUsableAndOnTheScreen() {
        XCTAssertEqual(resized([.right, .bottom], by: CGSize(width: -900, height: 900)),
                       RewritePanelSize(width: RewritePanelSize.minWidth, resultHeight: RewritePanelSize.minResultHeight))
        let largest = resized([.right, .bottom], by: CGSize(width: 5_000, height: -5_000))
        XCTAssertEqual(frame.minX + largest.width, screen.maxX - RewritePlacement.screenMargin)
        XCTAssertEqual(frame.maxY - (largest.resultHeight + 200), screen.minY + RewritePlacement.screenMargin)
    }

    func testASmallScreenLimitsTheSizeButKeepsWhatTheUserChose() {
        let layout = RewritePanelLayout(size: RewritePanelSize(width: 900, resultHeight: 700))
        layout.limit = CGSize(width: 600, height: 300)
        XCTAssertEqual(layout.width, 600)
        XCTAssertEqual(layout.resultHeight, 300)
        XCTAssertEqual(layout.size, RewritePanelSize(width: 900, resultHeight: 700))
    }

    func testAPinnedCornerStaysWhileThePanelGrows() {
        let pin = RewritePlacement.Pin([.top, .left], of: frame)
        let tall = RewritePlacement.frame(size: CGSize(width: 500, height: 600), pin: pin, visible: screen)
        XCTAssertEqual(tall.minX, frame.minX)
        XCTAssertEqual(tall.maxY, frame.maxY)

        let other = RewritePlacement.Pin([.bottom, .right], of: frame)
        let grown = RewritePlacement.frame(size: CGSize(width: 500, height: 500), pin: other, visible: screen)
        XCTAssertEqual(grown.maxX, frame.maxX)
        XCTAssertEqual(grown.minY, frame.minY)
    }

    func testAPinnedPanelGrowsUpAtTheBottomOfTheScreen() {
        let low = CGRect(x: 400, y: 20, width: 392, height: 200)
        let tall = RewritePlacement.frame(size: CGSize(width: 392, height: 420), pin: .init([.top, .left], of: low), visible: screen)
        XCTAssertEqual(tall.minY, screen.minY + RewritePlacement.screenMargin)
    }

    func testOnlyTheRimResizes() {
        let area = RewriteResizeArea(frame: CGRect(x: 0, y: 0, width: 392, height: 400))
        XCTAssertEqual(area.edges(at: CGPoint(x: 2, y: 200)), .left)
        XCTAssertEqual(area.edges(at: CGPoint(x: 200, y: 2)), [], "nothing to make taller without a result")
        XCTAssertEqual(area.edges(at: CGPoint(x: 390, y: 2)), .right)

        area.resizesHeight = true
        XCTAssertEqual(area.edges(at: CGPoint(x: 200, y: 2)), .bottom)
        XCTAssertEqual(area.edges(at: CGPoint(x: 390, y: 2)), [.right, .bottom])
        XCTAssertEqual(area.edges(at: CGPoint(x: 2, y: 398)), [.left, .top])
        XCTAssertNil(area.hitTest(CGPoint(x: 200, y: 200)), "the controls get their clicks")
    }

    func testTheResultAreaTakesTheChosenHeightOnceDragged() {
        let layout = RewritePanelLayout()
        let session = RewriteSession(originalText: "hey can u send the q3 numbers", sourceAppName: "Mail", backend: { nil },
                                     writerName: "", phase: .done("Could you send me the Q3 numbers?"),
                                     lastInstruction: RewriteInstruction(tone: .casual, custom: nil))
        func height() -> CGFloat {
            NSHostingView(rootView: RewritePanelView(session: session, actions: .inert, layout: layout)).fittingSize.height
        }
        let short = height()
        layout.size.resultHeight = 400
        XCTAssertEqual(height(), short, "a short result keeps the panel small")
        layout.keepsResultHeight = true
        XCTAssertGreaterThan(height(), short + 300)
    }

    /// The loading lines go as the text comes. The panel must still know there is a result it can make taller.
    func testTheResultHeightIsKnownAfterStreaming() {
        let session = RewriteSession(originalText: "hey can u send the q3 numbers", sourceAppName: "Mail",
                                     backend: { [backend = SlowRewriteBackend()] in backend }, writerName: "")
        var reported: CGFloat?
        var seen: [CGFloat?] = []
        let view = RewritePanelView(session: session, actions: .inert, onResultHeightChange: { reported = $0; seen.append($0) })
        let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 392, height: 500), styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.alphaValue = 0
        window.setFrameOrigin(CGPoint(x: -30_000, y: -30_000))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }

        XCTAssertNil(reported)
        session.choose(session.presets[0].id)
        for _ in 0..<50 where session.result == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertNotNil(session.result)
        XCTAssertGreaterThan(seen.count, 1, "the loading lines showed first")
        XCTAssertNotNil(reported)
    }
}
