import XCTest
@testable import Tabbit

final class MidLineFitTests: XCTestCase {
    func testTheSpaceAtTheSeamOpensTheTextAfterIt() {
        func check(_ before: String, _ inserted: String, _ after: String, _ head: String, _ tail: String, line: UInt = #line) {
            let texts = MidLineFit.texts(before: before, inserted: inserted, after: after)
            XCTAssertEqual(texts.head, head, line: line)
            XCTAssertEqual(texts.tail, tail, line: line)
        }
        check("send the", " report", " by Friday\nBest", "send the report", " by Friday")
        check("send the ", "report", "by Friday", "send the report", " by Friday")
        check("send the ", "", "by Friday", "send the", " by Friday")
        check("send the", " report", ", please", "send the report", ", please")
        check("wond", "erful", " day", "wonderful", " day")
    }

    func testASentenceEndNeedsANewSentenceAfterIt() {
        XCTAssertTrue(MidLineFit.endsSentenceTooEarly(" expected.", before: " but I have a good feeling"))
        XCTAssertFalse(MidLineFit.endsSentenceTooEarly(" expected.", before: " I have a good feeling"))
        XCTAssertFalse(MidLineFit.endsSentenceTooEarly(" expected,", before: " but I have a good feeling"))
    }

    func testLogChance() {
        let logits: [Float] = [0, log(3), 0]
        var scratch = [Float](repeating: 0, count: 3)
        let chance = logits.withUnsafeBufferPointer { logits in
            scratch.withUnsafeMutableBufferPointer { LogitStats.logChance(of: 1, logits: logits, scratch: $0) }
        }
        XCTAssertEqual(chance, log(0.6), accuracy: 1e-5)
    }
}
