import XCTest
@testable import Tabbit

/// How long suggestions take, for the "Not working here?" report: what is measured, what is kept and how it reads.
@MainActor
final class RequestTimingTests: XCTestCase {
    private let textEdit = "com.apple.TextEdit"

    // MARK: Numbers

    func testMedianAndP95AreMeasuredValues() {
        XCTAssertNil(RequestTimings.Spread([]))
        XCTAssertEqual(RequestTimings.Spread([7])?.median, 7)
        XCTAssertEqual(RequestTimings.Spread([7])?.p95, 7)
        let twenty = RequestTimings.Spread((1...20).map(Double.init).shuffled())
        XCTAssertEqual(twenty?.median, 10)
        XCTAssertEqual(twenty?.p95, 19)
        XCTAssertEqual(RequestTimings.Spread([1, 2, 100])?.p95, 100)
    }

    func testOnlyTheLastRequestsAreKept() {
        var timings = RequestTimings()
        for index in 0..<(RequestTimings.limit + 7) { timings.add(RequestTiming(settled: Double(index))) }
        XCTAssertEqual(timings.requests.count, RequestTimings.limit)
        XCTAssertEqual(timings.requests.first?.settled, 7)
    }

    func testLinesReadPlainly() {
        var timings = RequestTimings()
        XCTAssertEqual(timings.speedLine, "not measured yet")
        XCTAssertEqual(timings.stepsLine, "not measured yet")
        timings.add(RequestTiming(settled: 58, rereads: 1, fieldReads: [4, 9], contextWait: 0.2))
        XCTAssertEqual(timings.speedLine, "no suggestion from the model in the last 1 try")
        XCTAssertEqual(timings.stepsLine,
                       "app shows the key 58/58, field read 4/9, context 0/0 ms (half/95% within), read again in 1 try")
        // A typo fix needs no model, so it says nothing about how long suggestions take.
        timings.add(RequestTiming(settled: 30, fieldReads: [4], total: 31, outcome: .shown))
        timings.add(RequestTiming(settled: 30, fieldReads: [4, 4], contextWait: 0, firstPiece: 45, total: 84.4, outcome: .shown))
        XCTAssertEqual(timings.speedLine, "1 suggestion 84 ms after the key (last 3 tries)")
        timings.add(RequestTiming(settled: 30, fieldReads: [4, 4], contextWait: 0, firstPiece: 90, total: 131, outcome: .shown))
        XCTAssertEqual(timings.speedLine, "half of 2 suggestions within 84 ms of the key, 95% within 131 ms (last 4 tries)")
        XCTAssertEqual(timings.stepsLine,
                       "app shows the key 30/58, field read 4/9, context 0/0, model 45/90 ms (half/95% within), read again in 1 try")
    }

    // MARK: In the engine

    func testEveryStepOfASuggestionIsTimed() async throws {
        let h = EngineHarness(replies: [["me", " is", " Alex."]])
        h.backend.delayBeforeEachPiece = .milliseconds(20)
        h.type("My n")
        h.focus.applyLate("a", afterReads: 2)
        XCTAssertEqual(h.monitor.onKey?(KeyStroke(keyCode: 0, characters: "a", modifiers: [], isRepeat: false)), .passThrough)
        await h.waitUntil("the stream finished") { h.stats.shownWords == [3] }
        await h.waitUntil("the request was filed") { h.engine.timings(in: self.textEdit)?.requests.last?.outcome == .shown }

        let request = try XCTUnwrap(h.engine.timings(in: textEdit)?.requests.last)
        XCTAssertEqual(request.rereads, 2)
        XCTAssertEqual(request.fieldReads.count, 4, "three until it settled, one before it showed")
        let settled = try XCTUnwrap(request.settled), firstPiece = try XCTUnwrap(request.firstPiece)
        let total = try XCTUnwrap(request.total)
        XCTAssertGreaterThanOrEqual(settled, 10, "two waits of 5 ms")
        XCTAssertGreaterThanOrEqual(firstPiece, 20)
        XCTAssertGreaterThanOrEqual(total, settled + firstPiece)
        XCTAssertNotNil(request.contextWait)
        XCTAssertNil(h.engine.timings(in: "com.example.other"))
    }

    func testARequestTheNextKeyOvertookHasNoTotal() async throws {
        let h = EngineHarness(replies: [["me", " is", " Alex."], ["e", " is", " Alex."]])
        h.backend.delayBeforeEachPiece = .milliseconds(150)
        h.type("My na")
        await h.waitUntil("the model was asked") { h.backend.requests.count == 1 }
        h.type("m")
        let requests = try XCTUnwrap(h.engine.timings(in: textEdit)?.requests)
        XCTAssertEqual(requests.count, 1)
        XCTAssertNil(requests[0].total)
        XCTAssertEqual(requests[0].outcome, .waitingForModel)
        // Keys that come before the field is even read did not try anything.
        h.type("e i")
        XCTAssertEqual(h.engine.timings(in: textEdit)?.requests.count, 1)
    }

    func testNothingIsKeptOfBlockedAppsSitesAndPasswords() async {
        let h = EngineHarness(replies: [["me", " is", " Alex."]])
        h.type("My na")
        await h.waitUntil("a suggestion shows") { h.stats.shownWords == [3] }
        await h.waitUntil("the request was filed") { h.engine.timings(in: self.textEdit)?.requests.count == 1 }

        h.preferences.blockedSites = ["bank.example.com"]
        h.focus.browserHost = "bank.example.com"
        h.type(" x")
        await h.settle()
        h.focus.browserHost = nil
        h.focus.isSecure = true
        h.type("y")
        await h.settle()
        h.focus.isSecure = false
        XCTAssertEqual(h.engine.timings(in: textEdit)?.requests.count, 1)

        h.preferences.blockedApps = [BlockedApp(bundleID: textEdit, name: "TextEdit")]
        XCTAssertNil(h.engine.timings(in: textEdit), "not shown from the moment it is blocked")
        h.type("z")
        await h.settle()
        h.preferences.blockedApps = []
        XCTAssertNil(h.engine.timings(in: textEdit), "and forgotten at the next key")
    }
}
