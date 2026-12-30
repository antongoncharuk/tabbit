import XCTest
@testable import Tabbit

/// The German header with everything in it: names, tone and the rest of the line first, then the app and the language
/// right before the text, and the same on every keystroke.
final class InferencePromptOrderTests: XCTestCase {
    private func request(prefix: String) -> CompletionRequest {
        var request = CompletionRequest(prefix: prefix, suffix: "bis morgen", context: nil, vocabulary: ["Zürich"],
                                        phrases: ["Liebe Grüsse"], maxWords: 6, appName: "Mail", writerName: "",
                                        writingStyle: .casual)
        request.language = .german
        request.swissSpelling = true
        return request
    }

    func testStyleAndLanguageLinesSitInTheirFixedOrder() {
        let lines = PromptBuilder().header(for: request(prefix: "Hallo zusammen, wir sehen uns")).components(separatedBy: "\n")
        XCTAssertEqual(lines, [
            "Names: Zürich",
            "Tone: casual and relaxed, like a message to a friend.",
            "After the cursor: \"bis morgen\"",
            "App: Mail",
            "Language: German (Switzerland)",
            "Text:",
            "",
        ])
    }

    func testTheCombinedHeaderStaysTheSameWhileTyping() {
        let builder = PromptBuilder()
        XCTAssertEqual(builder.header(for: request(prefix: "Hallo zusammen, wir")),
                       builder.header(for: request(prefix: "Hallo zusammen, wir sehen uns morgen")))
    }
}
