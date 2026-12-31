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

    // MARK: The first letter of the line

    func testTheFirstLetterOfTheCaretsParagraph() {
        func letter(_ before: String, caret: Int, isTruncated: Bool = false) -> Range<Int>? {
            AXFocusReader.firstLetterOfLine(before: before, caret: caret, isTruncated: isTruncated)
        }
        XCTAssertEqual(letter("Please", caret: 6), 0..<1)
        XCTAssertEqual(letter("Hi 🐰\nPlease", caret: 12), 6..<7, "counted in UTF-16")
        XCTAssertEqual(letter("One\nTwo", caret: 5000, isTruncated: true), 4997..<4998)
        XCTAssertNil(letter("Please", caret: 5000, isTruncated: true), "the paragraph starts before the text that was read")
        XCTAssertNil(letter("One\n", caret: 4), "nothing on the line")
        XCTAssertNil(letter("", caret: 0))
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

    func testAnEmptyLineOverrulesACaretRememberedOnAnotherLine() {
        // Chrome, measured: Down from the end of a paragraph (caret at 737, 372) to the empty line under it.
        let empty = TextRun(frame: CGRect(x: 177, y: 391, width: 600, height: 18), before: "", after: "")
        XCTAssertTrue(empty.rulesOut(CGRect(x: 737, y: 372, width: 1, height: 18)))
        XCTAssertTrue(empty.rulesOut(CGRect(x: 177, y: 410, width: 1, height: 18)), "a line further down")
        // The first letter typed there: the remembered caret is on that line and further along it.
        XCTAssertFalse(empty.rulesOut(CGRect(x: 186, y: 391, width: 1, height: 18)))
        XCTAssertFalse(empty.rulesOut(CGRect(x: 186, y: 389, width: 1, height: 22)), "another height, same line")
        // A piece with text says nothing about the line the caret is on.
        let text = TextRun(frame: CGRect(x: 177, y: 391, width: 600, height: 18), before: "ab", after: "")
        XCTAssertFalse(text.rulesOut(CGRect(x: 737, y: 372, width: 1, height: 18)))
    }

    func testAnEmptyListItemHasItsCaretAfterTheBullet() {
        // Chrome, measured: Down from the end of a paragraph (caret at 452, 194) to an empty bullet at 217, 229.
        let frame = CGRect(x: 217, y: 229, width: 400, height: 18)
        let item = TextRun.emptyListItem(frame: frame, bullet: CGRect(x: 199, y: 229, width: 18, height: 18), marker: "• ")
        XCTAssertTrue(item.isEmptyLine)
        XCTAssertEqual(item.frame, frame, "the bullet hangs in the margin")
        XCTAssertTrue(item.rulesOut(CGRect(x: 452, y: 194, width: 1, height: 18)))
        XCTAssertEqual(TextRun.emptyListItem(frame: frame, bullet: nil, marker: "").frame, frame)
    }

    /// `list-style-position: inside`: the bullet is part of the line, and the text starts one font size after it.
    /// The boxes and the places of the first letter are the ones measured in Chrome 159.
    func testAnEmptyListItemWithItsBulletInsideHasItsCaretWhereTheTextStarts() throws {
        func caret(_ marker: String, _ bullet: CGRect, line: CGRect) throws -> CGFloat {
            let item = TextRun.emptyListItem(frame: line, bullet: bullet, marker: marker)
            XCTAssertEqual(item.frame.maxX, line.maxX)
            XCTAssertEqual(item.frame.height, line.height)
            return try XCTUnwrap(resolver().runAnchor(item, measure: measure)).rect.minX
        }
        let line = CGRect(x: 171, y: 400, width: 460, height: 20)
        // With a space in editors that keep white space (`pre-wrap`): the same box, and the same gap after it.
        for marker in ["•", "◦", "■", "• ", "◦ "] {
            XCTAssertEqual(try caret(marker, CGRect(x: 171, y: 401, width: 6, height: 18), line: line), 192.5, accuracy: 1)
        }
        // 13 px, 28 px, and 16 px at 200%: the font size the app gives is not zoomed, the box is.
        XCTAssertEqual(try caret("•", CGRect(x: 171, y: 402, width: 5, height: 15), line: line), 188.5, accuracy: 1)
        XCTAssertEqual(try caret("•", CGRect(x: 171, y: 402, width: 9, height: 32),
                                 line: CGRect(x: 171, y: 400, width: 460, height: 36)), 208, accuracy: 1)
        XCTAssertEqual(try caret("•", CGRect(x: 233, y: 402, width: 10, height: 36),
                                 line: CGRect(x: 233, y: 400, width: 400, height: 40)), 275, accuracy: 1)
        // A centred bullet is somewhere on the line, and the text still follows it.
        XCTAssertEqual(try caret("•", CGRect(x: 440, y: 401, width: 6, height: 18), line: line), 461.8, accuracy: 1)
        // A number has only a space after it, and a marker of the page's own may have nothing.
        XCTAssertEqual(try caret("2.", CGRect(x: 171, y: 401, width: 14, height: 18), line: line), 185)
        XCTAssertEqual(try caret(">>", CGRect(x: 171, y: 401, width: 19, height: 18), line: line), 190)
        // Never past the end of a narrow line.
        XCTAssertEqual(try caret("•", CGRect(x: 171, y: 401, width: 6, height: 18),
                                 line: CGRect(x: 171, y: 400, width: 12, height: 20)), 183)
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
        // After bold text or a link a short piece can start late on one line and end early on the next: its frame is as
        // wide as the editor. The end of the frame is far from the caret then.
        XCTAssertEqual(run(CGRect(x: 49, y: 346, width: 600, height: 42), before: String(repeating: "a", count: 28)),
                       CaretAnchor(rect: CGRect(x: 49, y: 346, width: 1, height: 42), source: .elementFrame))
        // Too tall to say where in it, or scrolled out of the editor.
        XCTAssertNil(run(CGRect(x: 49, y: 346, width: 592, height: 130), before: text))
        XCTAssertNil(run(CGRect(x: 49, y: 700, width: 592, height: 37), before: text))
        XCTAssertNil(run(CGRect(x: 49, y: 700, width: 592, height: 18), before: "abc"))
    }

    func testAFieldWithoutGeometryMayUseItsFrame() {
        XCTAssertTrue(AXFocusReader.allowsFieldFrameAnchor(bundleID: "com.google.Chrome", fieldLength: 5, hasNoGeometry: true))
        XCTAssertFalse(AXFocusReader.allowsFieldFrameAnchor(bundleID: "com.google.Chrome", fieldLength: 5, isReadable: false,
                                                            hasNoGeometry: true))
        XCTAssertNil(resolver().elementAnchor(lineHeight: 20), "a tall one still gets nothing")
    }

    // MARK: Asking the app again

    func testAnAppIsAskedOnceWhileNothingIsMissing() {
        var requests = WebAccessibilityRequests()
        XCTAssertTrue(requests.shouldAsk(7, family: .chromiumBrowser, isMissing: false, now: 100))
        requests.didAsk(7, isLost: false, now: 100)
        XCTAssertFalse(requests.shouldAsk(7, family: .chromiumBrowser, isMissing: false, now: 10_000))
        XCTAssertTrue(requests.shouldAsk(8, family: .chromiumBrowser, isMissing: false, now: 100), "per process")
        requests.forget(7)
        XCTAssertTrue(requests.shouldAsk(7, family: .chromiumBrowser, isMissing: false, now: 101))
    }

    /// Chromium starts its two seconds over with every request, so asking on each keystroke would never switch it on.
    func testAMissingGeometryIsAskedForAgainButNotOnEveryKeystroke() {
        var requests = WebAccessibilityRequests()
        requests.didAsk(7, isLost: false, now: 100)
        XCTAssertTrue(requests.isSwitchingOn(7, now: 102))
        XCTAssertFalse(requests.shouldAsk(7, family: .chromiumBrowser, isMissing: true, now: 102))
        XCTAssertTrue(requests.shouldAsk(7, family: .chromiumBrowser, isMissing: true, now: 105))
        XCTAssertFalse(requests.isSwitchingOn(7, now: 105))
        requests.didAsk(7, isLost: false, now: 105)
        XCTAssertFalse(requests.shouldAsk(7, family: .chromiumBrowser, isMissing: true, now: 114))
        XCTAssertTrue(requests.shouldAsk(7, family: .chromiumBrowser, isMissing: true, now: 115), "the gap doubles while it does not help")
        XCTAssertEqual(requests.requests[7]?.count, 2)
        for _ in 0..<20 { requests.didAsk(7, isLost: false, now: 200) }
        XCTAssertEqual(requests.requests[7]?.gap, WebAccessibilityRequests.longestGap)
        requests.didWork(7)
        XCTAssertTrue(requests.shouldAsk(7, family: .chromiumBrowser, isMissing: true, now: 205), "a caret in between starts over")
    }

    func testARequestTheAppWasTooBusyForIsRepeated() {
        var requests = WebAccessibilityRequests()
        requests.didAsk(7, isLost: true, now: 100)
        XCTAssertFalse(requests.shouldAsk(7, family: .chromiumBrowser, isMissing: true, now: 100.4))
        XCTAssertTrue(requests.shouldAsk(7, family: .chromiumBrowser, isMissing: false, now: 100.5), "a starting browser takes none")
        XCTAssertFalse(requests.shouldAsk(7, family: .electron, isMissing: true, now: 101), "it may have taken it late")
        requests.didAsk(7, isLost: true, now: 100.5)
        XCTAssertFalse(requests.shouldAsk(7, family: .chromiumBrowser, isMissing: false, now: 101.4), "twice as long")
        XCTAssertTrue(requests.shouldAsk(7, family: .chromiumBrowser, isMissing: false, now: 101.5))
        requests.didAsk(7, isLost: false, now: 105)
        XCTAssertFalse(requests.shouldAsk(7, family: .chromiumBrowser, isMissing: false, now: 1000))

        requests.didAsk(7, isLost: true, now: 2000)
        requests.didWork(7)
        XCTAssertFalse(requests.shouldAsk(7, family: .chromiumBrowser, isMissing: false, now: 3000), "a caret shows it was taken")
    }

    /// Asked again on its own, a starting browser is ready sooner than when the first key asks.
    func testALostRequestSaysWhenItIsDueAgain() {
        var requests = WebAccessibilityRequests()
        XCTAssertNil(requests.lostRequestWait(7, family: .chromiumBrowser, now: 100), "not asked yet")
        requests.didAsk(7, isLost: true, now: 100)
        XCTAssertEqual(requests.lostRequestWait(7, family: .chromiumBrowser, now: 100.25), 0.25)
        XCTAssertNil(requests.lostRequestWait(7, family: .electron, now: 100.25), "never without proof")
        requests.didAsk(7, isLost: true, now: 100.5)
        XCTAssertEqual(requests.lostRequestWait(7, family: .chromiumBrowser, now: 100.5), 1)
        requests.didAsk(7, isLost: false, now: 101.5)
        XCTAssertNil(requests.lostRequestWait(7, family: .chromiumBrowser, now: 101.5), "taken")
    }

    /// Every Tabbit update restarts it while VS Code stays open. A second request there reads as a screen reader.
    func testAnAppAskedBeforeARestartIsRemembered() throws {
        let suite = "AskedElectronAppsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var started: [pid_t: TimeInterval] = [7: 1000.25, 8: 2000]
        func afterARestart() -> AskedElectronApps { AskedElectronApps(defaults: defaults, startTime: { started[$0] }) }

        XCTAssertFalse(afterARestart().contains(7))
        for lost in [AXError.cannotComplete, .attributeUnsupported, .notImplemented] {
            afterARestart().didAsk(7, answer: lost)
            XCTAssertFalse(afterARestart().contains(7), "it may not have taken the request")
        }
        afterARestart().didAsk(7, answer: .success)
        XCTAssertTrue(afterARestart().contains(7))
        XCTAssertFalse(afterARestart().contains(8), "per process")

        started[7] = 3000
        XCTAssertFalse(afterARestart().contains(7), "the app was restarted, or another one got its number")
        afterARestart().didAsk(8, answer: .success)
        XCTAssertEqual(defaults.dictionary(forKey: AskedElectronApps.key)?.keys.sorted(), ["8"], "apps that quit are dropped")

        started[8] = nil
        XCTAssertFalse(afterARestart().contains(8))
        afterARestart().didAsk(9, answer: .success)
        XCTAssertFalse(afterARestart().contains(9), "no start time, nothing to tell it apart by")
    }

    func testAProcessHasOneStartTime() throws {
        let start = try XCTUnwrap(AskedElectronApps.startTime(of: getpid()))
        XCTAssertEqual(AskedElectronApps.startTime(of: getpid()), start)
        XCTAssertLessThan(start, Date().timeIntervalSince1970)
        XCTAssertGreaterThan(start, Date().timeIntervalSince1970 - 86_400)
        XCTAssertNil(AskedElectronApps.startTime(of: -1))
    }

    /// VS Code switches to its screen reader mode when it is asked while its accessibility is already on.
    func testAnElectronAppIsNotAskedAgainWithoutProof() {
        var requests = WebAccessibilityRequests()
        XCTAssertTrue(requests.shouldAsk(7, family: .electron, isMissing: false, now: 100))
        requests.didAsk(7, isLost: true, now: 100)
        XCTAssertFalse(requests.shouldAsk(7, family: .electron, isMissing: false, now: 1000), "it may have taken it late")
        XCTAssertTrue(requests.shouldAsk(7, family: .electron, isMissing: true, now: 1000))

        func isOff(_ family: AppFamily, _ run: TextRun? = nil, hadCaret: Bool = false) -> Bool {
            AXFocusReader.isGeometryOff(family: family, run: run, hadCaret: hadCaret, pageHasTextBoxes: { nil })
        }
        let box = CGRect(x: 49, y: 401, width: 200, height: 19)
        XCTAssertFalse(isOff(.electron), "it may be a code editor's hidden input, which never has boxes")
        XCTAssertFalse(isOff(.electron, TextRun(frame: box, before: "", after: "")))
        XCTAssertFalse(isOff(.electron, TextRun(frame: CGRect(x: 49, y: 401, width: 0, height: 0), before: "ab", after: "")))
        XCTAssertTrue(isOff(.electron, TextRun(frame: box, before: "ab", after: "")))
        XCTAssertTrue(isOff(.electron, hadCaret: true))
        XCTAssertTrue(isOff(.chromiumBrowser))
        XCTAssertFalse(isOff(.native, TextRun(frame: box, before: "ab", after: ""), hadCaret: true))
    }

    /// A plain text area is one element, so nothing about it says why it has no boxes. The rest of its page does. The
    /// boxes are the ones VS Code 1.151 answered, in its search box and its editor.
    func testAPlainTextAreaIsOffWhenItsWholePageHasNoBoxes() {
        func isOff(_ family: AppFamily = .electron, page: Bool?) -> Bool {
            AXFocusReader.isGeometryOff(family: family, run: nil, hadCaret: false, pageHasTextBoxes: { page })
        }
        XCTAssertTrue(isOff(page: false), "switched off before Tabbit started, so no caret was seen")
        XCTAssertFalse(isOff(page: true), "a code editor's hidden input: only its own boxes are missing")
        XCTAssertFalse(isOff(page: nil), "nothing to tell by")
        XCTAssertFalse(isOff(.native, page: false))

        // Asking the page costs calls while the user types, so only when nothing else tells.
        let laidOut = TextRun(frame: CGRect(x: 49, y: 401, width: 200, height: 19), before: "ab", after: "")
        let cases: [(AppFamily, TextRun?, Bool)] = [
            (.electron, laidOut, false), (.electron, nil, true), (.native, nil, false), (.chromiumBrowser, nil, false),
        ]
        for (family, run, hadCaret) in cases {
            _ = AXFocusReader.isGeometryOff(family: family, run: run, hadCaret: hadCaret, pageHasTextBoxes: {
                XCTFail("asked the page for \(family)")
                return nil
            })
        }

        let icon = CGRect(x: 649, y: 202, width: 16, height: 16), label = CGRect(x: 1195, y: 203, width: 39, height: 14)
        let empty = CGRect(x: 300, y: 191, width: 0, height: 0)
        func hasBoxes(_ texts: [(frame: CGRect?, box: CGRect?)]) -> Bool? { AXElement.hasTextBoxes(texts) }
        XCTAssertEqual(hasBoxes([(icon, empty), (label, empty)]), false)
        XCTAssertEqual(hasBoxes([(icon, icon), (label, CGRect(x: 1195, y: 203, width: 8, height: 14))]), true)
        XCTAssertEqual(hasBoxes([(icon, empty), (label, label)]), true, "one box is enough: it is one switch for the app")
        XCTAssertNil(hasBoxes([]))
        XCTAssertNil(hasBoxes([(empty, empty), (nil, empty)]), "not laid out, so it has no box either way")
        XCTAssertNil(hasBoxes([(icon, nil)]), "no answer")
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

    func testAnAppThatIsTooSlowIsNotReportedAsUnsupported() {
        var slow = CaretTrace()
        slow.note(.marker, .miss(isTimedOut: true, otherwise: .unsupported))
        slow.note(.line, .miss(isTimedOut: true, otherwise: .unusable))
        XCTAssertEqual(slow.summary, "marker timed out; line timed out")
        var other = CaretTrace()
        other.note(.marker, .miss(isTimedOut: false, otherwise: .unsupported))
        other.note(.line, .miss(isTimedOut: false, otherwise: .unusable))
        XCTAssertEqual(other.summary, "marker not supported; line not usable")
    }

    func testNoGeometryMeansEveryBoxIsEmpty() {
        func trace(marker: CGRect, character: CGRect) -> CaretTrace {
            var trace = CaretTrace()
            trace.note(.marker, rect: marker, error: .success, shape: .caret, resolver: resolver())
            trace.note(.markerCharacter, rect: character, error: .success, shape: .character, resolver: resolver())
            return trace
        }
        let empty = CGRect(x: 22, y: 139, width: 0, height: 0)
        XCTAssertTrue(trace(marker: empty, character: empty).hasNoGeometry)
        XCTAssertFalse(trace(marker: empty, character: CGRect(x: 262, y: 401, width: 9, height: 19)).hasNoGeometry)
        // The box of an empty line, or of the line beside a mention.
        XCTAssertFalse(trace(marker: CGRect(x: 49, y: 383, width: 600, height: 18), character: empty).hasNoGeometry)
        XCTAssertFalse(CaretTrace().hasNoGeometry)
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
