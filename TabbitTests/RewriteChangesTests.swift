import XCTest
@testable import Tabbit

final class RewriteChangesTests: XCTestCase {
    /// "[-old-]" for removed, "{+new+}" for added.
    private func marked(_ segments: [DiffSegment]) -> String {
        segments.map { segment in
            switch segment.kind {
            case .unchanged: return segment.text
            case .removed: return "[-\(segment.text)-]"
            case .added: return "{+\(segment.text)+}"
            }
        }.joined()
    }

    private func shown(_ old: String, _ new: String, file: StaticString = #filePath, line: UInt = #line) throws -> String {
        let changes = try XCTUnwrap(RewriteChanges(from: old, to: new), file: file, line: line)
        // Whatever the marks look like, both texts must still be in there.
        XCTAssertEqual(changes.segments.filter { $0.kind != .added }.map(\.text).joined(), old, file: file, line: line)
        XCTAssertEqual(changes.segments.filter { $0.kind != .removed }.map(\.text).joined(), new, file: file, line: line)
        return marked(RewriteChangesText.runs(changes.segments))
    }

    func testWholeWordsAreCompared() throws {
        XCTAssertEqual(try shown("We agreed to move the launch", "We agreed to push the launch"),
                       "We agreed to [-move-] {+push+} the launch")
        XCTAssertEqual(try shown("support has not been trained", "support hasn't been trained"),
                       "support [-has not-] {+hasn't+} been trained")
        XCTAssertEqual(try shown("It costs 3.5 now", "It costs 3.7 now"), "It costs [-3.5-] {+3.7+} now")
    }

    func testAChangeAtTheStartKeepsTheWordsApart() throws {
        XCTAssertEqual(try shown("I will update it", "I'll update it"), "[-I will-] {+I'll+} update it")
        XCTAssertEqual(try shown("So we go", "we go"), "[-So-] we go")
    }

    func testAddedAndRemovedWords() throws {
        XCTAssertEqual(try shown("a good plan", "a very good plan"), "a {+very+} good plan")
        XCTAssertEqual(try shown("a very good plan", "a good plan"), "a [-very-] good plan")
        XCTAssertEqual(try shown("See you", "See you soon"), "See you {+soon+}")
        XCTAssertEqual(try shown("Really?", "Really!"), "Really[-?-]{+!+}")
    }

    func testNeighbouringTyposStayTwoChanges() throws {
        XCTAssertEqual(try shown("teh cat adn dog", "the cat and dog"), "[-teh-] {+the+} cat [-adn-] {+and+} dog")
    }

    func testARephrasedPassageReadsAsOneChange() throws {
        XCTAssertEqual(try shown("Now one two three the four five six end", "Now red blue green the pink grey black end"),
                       "Now [-one two three the four five six-] {+red blue green the pink grey black+} end")
        XCTAssertEqual(try shown("I will update the plan", "I'll update and share the plan"),
                       "[-I will-] {+I'll+} update {+and share+} the plan", "a word that stayed is not marked for nothing")
    }

    func testLineBreaks() throws {
        XCTAssertEqual(try shown("One.\n\nTwo.", "One. Two."), "One. [-↵-]  Two.")
        XCTAssertEqual(try shown("One. Two.", "One.\n\nTwo."), "One. \n\nTwo.")
        XCTAssertEqual(try shown("a b\nc d", "x y\nz w"), "[-a b ↵ c d-] {+x y\nz w+}")
    }

    func testNothingChanged() throws {
        let changes = try XCTUnwrap(RewriteChanges(from: "  Same text.\n", to: "Same text."))
        XCTAssertTrue(changes.isEmpty, "white space around the selection is kept when replacing, so it is no change")
        XCTAssertFalse(changes.isMostlyNew)
    }

    func testMostlyNew() throws {
        XCTAssertTrue(try XCTUnwrap(RewriteChanges(from: "hey can u send the numbers", to: "Could you share those figures?")).isMostlyNew)
        XCTAssertFalse(try XCTUnwrap(RewriteChanges(from: "I will send the numbers", to: "I'll send the numbers")).isMostlyNew)
    }

    func testEmptyTexts() throws {
        XCTAssertEqual(try shown("", "new"), "{+new+}")
        XCTAssertEqual(try shown("old", ""), "[-old-]")
        XCTAssertTrue(try XCTUnwrap(RewriteChanges(from: "", to: "")).isEmpty)
    }

    func testTextsTooLongToCompare() {
        let old = (0..<3_000).map { "a\($0)" }.joined(separator: " ")
        let new = (0..<3_000).map { "b\($0)" }.joined(separator: " ")
        XCTAssertNil(RewriteChanges(from: old, to: new))
        XCTAssertNotNil(RewriteChanges(from: old, to: old + " more"), "what stayed at the start and end does not count")
    }

    func testVoiceOverSaysWhatChanged() throws {
        let changes = try XCTUnwrap(RewriteChanges(from: "We move it", to: "We push it"))
        XCTAssertEqual(RewriteChangesText.spoken(changes), "We [removed: move] [added: push] it")
    }
}
