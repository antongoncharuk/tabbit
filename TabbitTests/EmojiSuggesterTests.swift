import XCTest
@testable import Tabbit

final class EmojiSuggesterTests: XCTestCase {
    private func emoji(_ prefix: String, suffix: String = "", style: WritingStyle = .casual) -> String? {
        EmojiSuggester.suggestion(prefix: prefix, suffix: suffix, style: style)
    }

    func testAFinishedSentenceGetsAFittingEmoji() {
        XCTAssertEqual(emoji("Happy birthday, Tom!"), " 🎂")
        XCTAssertEqual(emoji("Alles Gute zum Geburtstag!"), " 🎂")
        XCTAssertEqual(emoji("Merci beaucoup."), " 🙏")
        XCTAssertEqual(emoji("I'll be there. Good luck!!"), " 🍀")
        XCTAssertEqual(emoji("Hi Tom\nThanks!"), " 🙏")
    }

    func testTheLastPhraseWins() {
        XCTAssertEqual(emoji("Thanks and see you tomorrow!"), " 👋")
    }

    func testNothingWhereItIsNotSure() {
        XCTAssertNil(emoji("The report is ready."))
        XCTAssertNil(emoji("Happy birthday"), "the sentence is not finished")
        XCTAssertNil(emoji("Thanks! The report is ready."), "only the last sentence counts")
        XCTAssertNil(emoji("That was not awesome."))
        XCTAssertNil(emoji("Did you say thanks?"))
        XCTAssertNil(emoji("Thanks 🙏!"), "it has one already")
        XCTAssertNil(emoji("Thanks!", suffix: " See you."), "text follows")
        XCTAssertNil(emoji("Can you check with the others if the awesome new thing really works on their computers!"))
        XCTAssertNil(emoji(""))
        XCTAssertNil(emoji("!"))
    }

    func testTheStyleDecides() {
        XCTAssertNil(emoji("Thanks!", style: .professional))
        XCTAssertNil(emoji("Thanks.", style: .automatic))
        XCTAssertEqual(emoji("Thanks!", style: .automatic), " 🙏")
        XCTAssertEqual(emoji("Great 🎉\nThanks.", style: .automatic), " 🙏")
    }
}

@MainActor
final class EngineEmojiTests: XCTestCase {
    func testTheEmojiShowsWithoutTheModelAndIsAccepted() async {
        let h = EngineHarness(replies: [])
        h.preferences.fixTypos = false
        h.focus.before = "Thanks"
        h.type("!")
        await h.waitUntil("the emoji shows") { h.presenter.isVisible }
        XCTAssertEqual(h.presenter.events.last, .show(" 🙏"))
        XCTAssertEqual(h.press(EngineHarness.tab), .swallow)
        await h.waitUntil("it is typed") { h.focus.before == "Thanks! 🙏" }
        XCTAssertTrue(h.backend.requests.isEmpty)
    }

    func testTheSwitchTurnsItOff() async {
        let h = EngineHarness(replies: [])
        h.preferences.fixTypos = false
        h.preferences.suggestEmoji = false
        h.focus.before = "Thanks"
        h.type("!")
        await h.settle()
        XCTAssertFalse(h.presenter.isVisible)
    }
}
