import XCTest
@testable import Tabbit

@MainActor
final class DoubledWordTests: XCTestCase {
    private func fix(_ prefix: String, declined: Set<String> = []) -> TypoFix? {
        TypoTrigger.candidate(prefix: prefix, suffix: "").flatMap {
            DoubledWord.match($0, prefix: prefix, declined: declined)?.fix
        }
    }

    func testLeavesTheWordOnce() {
        XCTAssertEqual(fix("I went to the the "), TypoFix(original: "the the ", corrected: "the "))
        XCTAssertEqual(fix("The the "), TypoFix(original: "The the ", corrected: "The "))
        XCTAssertEqual(fix("Ich habe und und "), TypoFix(original: "und und ", corrected: "und "))
        XCTAssertEqual(fix("(the the "), TypoFix(original: "the the ", corrected: "the "))
    }

    func testLeavesWordsAloneThatMayStandTwice() {
        for text in ["I know that that ", "She had had ", "Die, die die ", "Ich weiss, dass sie sie ", "Nous nous ", "very very ",
                     "bathe the ", "the, the ", "the\nthe ", "the The ", "the-the ", "the  the ", "the "] {
            XCTAssertNil(fix(text), text)
        }
    }

    func testNotAgainOnceDeclined() {
        XCTAssertNil(fix("to the the ", declined: ["the the"]))
    }

    func testTabTakesOneOut() async {
        let h = EngineHarness(replies: [])
        h.type("I saw the the ")
        await h.waitUntil("the fix shows") { h.presenter.isVisible }
        XCTAssertEqual(h.press(EngineHarness.tab), .swallow)
        await h.waitUntil("fixed") { h.focus.before == "I saw the " }
    }
}
