import XCTest
@testable import Tabbit

final class QuickMathTests: XCTestCase {
    private let us = Locale(identifier: "en_US")
    private let swiss = Locale(identifier: "de_CH")
    private let german = Locale(identifier: "de_DE")

    private func check(_ cases: [(String, String?)], locale: Locale? = nil, file: StaticString = #filePath, line: UInt = #line) {
        for (text, answer) in cases {
            XCTAssertEqual(QuickMath.suggestion(prefix: text, suffix: "", locale: locale ?? us), answer, text, file: file, line: line)
        }
    }

    func testBasicCalculations() {
        check([
            ("12*45=", "540"), ("12 * 45 =", " 540"), ("12 * 45 = ", "540"), ("3+4*2=", "11"), ("(3+4)*2=", "14"),
            ("7-10=", "-3"), ("2 × 3 ÷ 4 =", " 1.5"), ("3x4=", "12"), ("2^10=", "1024"), ("2^-1=", "0.5"), ("-3+5=", "2"),
            ("10/3=", "3.33"), ("1/3=", "0.3333"), ("1/300=", "0.003333"), ("0.1+0.2=", "0.3"), ("1.2345*2=", "2.469"),
        ])
    }

    func testPercent() {
        check([
            ("15% of 80 =", " 12"), ("15 % von 80 =", " 12"), ("80 + 20% =", " 96"), ("80 - 20% =", " 64"),
            ("80 * 50% =", " 40"), ("50% =", nil), ("15 of 80 =", nil),
        ])
    }

    func testInASentence() {
        check([
            ("The total is 3 * 45 =", " 135"), ("First line\nso 4 + 5 =", " 9"), ("Total: 4+5=", "9"), ("(4+5=", "9"),
            ("- 3 * 4 =", " 12"), ("1. 3 * 4 =", " 12"),
        ])
    }

    func testMoneyKeepsItsCentsAndItsSymbol() {
        check([
            ("CHF 19.90 * 3 =", " 59.70"), ("12.50 + 7.50 =", " 20"), ("$20 * 3 =", " $60"), ("20€ * 3 =", " 60€"),
            ("20% of $50 =", " $10"), ("$5 - $8 =", " -$3"), ("$5 + 3€ =", nil),
        ])
    }

    func testNumbersAsWrittenInDifferentCountries() {
        check([("1,234.50 * 2 =", " 2,469"), ("1,200 + 1 =", " 1,201"), ("1.5 * 3 =", " 4.5"), ("1 000 * 3 =", " 3000")])
        check([("1.234,50 * 2 =", " 2.469"), ("1.200 + 1 =", " 1.201"), ("1,5 * 3 =", " 4,5"), ("10/4=", "2,5")], locale: german)
        check([("1'234.50 * 2 =", " 2'469"), ("1’200 + 1 =", " 1’201"), ("1.250 * 2 =", " 2.5")], locale: swiss)
    }

    func testUnits() {
        check([
            ("5 km in miles =", " 3.11 miles"), ("5km in miles =", " 3.11 miles"), ("20 °C in °F =", " 68 °F"),
            ("-10 C to F =", " 14 F"), ("3 lbs to kg =", " 1.36 kg"), ("90 min in hours =", " 1.5 hours"),
            ("It is 100 km/h in mph =", " 62.14 mph"), ("5 km in kg =", nil), ("5 km in km =", nil), ("-5 km in miles =", nil),
        ])
    }

    /// Nothing, rather than an answer to something else.
    func testLeavesOtherTextAlone() {
        check([
            ("=", nil), ("x =", nil), ("let x =", nil), ("5 =", nil), ("a == 3 + 4 ==", nil), ("a2+3=", nil), ("count -=", nil),
            ("2026-12-31 =", nil), ("31/12/2026 =", nil), ("044-123-45-67 =", nil), ("100 people x 3 + 4 =", nil),
            ("12 3*4=", nil), ("5/0=", nil), ("3+=", nil), ("(3+4))=", nil), ("3 rooms =", nil), ("9^99=", nil),
            ("1.2.3 + 4 =", nil), ("3 + 4", nil), ("3 + 4 = 7", nil), ("99999999999999*99999999=", nil),
        ])
    }

    func testOnlyAtTheEndOfALine() {
        XCTAssertNil(QuickMath.suggestion(prefix: "3+4=", suffix: "7", locale: us))
        XCTAssertNil(QuickMath.suggestion(prefix: "3+4=", suffix: " 7 apples", locale: us))
        XCTAssertEqual(QuickMath.suggestion(prefix: "3+4=", suffix: "\nnext", locale: us), "7")
    }
}

@MainActor
final class EngineQuickMathTests: XCTestCase {
    func testTheAnswerShowsWithoutAModelAndTabTakesIt() async {
        let h = EngineHarness(replies: [])
        h.backend.isReady = false
        h.type("That is 12 * 45 =")
        await h.waitUntil("the answer shows") { h.presenter.isVisible }
        XCTAssertEqual(h.press(EngineHarness.tab), .swallow)
        await h.waitUntil("inserted") { h.focus.before == "That is 12 * 45 = 540" }
    }

    /// A slash and a full stop in one word look like a link.
    func testADivisionIsNoLink() async {
        let h = EngineHarness(replies: [])
        h.type("1.5/3=")
        await h.waitUntil("the answer shows") { h.presenter.isVisible }
        XCTAssertTrue(h.backend.requests.isEmpty)
    }

    func testOffInSettings() async {
        let h = EngineHarness(replies: [])
        h.preferences.quickMath = false
        h.type("12*45=")
        await h.settle()
        XCTAssertFalse(h.presenter.isVisible)
    }

    func testEscTurnsItDownInThatField() async {
        let h = EngineHarness(replies: [])
        h.type("12*45=")
        await h.waitUntil("the answer shows") { h.presenter.isVisible }
        h.press(EngineHarness.escape)
        XCTAssertFalse(h.presenter.isVisible)
        h.type(" ")
        await h.settle()
        XCTAssertFalse(h.presenter.isVisible)
    }
}
