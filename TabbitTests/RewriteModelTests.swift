import XCTest
@testable import Tabbit

@MainActor
final class RewriteModelTests: XCTestCase {
    private final class FakeBackend: CompletionBackend {
        let kind: ProviderKind
        private(set) var isReady = false
        init(kind: ProviderKind) { self.kind = kind }
        func prepare() async throws { isReady = true }
        func complete(_ request: CompletionRequest) -> AsyncThrowingStream<String, Error> { AsyncThrowingStream { $0.finish() } }
        func generate(system: String, user: String, maxTokens: Int) -> AsyncThrowingStream<String, Error> { AsyncThrowingStream { $0.finish() } }
        func cancelAll() {}
        func unload() { isReady = false }
    }

    private let baseFile = "gemma-4-E2B.i1-Q4_K_M.gguf"
    private let chatFile = "gemma-4-E2B-it-Q4_K_M.gguf"
    private var folder: URL!
    private var preferences: Preferences!
    private var models: ModelStore!
    private var main: InferenceService!
    private var loaded: [String] = []

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("RewriteModelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        preferences = Preferences(defaults: UserDefaults(suiteName: "RewriteModelTests-\(UUID().uuidString)")!)
        models = ModelStore(preferences: preferences, modelsFolder: folder) {}
        loaded = []
        main = InferenceService(preferences: preferences, models: models, idleUnloadInterval: nil, makeBackend: makeBackend)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func makeBackend(_ selection: InferenceService.Selection) throws -> CompletionBackend {
        if selection.provider == .llama, selection.fileURL == nil {
            throw InferenceService.LoadError.modelNotDownloaded(selection.modelName)
        }
        loaded.append(selection.modelID)
        return FakeBackend(kind: selection.provider)
    }

    private func makeModel(memory: UInt64 = 16_000_000_000, apple: Bool = false) -> RewriteModel {
        RewriteModel(main: main, models: models, memory: memory, appleIsAvailable: { apple }, makeBackend: makeBackend)
    }

    private func install(_ files: String...) throws {
        for file in files { try Data([0]).write(to: folder.appendingPathComponent(file)) }
        models.refresh()
    }

    func testAChatModelDoesBoth() async throws {
        try install(chatFile)
        preferences.selectedModelID = "gemma-4-e2b"
        await main.reload()
        let model = makeModel()
        XCTAssertNil(model.problem)
        let backend = try await model.load()
        XCTAssertTrue(backend === main.backend)
        XCTAssertEqual(loaded, ["gemma-4-e2b"], "no second copy")
    }

    func testABaseModelLeavesRewritingToTheChatModel() async throws {
        try install(baseFile, chatFile)
        await main.reload()
        let model = makeModel(apple: true)
        XCTAssertNil(model.problem, "it can be loaded")
        XCTAssertNil(model.backend)
        let backend = try await model.load()
        XCTAssertEqual(loaded, ["gemma-4-e2b-base", "gemma-4-e2b"])
        XCTAssertTrue(backend === model.backend)
        XCTAssertFalse(backend === main.backend)
        XCTAssertEqual(main.status, .ready, "enough memory for both")
        model.unload()
        XCTAssertFalse(backend.isReady)
    }

    func testWithLittleMemoryTheSuggestionModelSleepsMeanwhile() async throws {
        try install(baseFile, chatFile)
        await main.reload()
        _ = try await makeModel(memory: 8_589_934_592).load()
        XCTAssertTrue(main.isAsleep)
        XCTAssertNil(main.backend, "the next request wakes it")
        for _ in 0..<50 where main.status != .ready { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(main.status, .ready)
    }

    func testWithoutAChatModelAppleIntelligenceRewrites() async throws {
        try install(baseFile)
        await main.reload()
        let backend = try await makeModel(apple: true).load()
        XCTAssertEqual(backend.kind, .apple)
    }

    func testSaysWhichModelIsMissing() async throws {
        try install(baseFile)
        await main.reload()
        let model = makeModel()
        XCTAssertEqual(model.missingModel, "Gemma 4 E2B")
        XCTAssertEqual(model.problem, "Rewrite needs a second model. Download Gemma 4 E2B in Settings › Models.")
        do {
            _ = try await model.load()
            XCTFail("nothing to load")
        } catch {}
        XCTAssertEqual(loaded, ["gemma-4-e2b-base"])
    }

    func testNamesTheProblemOfTheSuggestionModel() async {
        preferences.selectedModelID = "gemma-4-e2b"
        await main.reload()
        XCTAssertEqual(makeModel().problem, "No model loaded. Open Settings › Models.")

        preferences.provider = .ollama
        let failure = LocalServerError.notRunning(.ollama)
        let server = InferenceService(preferences: preferences, models: models, makeBackend: { _ in throw failure })
        await server.reload()
        let model = RewriteModel(main: server, models: models, appleIsAvailable: { false })
        XCTAssertEqual(model.problem, failure.localizedDescription)
    }
}
