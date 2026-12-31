import AppKit
import SwiftUI
import XCTest
@testable import Tabbit

/// Which text field of the rewrite panel has the keyboard while an instruction is saved as a preset. A field that
/// misses its focus lets the next keys, and Return, do something else. The window is see-through and far off every screen.
@MainActor
final class RewritePanelFocusTests: XCTestCase {
    /// SwiftUI only moves the focus in a key window; this one says it is, without taking the keyboard from anyone.
    private final class KeyPanel: NSPanel {
        override var isKeyWindow: Bool { true }
        override var canBecomeKey: Bool { true }
    }

    private struct Panel {
        let window: NSWindow
        let session: RewriteSession
        /// Follows the first responder like the real panel, for the caret.
        let controller: RewritePanelController
    }

    private func makePanel() -> Panel {
        let session = RewriteSession(originalText: "hey can u send the q3 numbers", sourceAppName: "Mail", backend: { nil },
                                     writerName: "", phase: .done("Could you send me the Q3 numbers?"),
                                     lastInstruction: RewriteInstruction(tone: .casual, custom: nil))
        let window = KeyPanel(contentRect: CGRect(x: 0, y: 0, width: RewritePanelSize.standard.width, height: 400),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: RewritePanelView(session: session, actions: .inert))
        // SwiftUI ignores clicks in a window that is not ordered in.
        window.alphaValue = 0
        window.setFrameOrigin(CGPoint(x: -30_000, y: -30_000))
        window.orderFrontRegardless()
        addTeardownBlock { @MainActor in window.orderOut(nil) }
        let controller = RewritePanelController()
        controller.followFirstResponder(of: window, for: session)
        let panel = Panel(window: window, session: session, controller: controller)
        settle()
        return panel
    }

    /// Runs the run loop like the app does. Awaiting instead hid a focus that was asked for too early.
    private func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }

    /// The same, with more time on a busy Mac for a text field to have the keyboard and its caret.
    private func settleOnCaret(in panel: Panel) {
        settle()
        for _ in 0..<20 where (panel.window.firstResponder as? NSTextView)?.selectedRange().length != 0 { settle() }
    }

    /// Types into whatever has the keyboard, like the user would.
    private func type(_ text: String, in panel: Panel) {
        (panel.window.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        settle()
    }

    private func pressReturn(in panel: Panel) {
        (panel.window.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        settle()
    }

    /// "Make it rhyme" is typed and the name row is open.
    private func makeNamingPanel() -> Panel {
        let panel = makePanel()
        panel.session.typeIntoInstruction("M")
        settleOnCaret(in: panel)
        type("ake it rhyme", in: panel)
        XCTAssertEqual(panel.session.customInstruction, "Make it rhyme")
        clickSaveAsPreset(in: panel)
        XCTAssertTrue(panel.session.isNamingPreset, "the click hit the button")
        return panel
    }

    /// A real click: the focus behaves differently when the name row opens without one. The button is 7 points right of
    /// the instruction, the only text field so far, and 20 wide.
    private func clickSaveAsPreset(in panel: Panel) {
        guard let content = panel.window.contentView, let field = Self.textFields(in: content).first else {
            return XCTFail("no instruction field")
        }
        let frame = field.convert(field.bounds, to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: CGPoint(x: frame.maxX + 17, y: frame.midY), modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.window.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return XCTFail("no event") }
            panel.window.sendEvent(event)
        }
        settle()
    }

    private static func textFields(in view: NSView) -> [NSTextField] {
        (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap { textFields(in: $0) }
    }

    func testNamingAPresetTakesTheKeyboard() {
        // A focus that comes too early or too late is a matter of luck, so more than one try, here and below.
        for _ in 0..<5 {
            let panel = makeNamingPanel()
            type("Poem", in: panel)
            XCTAssertEqual(panel.session.presetName, "Poem")
            XCTAssertEqual(panel.session.customInstruction, "Make it rhyme", "the name never lands in the instruction")
        }
    }

    func testAfterSavingReturnRunsTheInstruction() {
        for _ in 0..<5 {
            let panel = makeNamingPanel()
            type("Poem", in: panel)
            pressReturn(in: panel)
            XCTAssertTrue(panel.session.showsPresetSaved)
            assertTheInstructionHasTheKeyboard(panel)
        }
    }

    func testAfterCancellingReturnRunsTheInstruction() {
        for _ in 0..<5 {
            let panel = makeNamingPanel()
            type("Poem", in: panel)
            panel.session.cancelNamingPreset()
            assertTheInstructionHasTheKeyboard(panel)
        }
    }

    /// Typing goes on at the end of the instruction, and Return runs it instead of replacing the selection.
    private func assertTheInstructionHasTheKeyboard(_ panel: Panel, line: UInt = #line) {
        settleOnCaret(in: panel)
        XCTAssertTrue(panel.window.firstResponder is NSText, line: line)
        type(" 2", in: panel)
        XCTAssertEqual(panel.session.customInstruction, "Make it rhyme 2", line: line)
        pressReturn(in: panel)
        XCTAssertEqual(panel.session.lastInstruction, RewriteInstruction(tone: nil, custom: "Make it rhyme 2"), line: line)
    }
}
