import llama
import XCTest
@testable import Tabbit

/// Which prompts stay in the model's memory. The first tests need no model; the last ones run the real one when it
/// is on this Mac.
final class InferencePromptMemoryTests: XCTestCase {
    /// A prompt of `count` tokens that shares nothing with another `seed`, except the first `shared` ones.
    private func prompt(_ seed: Int32, _ count: Int, shared: Int = 0) -> [Int32] {
        (0..<Int32(count)).map { $0 < Int32(shared) ? $0 : seed * 100_000 + $0 }
    }

    /// Places a prompt and books its tokens, as `LlamaSession` does, with `generated` tokens after it.
    @discardableResult
    private func run(
        _ memory: inout PromptMemory, _ tokens: [Int32], _ use: PromptMemory.Use = .suggestion, generated: Int = 0, reserving: Int = 100
    ) -> PromptMemory.Plan {
        let plan = memory.place(tokens, for: use, reserving: reserving)
        memory.append(tokens[plan.reused...])
        memory.append((0..<Int32(generated)).map { -1 - $0 })
        XCTAssertEqual(memory.activeCount, tokens.count + generated)
        return plan
    }

    // MARK: Bookkeeping

    func testTypingReadsOnlyWhatIsNew() {
        var memory = PromptMemory(capacity: 4096, keepsBoth: true)
        let text = prompt(1, 700)
        XCTAssertEqual(run(&memory, Array(text.prefix(690)), generated: 12), .init(slot: 0, reused: 0))
        XCTAssertEqual(run(&memory, Array(text.prefix(695)), generated: 12), .init(slot: 0, reused: 690))
        XCTAssertEqual(run(&memory, Array(text.prefix(600))), .init(slot: 0, reused: 599), "deleting text reads the last token only")
    }

    func testRewriteLeavesTheSuggestionPromptAlone() {
        var memory = PromptMemory(capacity: 4096, keepsBoth: true)
        let text = prompt(1, 700)
        run(&memory, Array(text.prefix(690)), generated: 12)
        XCTAssertEqual(run(&memory, prompt(2, 300), .rewrite, generated: 200), .init(slot: 1, reused: 0))
        XCTAssertEqual(run(&memory, prompt(2, 300), .rewrite), .init(slot: 1, reused: 299), "trying again is quick")
        XCTAssertEqual(run(&memory, text), .init(slot: 0, reused: 690, dropped: 1), "the rewrite makes way, the text is still there")
        XCTAssertEqual(run(&memory, text), .init(slot: 0, reused: 699), "nothing left to remove")
    }

    func testLongRewriteTakesTheWholeCache() {
        var memory = PromptMemory(capacity: 4096, keepsBoth: true)
        run(&memory, prompt(1, 700))
        XCTAssertNil(run(&memory, prompt(2, 1348), .rewrite, reserving: 2048).dropped, "700 + 1,348 + 2,048 is exactly 4,096")
        XCTAssertEqual(run(&memory, prompt(2, 1349), .rewrite, reserving: 2048), .init(slot: 1, reused: 1348, dropped: 0))
        XCTAssertEqual(run(&memory, prompt(1, 700)), .init(slot: 0, reused: 0, dropped: 1))
    }

    /// Whatever comes in which order: the cache is never asked to hold more than it can, not even once everything
    /// reserved has been generated.
    func testNeverHoldsMoreThanTheCache() {
        var memory = PromptMemory(capacity: 4096, keepsBoth: true)
        for _ in 0..<2_000 {
            let use: PromptMemory.Use = Bool.random() ? .suggestion : .rewrite
            let reserving = Int.random(in: 1...2048)
            let count = Int.random(in: 1...(4096 - reserving - 1))
            let tokens = prompt(Int32.random(in: 1...4), count, shared: Int.random(in: 0...count))
            let plan = memory.place(tokens, for: use, reserving: reserving)
            XCTAssertLessThan(plan.reused, tokens.count, "one token is always left to read")
            XCTAssertEqual(memory.slots[plan.slot], Array(tokens.prefix(plan.reused)))
            XCTAssertNotEqual(plan.dropped, plan.slot)
            // A cancelled request stops somewhere on the way.
            let read = Bool.random() ? tokens.count : Int.random(in: plan.reused...tokens.count)
            memory.append(tokens[plan.reused..<read])
            if read == tokens.count { memory.append(repeatElement(-1, count: reserving)) }
            XCTAssertLessThanOrEqual(memory.slots.reduce(0) { $0 + $1.count }, 4096)
        }
    }

    func testOneSequenceForModelsThatCannotShare() {
        var memory = PromptMemory(capacity: 4096, keepsBoth: false)
        run(&memory, prompt(1, 700))
        XCTAssertEqual(run(&memory, prompt(2, 300), .rewrite), .init(slot: 0, reused: 0))
        XCTAssertEqual(run(&memory, prompt(1, 700)), .init(slot: 0, reused: 0))
        XCTAssertEqual(run(&memory, prompt(1, 710)).reused, 700)
    }

    func testRestartAndRemoveAllForget() {
        var memory = PromptMemory(capacity: 4096, keepsBoth: true)
        run(&memory, prompt(1, 700))
        run(&memory, prompt(2, 300), .rewrite)
        memory.restartActive()
        XCTAssertEqual(memory.slots.map(\.count), [700, 0], "only the running one starts over")
        memory.removeAll()
        XCTAssertEqual(memory.slots, [[], []])
    }

    // MARK: With a model that keeps only its newest state

    /// A recurrent model cannot go back in a text, but it can go on: after an accepted suggestion only the new text is
    /// read. Its memory never starts at position 0, which must not be taken for a lost start.
    func testRecurrentModelReadsOnlyWhatIsNew() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-mamba-\(UUID().uuidString).gguf")
        try TinyRecurrentModel.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let session = try LlamaSession(modelURL: url)
        XCTAssertNil(getenv("LLAMA_KV_ROWS_DISABLE"), "only for models that keep two prompts, or some others lose what makes them quick")
        func read(_ tokens: [llama_token], with session: LlamaSession) throws -> Int {
            try session.evaluate(tokens, for: .suggestion, reserving: 20, isCancelled: { false })
        }

        var text = try session.tokenize("the quick brown fox jumps over the lazy dog", addSpecial: true, parseSpecial: false)
        XCTAssertEqual(try read(text, with: session), 0)
        for _ in 0..<5 {
            let next = try XCTUnwrap(session.nextToken(constraint: nil)).token
            text.append(next)
            try session.append(next)
        }
        let known = text.count
        text += try session.tokenize("and on", addSpecial: false, parseSpecial: false)
        XCTAssertEqual(try read(text, with: session), known, "the accepted words are still there")

        // Going back is not possible: everything is read again, and nothing of the longer text is left in the state.
        let shorter = Array(text.prefix(known - 3))
        XCTAssertEqual(try read(shorter, with: session), 0)
        let again = try XCTUnwrap(session.nextToken(constraint: nil))
        let new = try LlamaSession(modelURL: url)
        XCTAssertEqual(try read(shorter, with: new), 0)
        let first = try XCTUnwrap(new.nextToken(constraint: nil))
        XCTAssertEqual(again.token, first.token)
        XCTAssertEqual(again.score.p, first.score.p)
    }

    // MARK: With the real model

    private final class LastTrace: @unchecked Sendable { var value: CompletionTrace? }

    private struct Reply: Equatable {
        var text: String
        var reused: Int
        var promptTokens: Int
    }

    private struct Model {
        let backend: LlamaBackend
        let trace = LastTrace()

        func suggest(_ request: CompletionRequest) async throws -> Reply {
            var text = ""
            for try await piece in backend.complete(request) { text += piece }
            let trace = try XCTUnwrap(trace.value)
            return Reply(text: text, reused: trace.reusedTokens ?? -1, promptTokens: trace.promptTokens ?? -1)
        }

        func rewrite(_ text: String, _ instruction: RewriteInstruction, stopAfter pieces: Int = .max) async throws -> String {
            var result = "", count = 0
            for try await piece in backend.generate(
                system: RewritePrompts.system(for: instruction, writerName: ""),
                user: RewritePrompts.user(text: text, instruction: instruction),
                maxTokens: RewritePrompts.maxTokens(forOriginal: text, instruction: instruction)
            ) {
                result += piece
                count += 1
                if count == pieces { break }
            }
            return result
        }
    }

    private static func modelURL() throws -> URL {
        let url = ProcessInfo.processInfo.environment["TABBIT_BENCH_MODEL"].map { URL(fileURLWithPath: $0) }
            ?? ModelStore.defaultModelsFolder.appendingPathComponent("gemma-4-E2B-it-Q4_K_M.gguf")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "Model file not on this Mac")
        return url
    }

    private func makeModel() async throws -> Model {
        let model = Model(backend: LlamaBackend(modelURL: try Self.modelURL()))
        // Everything the model says, so a difference cannot hide behind the limits.
        var thresholds = SuggestionPolicy.Thresholds.permissive
        thresholds.maxWordsOverride = 6
        model.backend.thresholds = thresholds
        let trace = model.trace
        model.backend.traceSink = { trace.value = $0 }
        try await model.backend.prepare()
        return model
    }

    private static let mail = """
        Hi Priya, thanks for sending over the notes from Tuesday. I read them on the train this morning and I think we \
        are closer than it felt in the room. The main open point is still the delivery date for the second batch, because \
        the supplier in Porto has not confirmed the pallets yet. I called them twice yesterday and left a message with the \
        front desk. If they do not answer by Wednesday noon, I would suggest we go with the backup supplier, even though \
        the unit price is about four percent higher. For the market in June I booked two tables near the entrance. Last \
        year we were in the far corner and half of the visitors never saw us. I also asked Jonas whether he can help on \
        Saturday, because the morning gets busy and one person alone cannot pour samples and take payments. He said yes, \
        as long as we bring lunch. Could you ask your sister if we can borrow the folding shelf again?
        """
    private static let notes = """
        Weekly summary for the library renovation. The team finished the electrical work on the first floor on Monday and \
        started to close the walls on Tuesday afternoon. The inspector visited on Thursday and had two remarks. The first \
        was about the missing cover on the junction box next to the staircase, which was fixed the same day. The second \
        was about the width of the temporary exit, which has to be at least ninety centimetres while visitors are in the \
        building. The reading room is still two weeks behind the original plan, because the old glue was too moist. \
        The contractor recommends a barrier coat and three days of drying before the oak boards are installed. Visitors \
        have reacted well so far. The temporary desk in the lobby handles returns and reservations, and the queue was \
        never longer than six people.
        """
    private static let selection = "hey team, sorry but i cant make it to the meeting tomorow, my train got cancelled. can we move it to the afternoon?"

    private func request(_ text: String, _ count: Int, app: String) -> CompletionRequest {
        CompletionRequest(prefix: String(text.prefix(count)), suffix: "", context: "Window: \(app)\nVisible text:\nPlease send me the numbers before the call on Friday.",
                          vocabulary: ["Priya", "Porto"], maxWords: 6, appName: app, writerName: "")
    }

    func testSuggestionAfterARewriteReadsOnlyWhatIsNew() async throws {
        let model = try await makeModel()
        defer { model.backend.unload() }
        _ = try await model.suggest(request(Self.mail, 800, app: "Mail"))

        _ = try await model.rewrite(Self.selection, RewriteInstruction(tone: .professional, custom: nil)!)
        let afterRewrite = try await model.suggest(request(Self.mail, 804, app: "Mail"))
        XCTAssertLessThan(afterRewrite.promptTokens - afterRewrite.reused, 10)

        // A translation stopped half way, as when the panel closes.
        _ = try await model.rewrite(Self.selection, RewriteInstruction(translation: .german, custom: nil), stopAfter: 3)
        let afterCancel = try await model.suggest(request(Self.mail, 812, app: "Mail"))
        XCTAssertLessThan(afterCancel.promptTokens - afterCancel.reused, 10)

        // The model is freed and loaded again: nothing is left, and nothing goes wrong.
        model.backend.unload()
        try await model.backend.prepare()
        let reloaded = try await model.suggest(request(Self.mail, 812, app: "Mail"))
        XCTAssertEqual(reloaded.reused, 0)
        XCTAssertEqual(reloaded.text, afterCancel.text)
    }

    /// The most likely words are the same as with a memory for one prompt, whatever was asked before. Works on
    /// `LlamaSession`, because rewrites pick their words with a random seed.
    func testSameTextAsWithOnePromptInEveryOrder() throws {
        let url = try Self.modelURL()
        struct Step {
            var text: String
            var use: PromptMemory.Use
        }
        let builder = PromptBuilder()
        var steps: [Step] = []
        for count in stride(from: 40, through: 760, by: 90) {
            steps.append(Step(text: builder.completionPrompt(for: request(Self.mail, count, app: "Mail")).text, use: .suggestion))
            steps.append(Step(text: builder.completionPrompt(for: request(Self.notes, count, app: "Notes")).text, use: .suggestion))
        }
        for (index, text) in [Self.selection, Self.mail, Self.notes + "\n" + Self.mail + "\n" + Self.notes].enumerated() {
            for instruction in [RewriteInstruction(tone: .professional, custom: nil)!, RewriteInstruction(translation: .german, custom: nil)] {
                steps.insert(Step(text: RewritePrompts.system(for: instruction, writerName: "") + "\n\n" + RewritePrompts.user(text: text, instruction: instruction),
                                  use: .rewrite), at: 3 + index * 5)
            }
        }
        let count = steps.count
        // One after the other, backwards, and jumping, twice each.
        XCTAssertEqual(count, 24)
        let orders = [Array(0..<count), Array((0..<count).reversed()), (0..<count).map { $0 * 7 % count }]
        XCTAssertEqual(Set(orders[2]).count, count, "the jumps reach every step")

        func texts(keepsBothPrompts: Bool) throws -> [[llama_token]] {
            let session = try LlamaSession(modelURL: url, keepsBothPrompts: keepsBothPrompts)
            return try (orders + orders).flatMap { $0 }.map { index in
                let tokens = try session.tokenize(steps[index].text, addSpecial: true, parseSpecial: false)
                try session.evaluate(tokens, for: steps[index].use, reserving: 400, isCancelled: { false })
                var words: [llama_token] = []
                // Long enough for a rewrite to take up room in the cache.
                for _ in 0..<(steps[index].use == .rewrite ? 60 : 12) {
                    let next = try XCTUnwrap(session.nextToken(constraint: nil)).token
                    words.append(next)
                    try session.append(next)
                }
                return words
            }
        }

        let expected = try texts(keepsBothPrompts: false)
        let found = try texts(keepsBothPrompts: true)
        let different = zip(expected, found).filter { $0 != $1 }.count
        XCTAssertEqual(different, 0, "of \(expected.count) texts")
    }

    func testTheLongestRewriteFitsAndSuggestionsGoOn() async throws {
        let model = try await makeModel()
        defer { model.backend.unload() }
        let before = try await model.suggest(request(Self.mail, 800, app: "Mail"))
        // Far more than the context holds, with the largest reply reserved.
        let long = String(repeating: Self.notes + " ", count: 40)
        let rewritten = try await model.rewrite(long, RewriteInstruction(tone: .longer, custom: nil)!, stopAfter: 20)
        XCTAssertFalse(rewritten.isEmpty)
        let after = try await model.suggest(request(Self.mail, 800, app: "Mail"))
        XCTAssertEqual(after.text, before.text)
    }
}
