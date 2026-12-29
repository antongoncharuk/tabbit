import XCTest
@testable import Tabbit

/// The caret in web editors with several paragraphs. The values and ranges are what Obsidian 1.15 and Chrome 159 gave
/// for them on macOS 27.
final class InputWebTextPositionTests: XCTestCase {
    /// `|` marks the caret (or both ends of a selection) in the result.
    private func read(_ value: String, _ range: Range<Int>, startOfText: Bool = false) -> String? {
        let text = Array(leavingOutBreaks(value).utf16)
        return mark(value, AXFocusReader.webSelection(
            range, in: value, textUpTo: { String(decoding: text.prefix($0), as: UTF16.self) }, isAtStartOfText: { startOfText }))
    }

    /// Chromium's own count: `¶` in a test value is a break between paragraphs, which only `AXValue` has.
    private func leavingOutBreaks(_ value: String) -> String { paragraphs[value] ?? value }
    private var paragraphs: [String: String] = [:]

    private func page(_ text: String) -> String {
        let value = text.replacingOccurrences(of: "¶", with: "\n")
        paragraphs[value] = text.replacingOccurrences(of: "¶", with: "")
        return value
    }

    private func mark(_ value: String, _ range: Range<Int>?) -> String? {
        guard let range else { return nil }
        let units = Array(value.utf16)
        func part(_ range: Range<Int>) -> String { String(decoding: units[range], as: UTF16.self) }
        let selected = range.isEmpty ? "" : part(range) + "|"
        return part(0..<range.lowerBound) + "|" + selected + part(range.upperBound..<units.count)
    }

    func testTheCaretIsWhereTheUserTypes() {
        let value = page("Hello Anna,¶I was wondering if you¶could look at this.¶Thanks a lot")
        XCTAssertEqual(read(value, 33..<33), "Hello Anna,\nI was wondering if you|\ncould look at this.\nThanks a lot")
        XCTAssertEqual(read(value, 64..<64), "Hello Anna,\nI was wondering if you\ncould look at this.\nThanks a lot|")
        XCTAssertEqual(read(value, 13..<13), "Hello Anna,\nI |was wondering if you\ncould look at this.\nThanks a lot")
    }

    func testObsidianNoteWithBullets() {
        let value = page("2. Second step of the plan¶I was wondering if you¶\u{200B}¶-¶\u{200B} ¶a new point here¶\u{200B}¶-¶\u{200B} ¶second point")
        let end = leavingOutBreaks(value).utf16.count
        XCTAssertEqual(value.utf16.count - end, 9)
        XCTAssertEqual(read(value, end..<end), value + "|")
    }

    func testStartOfALineAndEndOfTheOneBefore() {
        let value = page("Hello Anna,¶I was wondering if you")
        XCTAssertEqual(read(value, 11..<11), "Hello Anna,|\nI was wondering if you")
        XCTAssertEqual(read(value, 11..<11, startOfText: true), "Hello Anna,\n|I was wondering if you")
    }

    func testAnEmptyLineIsALineStart() throws {
        let value = page("could look at this.¶")
        XCTAssertEqual(read(value, 19..<19, startOfText: true), "could look at this.\n|")
    }

    func testBreaksThatBothCountsHaveStay() {
        // Shift-Return, or a plain text area.
        let value = "Hello Anna,\n\nI was wondering if you\ncould look"
        XCTAssertEqual(read(value, 35..<35), "Hello Anna,\n\nI was wondering if you|\ncould look")
        // One of each: an empty paragraph has a break of its own.
        XCTAssertEqual(read(page("Thanks\n¶x"), 8..<8), "Thanks\n\nx|")
    }

    func testASelectionStartsAtItsFirstCharacter() {
        let value = page("Hello Anna,¶I was wondering if you¶could look at this.¶Thanks a lot")
        XCTAssertEqual(read(value, 13..<26), "Hello Anna,\nI |was wondering| if you\ncould look at this.\nThanks a lot")
        XCTAssertEqual(read(value, 17..<58), "Hello Anna,\nI was |wondering if you\ncould look at this.\nThanks| a lot")
        XCTAssertEqual(read(value, 11..<33), "Hello Anna,\n|I was wondering if you|\ncould look at this.\nThanks a lot")
    }

    func testTextThatDoesNotFitGivesNothing() {
        XCTAssertNil(WebTextPosition.selection(5..<5, of: "Hallo", in: "Hello"))
        XCTAssertNil(WebTextPosition.selection(6..<6, of: "Hello!", in: "Hello"))
        XCTAssertNil(WebTextPosition.selection(5..<5, of: "Hell", in: "Hello"))
        // Only line breaks may be missing.
        XCTAssertNil(WebTextPosition.selection(4..<4, of: "ab c", in: "ab  xc"))
    }

    func testAnAppThatGivesNoTextUpToTheCaretIsNotGuessedAt() {
        // Too slow, or a Backspace came between the reads. The place would be wrong by a character for each paragraph.
        for answer in [nil, ""] {
            func place(_ value: String, _ range: Range<Int>) -> Range<Int>? {
                AXFocusReader.webSelection(range, in: value, textUpTo: { _ in answer }, isAtStartOfText: { false })
            }
            XCTAssertNil(place("Hello Anna,\nI was wondering", 25..<25))
            XCTAssertNil(place("Hello", 6..<6), "past the end")
            // One line, or the first of several: right as it is.
            XCTAssertEqual(place("Hello Anna", 10..<10), 10..<10)
            XCTAssertEqual(place("Hello Anna,\nI was wondering", 5..<5), 5..<5)
        }
    }

    func testTheNextLineIsOnlyAskedForAtALineEnd() {
        let value = page("Hello Anna,¶I was wondering if you")
        _ = AXFocusReader.webSelection(13..<13, in: value, textUpTo: { _ in "Hello Anna,I " }, isAtStartOfText: {
            XCTFail("two round trips on every key")
            return true
        })
    }

    func testEmojiCountAsUTF16() {
        let value = page("Party 🎉¶see you 👋🏽 soon")
        XCTAssertEqual(read(value, 8..<8), "Party 🎉|\nsee you 👋🏽 soon")
        XCTAssertEqual(read(value, 21..<21), "Party 🎉\nsee you 👋🏽 |soon")
    }

    func testAnEmptyBulletInObsidianIsALineStart() {
        // The line holds a space without width.
        XCTAssertEqual(RequestGate.modelRejection(prefix: "Call the supplier\n-\n\u{200B} "), .lineStart)
        XCTAssertEqual(RequestGate.modelRejection(prefix: "\u{200B} Call "), .tooShort)
    }
}
