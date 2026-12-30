import XCTest
@testable import Tabbit

/// The header Gemma 4 E2B gets for German text with Swiss spelling, with everything in it: names, tone and the rest of the line first, then
/// the app and the language right before the text, and the same on every keystroke. All other text keeps the prompt of 0.6.0.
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
        let lines = PromptBuilder.forDownloadedModel(id: "gemma-4-e2b").header(for: request(prefix: "Hallo zusammen, wir sehen uns")).components(separatedBy: "\n")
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
        let builder = PromptBuilder.forDownloadedModel(id: "gemma-4-e2b")
        XCTAssertEqual(builder.header(for: request(prefix: "Hallo zusammen, wir")),
                       builder.header(for: request(prefix: "Hallo zusammen, wir sehen uns morgen")))
    }

    // MARK: The prompt of 0.6.0

    private func fullRequest(_ language: WritingLanguage?, swiss: Bool) -> CompletionRequest {
        var request = CompletionRequest(
            prefix: "Bis dann.\n\nLiebe Grüsse, ", suffix: " bis morgen\nTschüss",
            context: "App: Mail\nWindow: Offerte\nVisible text:\nPasst der Freitag?", vocabulary: ["Zürich", "Jira"],
            phrases: ["Liebe Grüsse"], maxWords: 6, appName: "Mail", writerName: "Maya Rossi", writingStyle: .casual)
        request.language = language
        request.swissSpelling = swiss
        return request
    }

    /// Written out, not built, so that no change to the header code can move both sides.
    private func sentences(_ languageLines: String) -> String {
        """
        Maya Rossi is writing the text below in Mail.
        Context: Window: Offerte
        Visible text:
        Passt der Freitag?
        Names and terms the writer uses: Zürich, Jira.
        Tone: casual and relaxed, like a message to a friend.
        \(languageLines)The current line continues after the cursor with: "bis morgen"

        Text:
        Bis dann.

        Liebe Grüsse,
        """
    }

    func testEverythingButSwissGermanKeepsTheOldPrompt() {
        let expected: [(WritingLanguage?, Bool, String)] = [
            (.german, false, "Language: German. Continue in German.\n"),
            (.french, true, "Language: French. Continue in French.\n"), (.french, false, "Language: French. Continue in French.\n"),
            (.italian, true, "Language: Italian. Continue in Italian.\n"),
            (.spanish, true, "Language: Spanish. Continue in Spanish.\n"),
            (.english, true, ""), (.english, false, ""), (nil, true, ""), (nil, false, ""),
        ]
        for (language, swiss, lines) in expected {
            let prompt = PromptBuilder.forDownloadedModel(id: "gemma-4-e2b").completionPrompt(for: fullRequest(language, swiss: swiss))
            XCTAssertEqual(prompt.text, sentences(lines), "\(language?.name ?? "unknown"), Swiss spelling \(swiss)")
            XCTAssertEqual(prompt.healing, " ")
        }
    }

    func testAShortGermanRequestWithoutSwissSpellingKeepsTheOldPrompt() {
        var request = CompletionRequest(prefix: "Hallo zus", suffix: "", context: nil, vocabulary: [], maxWords: 6, appName: "",
                                        writerName: "")
        request.language = .german
        let prompt = PromptBuilder.forDownloadedModel(id: "gemma-4-e2b").completionPrompt(for: request)
        XCTAssertEqual(prompt.text, "A person is writing the text below.\nLanguage: German. Continue in German.\n\nText:\nHallo")
        XCTAssertEqual(prompt.healing, " zus")
    }

    private var oldSwissGerman: String {
        sentences("Language: German. Continue in German.\nUse Swiss spelling: write ss, never ß.\n")
    }

    func testLocalServersKeepTheOldPromptForSwissGermanToo() async throws {
        let transport = StubLocalServerTransport(fallback: .ollama([" Maya"]))
        let backend = LocalServerBackend(provider: .ollama, address: "", model: "m", transport: transport)
        for try await _ in backend.complete(fullRequest(.german, swiss: true)) {}
        XCTAssertEqual(transport.requestBody(0)["prompt"] as? String, oldSwissGerman)
    }

    #if canImport(FoundationModels)
    func testAppleIntelligenceKeepsTheOldPromptForSwissGermanToo() throws {
        guard #available(macOS 26, *) else { throw XCTSkip("Apple Intelligence needs macOS 26") }
        let prompt = AppleIntelligenceBackend().promptBuilder.completionPrompt(for: fullRequest(.german, swiss: true))
        XCTAssertEqual(prompt.text, oldSwissGerman)
    }
    #endif

    func testOnlyTheMeasuredModelGetsTheLabelsForSwissGerman() {
        let request = fullRequest(.german, swiss: true)
        for id in ModelCatalog.entries.map(\.id) + ["custom:my.gguf", ""] where id != "gemma-4-e2b" {
            XCTAssertEqual(PromptBuilder.forDownloadedModel(id: id).completionPrompt(for: request).text, oldSwissGerman, id)
        }
        XCTAssertEqual(PromptBuilder.forDownloadedModel(id: "gemma-4-e2b").completionPrompt(for: request).text, """
        Window: Offerte
        Visible text:
        Passt der Freitag?
        Names: Zürich, Jira
        Tone: casual and relaxed, like a message to a friend.
        After the cursor: "bis morgen"
        App: Mail
        Writer: Maya Rossi
        Language: German (Switzerland)
        Text:
        Bis dann.

        Liebe Grüsse,
        """)
    }
}
