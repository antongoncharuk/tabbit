import XCTest
@testable import Tabbit

final class TypedRunTests: XCTestCase {
    private func run(_ text: String) -> TypedRun {
        var run = TypedRun()
        text.forEach { run.type(String($0)) }
        return run
    }

    func testTheWholeRunHasToBeThere() {
        let run = run("so hell")
        XCTAssertTrue(run.hasArrived(in: "Well, so hell"))
        // The last "l" is still missing, and the old check (does the text end with "l"?) would not notice.
        XCTAssertFalse(run.hasArrived(in: "Well, so hel"))
        XCTAssertFalse(run.hasArrived(in: "Well, so he"))
        XCTAssertFalse(run.hasArrived(in: ""))
    }

    func testRunsThatLookTheSameWithoutTheLastKeysProveNothing() {
        for text in ["", "a", "ban", "llll", "nana", "abcabc", "        "] {
            XCTAssertFalse(run(text).canProveArrival, "\(text) proves nothing")
        }
        for text in ["bana", "hello", "aaab", "off ", "an an apple"] {
            XCTAssertTrue(run(text).canProveArrival, "\(text) proves it")
        }
    }

    func testOnlyTheEndIsKeptAndSmartQuotesCount() {
        XCTAssertEqual(run("The quick brown fox jumps").text, "k brown fox jumps".suffix(TypedRun.limit).description)
        XCTAssertTrue(run("it's").hasArrived(in: "I think it\u{2019}s"))
        var run = run("hello")
        run.reset()
        XCTAssertFalse(run.canProveArrival)
    }
}

/// The model may start before the usual wait is over; what shows, and when at the earliest, stays the same.
@MainActor
final class EngineHeadStartTests: XCTestCase {
    private static let settle = 150.0

    private func harness(_ replies: [[String]], context: ContextProviding? = nil) -> EngineHarness {
        var timing = CompletionEngine.Timing()
        timing.settle = .milliseconds(Self.settle)
        timing.earlyLooks = [.milliseconds(20), .milliseconds(60)]
        timing.resync = .milliseconds(5)
        timing.earlyLookLimit = 1000
        return EngineHarness(replies: replies, context: context, timing: timing)
    }

    /// A key the pretend app has not applied yet.
    private func pressOnly(_ character: String, _ h: EngineHarness) {
        XCTAssertEqual(h.monitor.onKey?(KeyStroke(keyCode: 0, characters: character, modifiers: [], isRepeat: false)), .passThrough)
    }

    func testTheModelStartsEarlyAndNothingShowsBeforeTheUsualRead() async {
        let h = harness([["me", " is", " Alex."]])
        let start = Date()
        h.type("My na")
        await h.waitUntil("the model was asked") { !h.backend.requests.isEmpty }
        XCTAssertLessThan(Date().timeIntervalSince(start) * 1000, Self.settle)
        XCTAssertTrue(h.presenter.events.isEmpty)
        XCTAssertTrue(h.stats.typedWords.isEmpty, "words are counted at the usual read")

        await h.waitUntil("the suggestion shows") { h.stats.shownWords == [3] }
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start) * 1000, Self.settle)
        XCTAssertEqual(h.backend.requests.count, 1, "the early answer is the one that shows")
        XCTAssertEqual(h.backend.requests[0].prefix, "My na")
        XCTAssertEqual(h.presenter.events.last, .update("me is Alex."))
    }

    /// A Shortcuts rewrite runs on the same model, and a request would stop it.
    func testNothingIsAskedWhenTheModelIsTakenWhileTheContextComesIn() async {
        let provider = FakeContextProvider(reply: "Window: Draft")
        provider.delay = .milliseconds(60)
        let h = harness([["me"]], context: provider)
        h.type("My na")
        await h.waitUntil("context asked for early") { provider.calls == 1 }
        h.backend.isReady = false
        await h.waitUntil("gave up") { h.engine.lastTry(in: "com.apple.TextEdit")?.outcome == .modelNotReady }
        XCTAssertTrue(h.backend.requests.isEmpty)
    }

    func testAMissingLetterIsLookedForAgain() async {
        let h = harness([["me", " is", " Alex."]])
        h.type("My n")
        // Not there at the first look, there at the second.
        h.focus.applyLate("a", afterReads: 1)
        pressOnly("a", h)
        await h.waitUntil("the suggestion shows") { h.stats.shownWords == [3] }
        XCTAssertEqual(h.backend.requests.map(\.prefix), ["My na"])
        XCTAssertEqual(h.focus.snapshotCount, 4, "two early looks, the usual read, and the one before it shows")
    }

    func testAFieldThatNeverCatchesUpEarlyIsReadAsOftenAsBefore() async {
        let h = harness([["me", " is", " Alex."]])
        h.type("My n")
        h.focus.applyLate("a", afterReads: 5)
        pressOnly("a", h)
        await h.waitUntil("the suggestion shows") { h.stats.shownWords == [3] }
        XCTAssertEqual(h.backend.requests.map(\.prefix), ["My na"], "the model is never asked about the old text")
        XCTAssertEqual(h.focus.snapshotCount, 7, "two early looks, the usual read, three more, and the one before it shows")
    }

    func testTextTheAppChangesAfterTheEarlyLookIsAskedAboutAgain() async {
        let h = harness([["x"], [" old", " friend"]])
        h.type("I saw hte")
        await h.waitUntil("the model was asked") { !h.backend.requests.isEmpty }
        h.focus.before = "I saw the"
        await h.waitUntil("the suggestion shows") { h.stats.shownWords == [2] }
        XCTAssertEqual(h.backend.requests.map(\.prefix), ["I saw hte", "I saw the"])
        XCTAssertEqual(h.presenter.events.first, .show(" old"))
    }

    func testWhatCannotTellKeepsTheUsualWait() async {
        // A letter again at the start of a run, an arrow, a word taken out with ⌥Delete.
        let optionDelete = KeyStroke(keyCode: 51, characters: nil, modifiers: [.option], isRepeat: false)
        for keys in [
            { $0.focus.before = "I saw a"; $0.type("a") },
            { $0.type("I saw them"); $0.press(EngineHarness.leftArrow) },
            { $0.type("I saw them"); $0.press(optionDelete) },
        ] as [(EngineHarness) -> Void] {
            let h = harness([[" old", " friend"]])
            keys(h)
            try? await Task.sleep(for: .milliseconds(100))
            XCTAssertEqual(h.focus.snapshotCount, 0, "the field may still hold the text from before")
            XCTAssertTrue(h.backend.requests.isEmpty)
            h.press(EngineHarness.escape)
        }
    }

    func testADeleteIsSeenEarlyOnlyOnceTheLetterIsGone() async {
        let h = harness([[" old", " friend"]])
        h.type("I saw them")
        h.press(EngineHarness.delete)
        try? await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(h.focus.snapshotCount, 1)
        XCTAssertTrue(h.backend.requests.isEmpty, "the letter is still there")
        h.focus.before.removeLast()
        await h.waitUntil("the suggestion shows") { h.stats.shownWords == [2] }
        XCTAssertEqual(h.backend.requests.map(\.prefix), ["I saw the"])
    }

    func testTheRunGoesOnAfterAnAccept() async {
        let h = harness([["me", " is", " Alex."], [" a", " friend"]])
        h.type("My na")
        await h.waitUntil("the stream finished") { h.stats.shownWords == [3] }
        XCTAssertEqual(h.press(EngineHarness.tab), .swallow)
        await h.waitUntil("the word is in") { h.focus.before == "My name" }
        let start = Date()
        h.type("s")
        await h.waitUntil("the model was asked") { h.backend.requests.count == 2 }
        XCTAssertLessThan(Date().timeIntervalSince(start) * 1000, Self.settle)
        XCTAssertEqual(h.backend.requests[1].prefix, "My names")
    }

    func testNoEarlyLooksInSlowAndBlockedApps() async {
        let h = harness([[" x"]])
        h.preferences.blockedApps = [BlockedApp(bundleID: "com.apple.TextEdit", name: "TextEdit")]
        h.type("I saw th")
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(h.focus.snapshotCount, 0)
        h.press(EngineHarness.escape)

        var timing = CompletionEngine.Timing()
        timing.settle = .milliseconds(Self.settle)
        timing.earlyLooks = [.milliseconds(20)]
        timing.earlyLookLimit = 0
        let slow = EngineHarness(replies: [["x"], ["x"]], timing: timing)
        slow.type("I saw th")
        await slow.waitUntil("the first request read the field") { slow.engine.lastTry(in: "com.apple.TextEdit") != nil }
        try? await Task.sleep(for: .milliseconds(60))
        let reads = slow.focus.snapshotCount
        slow.type("e")
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(slow.focus.snapshotCount, reads, "the last read took too long")
    }

    func testOtherModelsGetNoHeadStart() async {
        for prepare in [{ $0.kind = .ollama }, { $0.isReady = false }] as [(FakeBackend) -> Void] {
            let h = harness([[" old", " friend"], [" old", " friend"]])
            prepare(h.backend)
            h.type("I saw th")
            try? await Task.sleep(for: .milliseconds(100))
            XCTAssertTrue(h.backend.requests.isEmpty)
            await h.waitUntil("the first request ended") { h.engine.lastTry(in: "com.apple.TextEdit") != nil }
            try? await Task.sleep(for: .milliseconds(60))

            // Known from the first request on, so the field is not read early for nothing.
            let reads = h.focus.snapshotCount
            h.type("e")
            try? await Task.sleep(for: .milliseconds(100))
            XCTAssertEqual(h.focus.snapshotCount, reads)
            h.press(EngineHarness.escape)
        }
    }

    func testTheHeadStartComesBackOnceTheModelIsLoaded() async {
        let h = harness([[" old", " friend"], [" old", " friend"]])
        h.backend.isReady = false
        h.type("I saw th")
        await h.waitUntil("no model was ready") { h.engine.lastTry(in: "com.apple.TextEdit")?.outcome == .modelNotReady }
        h.backend.isReady = true
        h.type("e")
        await h.waitUntil("the suggestion shows") { h.stats.shownWords.count == 1 }

        let start = Date()
        h.type("m")
        await h.waitUntil("the model was asked") { h.backend.requests.count == 2 }
        XCTAssertLessThan(Date().timeIntervalSince(start) * 1000, Self.settle)
    }

    /// Asking for the backend keeps the model in memory, and loads it again after it was unloaded for being idle.
    func testTheModelIsLeftAloneWhereNothingIsEverSuggested() async {
        for (place, prepare) in [
            ("a blocked app", { $0.preferences.blockedApps = [BlockedApp(bundleID: "com.apple.TextEdit", name: "TextEdit")] }),
            ("Tabbit itself", { $0.focus.bundleID = Brand.bundleID }),
            ("a blocked site", { $0.focus.browserHost = "bank.example.com"; $0.preferences.blockedSites = ["bank.example.com"] }),
            ("a password field", { $0.focus.isSecure = true }),
            ("no field", { $0.focus.isFocused = false }),
            ("suggestions off", { $0.preferences.suggestionsEnabled = false }),
        ] as [(String, (EngineHarness) -> Void)] {
            let h = harness([[" x"]])
            prepare(h)
            for letter in ["I saw th", "e", "m"] {
                h.type(letter)
                try? await Task.sleep(for: .milliseconds(Self.settle + 50))
            }
            XCTAssertEqual(h.backend.lookups, 0, place)
        }
    }

    func testTheNextKeyStopsTheEarlyRequest() async {
        let h = harness([["me", " is", " Alex."], ["e", " is", " Alex."]])
        h.backend.delayBeforeEachPiece = .milliseconds(40)
        h.type("My na")
        await h.waitUntil("the model was asked") { h.backend.requests.count == 1 }
        h.type("m")
        await h.waitUntil("the early request was stopped") { h.backend.stopped == 1 }
        await h.waitUntil("the suggestion shows") { h.stats.shownWords == [3] }
        XCTAssertEqual(h.backend.requests.map(\.prefix), ["My na", "My nam"])
        XCTAssertEqual(h.presenter.events.first, .show("e is"))
    }

    func testATypoFixStopsTheEarlyRequest() async {
        let h = EngineHarness(replies: [["x", "y"]], guesses: ["teh": ["the"]], timing: {
            var timing = CompletionEngine.Timing()
            timing.settle = .milliseconds(Self.settle)
            timing.earlyLooks = [.milliseconds(20)]
            timing.earlyLookLimit = 1000
            return timing
        }())
        h.backend.delayBeforeEachPiece = .milliseconds(300)
        h.type("I saw teh ")
        await h.waitUntil("the typo fix shows") { h.presenter.isVisible }
        await h.waitUntil("nothing is asked of the model any more") { h.backend.stopped == h.backend.requests.count }
        guard case .typo = h.presenter.events.first else { return XCTFail("not a typo fix") }
    }

    func testInASlowAppTheFieldIsOnlyReadOnceTheUserStops() async {
        var timing = CompletionEngine.Timing()
        timing.settle = .milliseconds(10)
        timing.earlyLooks = []
        timing.slowRead = 20
        timing.slowSettle = .milliseconds(250)
        let h = EngineHarness(replies: [[" old", " friend"], [" old", " friend"], [" old", " friend"]], timing: timing)
        h.focus.readTime = 40
        // One slow read is a hiccup; this request makes two (the usual one, and the one before the suggestion shows).
        h.type("I saw the")
        await h.waitUntil("the suggestion shows") { h.stats.shownWords.count == 1 }
        var reads = h.focus.snapshotCount
        XCTAssertEqual(reads, 2)

        for letter in ["s", "e"] {
            h.type(letter)
            try? await Task.sleep(for: .milliseconds(100))
            XCTAssertEqual(h.focus.snapshotCount, reads, "no read while the user types on")
        }
        await h.waitUntil("a suggestion still comes at a pause") { h.stats.shownWords.count == 2 }

        // Quick again: back to the usual wait after one read.
        h.focus.readTime = 0
        h.type("k")
        await h.waitUntil("a suggestion shows") { h.stats.shownWords.count == 3 }
        reads = h.focus.snapshotCount
        h.type("i")
        try? await Task.sleep(for: .milliseconds(80))
        XCTAssertGreaterThan(h.focus.snapshotCount, reads)
    }

    /// Reads of 40 ms, and a wait for the user to stop typing that is long enough to tell apart from the usual one.
    private func slowApp(_ replies: [[String]], slowSettle: Duration) async -> EngineHarness {
        var timing = CompletionEngine.Timing()
        timing.settle = .milliseconds(10)
        timing.earlyLooks = []
        timing.slowRead = 20
        timing.slowSettle = slowSettle
        let h = EngineHarness(replies: replies, timing: timing)
        h.focus.readTime = 40
        h.type("My na")
        await h.waitUntil("the suggestion shows") { h.stats.shownWords.count == 1 }
        XCTAssertEqual(h.focus.snapshotCount, 2, "both reads were slow")
        return h
    }

    func testInASlowAppNoOldTextStaysWhileTypingAlong() async {
        let h = await slowApp([["me", " is", " Alex."], [" is", " Alex."]], slowSettle: .milliseconds(250))
        for letter in ["m", "e"] {
            h.type(letter)
            XCTAssertFalse(h.presenter.isVisible, "the grey text no longer fits the field")
            try? await Task.sleep(for: .milliseconds(100))
            XCTAssertFalse(h.presenter.isVisible)
            XCTAssertEqual(h.focus.snapshotCount, 2, "no read while the user types on")
        }
        await h.waitUntil("it is back once the user stops") { h.presenter.isVisible }
        XCTAssertEqual(h.backend.requests.map(\.prefix), ["My na", "My name"])
        await h.waitUntil("all of it") { h.presenter.events.last == .update(" is Alex.") }
        XCTAssertEqual(h.press(EngineHarness.tab), .swallow)
        await h.waitUntil("the word is in") { h.focus.before == "My name is" }
    }

    func testInASlowAppTheRestFollowsAnAcceptAtOnce() async {
        let h = await slowApp([["me", " is", " Alex."]], slowSettle: .seconds(5))
        XCTAssertEqual(h.press(EngineHarness.tab), .swallow)
        await h.waitUntil("the rest follows the caret") { h.presenter.events.last == .update(" is Alex.") }
        XCTAssertEqual(h.backend.requests.count, 1)
    }

    /// The slow test app, with the times the app ships with: reads of 42 ms are left as they were, 79 ms are not.
    func testOnlyAppsThatHoldUpTypingCountAsSlow() async {
        for (readTime, isSlow) in [(42.0, false), (79.0, true)] {
            var timing = CompletionEngine.Timing()
            timing.slowSettle = .seconds(5)
            let h = EngineHarness(replies: [[" old", " friend"], [" old", " friend"]], timing: timing)
            h.focus.readTime = readTime
            h.type("I saw the")
            await h.waitUntil("the suggestion shows") { h.stats.shownWords.count == 1 }
            let reads = h.focus.snapshotCount
            h.type("m")
            if isSlow {
                try? await Task.sleep(for: .milliseconds(300))
                XCTAssertEqual(h.focus.snapshotCount, reads)
                h.press(EngineHarness.escape)
            } else {
                await h.waitUntil("the next one does not wait") { h.stats.shownWords.count == 2 }
            }
        }
    }

    func testAClickForgetsThatTheAppWasSlow() async {
        var timing = CompletionEngine.Timing()
        timing.settle = .milliseconds(10)
        timing.earlyLooks = []
        timing.slowRead = 20
        timing.slowSettle = .seconds(5)
        let h = EngineHarness(replies: [[" old", " friend"], [" old", " friend"]], timing: timing)
        h.focus.readTime = 40
        h.type("I saw the")
        await h.waitUntil("the suggestion shows") { h.stats.shownWords.count == 1 }
        h.focus.readTime = 0
        h.monitor.onCaretMayHaveMoved?()
        h.type("m")
        await h.waitUntil("the next one does not wait") { h.stats.shownWords.count == 2 }
    }
}
