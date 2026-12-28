import AppKit
import ApplicationServices
import XCTest
@testable import Tabbit

/// Chromium and Electron editors that give a field's text but no caret box: empty lines, and apps whose text
/// geometry was switched off. The boxes are the ones Chrome 159 and Obsidian answered.
final class InputCaretRecoveryTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 1200)
    private let field = CGRect(x: 42, y: 339, width: 614, height: 274)
    /// Every character as wide as every other, in another font than the app's.
    private let measure: (String) -> CGFloat = { CGFloat($0.count) * 9 }

    private func resolver(fontSize: CGFloat? = 16) -> CaretRectResolver {
        CaretRectResolver(screens: [screen], fieldFrame: field, fontSize: fontSize)
    }

    private func run(_ frame: CGRect, before: String = "", after: String = "", fontSize: CGFloat? = 16) -> CaretAnchor? {
        resolver(fontSize: fontSize).runAnchor(TextRun(frame: frame, before: before, after: after), measure: measure)
    }

    // MARK: The piece of text around the caret

    func testAnEmptyLineHasItsCaretAtItsStart() {
        let line = CGRect(x: 49, y: 383, width: 600, height: 18)
        // The box Chromium gives for the caret there is the whole line, which is no caret.
        XCTAssertEqual(resolver().rejection(of: line, shape: .caret), .tooWide)
        XCTAssertEqual(run(line), CaretAnchor(rect: CGRect(x: 49, y: 383, width: 1, height: 18), source: .line))
        XCTAssertEqual(run(line, fontSize: nil)?.rect.minX, 49)
        XCTAssertNil(run(CGRect(x: 49, y: 383, width: 600, height: 110)), "taller than a line")
        XCTAssertNil(run(field), "the editor itself")
    }

    func testACaretInAOneLinePieceIsAsFarAlongAsItsText() {
        let frame = CGRect(x: 49, y: 401, width: 200, height: 19)
        let end = run(frame, before: "lorem ipsum")
        XCTAssertEqual(end, CaretAnchor(rect: CGRect(x: 249, y: 401, width: 1, height: 19), source: .line))
        // A quarter of the text is before the caret, whatever the measuring font says it is wide.
        XCTAssertEqual(run(frame, before: "ab", after: "cdefgh")?.rect.minX, 99)
        XCTAssertEqual(run(frame, after: "abcd")?.rect.minX, 49)
        // Never drawn as grey text on the line: only exact carets are.
        XCTAssertEqual(end?.source.isPrecise, false)
    }

    func testAShortParagraphIsAnchoredAsAWhole() {
        // 150 characters over two lines: which line the caret is on is not known.
        let text = String(repeating: "a", count: 150)
        let frame = CGRect(x: 49, y: 346, width: 592, height: 37)
        XCTAssertEqual(run(frame, before: text),
                       CaretAnchor(rect: CGRect(x: 49, y: 346, width: 1, height: 37), source: .elementFrame))
        XCTAssertEqual(run(frame, before: text, fontSize: nil)?.source, .elementFrame)
        // The same height at 200% zoom is one line: its text is only half as wide at the unzoomed size.
        XCTAssertEqual(run(frame, before: String(repeating: "a", count: 33))?.source, .line)
        // Too tall to say where in it, or scrolled out of the editor.
        XCTAssertNil(run(CGRect(x: 49, y: 346, width: 592, height: 130), before: text))
        XCTAssertNil(run(CGRect(x: 49, y: 700, width: 592, height: 37), before: text))
        XCTAssertNil(run(CGRect(x: 49, y: 700, width: 592, height: 18), before: "abc"))
    }

    // MARK: Trace

    func testTheTraceSaysHowEachLookupEnded() {
        var trace = CaretTrace()
        XCTAssertEqual(trace.summary, "none")
        let resolver = resolver()
        XCTAssertFalse(trace.note(.range, rect: CGRect(x: 0, y: 1182, width: 0, height: 0), error: .success,
                                  shape: .caret, resolver: resolver))
        XCTAssertFalse(trace.note(.marker, rect: CGRect(x: 49, y: 383, width: 600, height: 18), error: .success,
                                  shape: .caret, resolver: resolver))
        XCTAssertFalse(trace.note(.markerCharacter, rect: nil, error: .cannotComplete, shape: .character, resolver: resolver))
        trace.note(.line, .noAnswer(AXError.noValue.rawValue))
        trace.note(.textRun, .found(CGSize(width: 600, height: 18)))
        // The first answer decided; a later check of the same lookup does not replace it.
        XCTAssertTrue(trace.note(.range, rect: CGRect(x: 50, y: 383, width: 0, height: 18), error: .success,
                                 shape: .caret, resolver: resolver))
        XCTAssertEqual(trace.summary, "range 0x0 no height; marker 600x18 too wide; marker character timed out; "
                       + "line no answer (-25212); text run 600x18 found")
        var odd = CaretTrace()
        odd.note(.range, .rejected(.invalid, CGSize(width: CGFloat.infinity, height: -.greatestFiniteMagnitude)))
        XCTAssertEqual(odd.summary, "range ?x? not a rect")
    }

    func testEachRuleNamesItsReason() {
        let resolver = resolver()
        XCTAssertNil(resolver.rejection(of: CGRect(x: 267, y: 383, width: 0, height: 18), shape: .caret))
        let cases: [(CGRect, CaretRectResolver.Shape, CaretRectResolver.Rejection)] = [
            (CGRect(x: 0, y: 1182, width: 0, height: 0), .caret, .noHeight),
            (CGRect(x: 100, y: 383, width: 1, height: 3), .caret, .tooLow),
            (CGRect(x: 100, y: 383, width: 1, height: 230), .caret, .tooTall),
            (CGRect(x: 0, y: 0, width: 1, height: 18), .caret, .atOrigin),
            (CGRect(x: 49, y: 383, width: 600, height: 37), .character, .tooWide),
            (CGRect(x: 5000, y: 383, width: 1, height: 18), .caret, .offScreen),
            (field, .tab, .tooTall),
            (CGRect(x: 100, y: 1053, width: 1, height: 18), .caret, .outsideField),
            (CGRect(x: 100, y: CGFloat.nan, width: 1, height: 18), .caret, .invalid),
        ]
        for (rect, shape, reason) in cases {
            XCTAssertEqual(resolver.rejection(of: rect, shape: shape), reason, "\(rect)")
        }
        let small = CGRect(x: 100, y: 200, width: 600, height: 30)
        XCTAssertEqual(CaretRectResolver(screens: [screen], fieldFrame: small).rejection(of: small, shape: .line), .wholeField)
    }
}
