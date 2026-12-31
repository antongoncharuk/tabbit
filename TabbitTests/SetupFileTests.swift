import XCTest
@testable import Tabbit

@MainActor
final class SetupFileTests: XCTestCase {
    private func makePreferences() -> Preferences {
        let name = "SetupFileTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return Preferences(defaults: defaults)
    }

    private func filledPreferences() -> Preferences {
        let preferences = makePreferences()
        preferences.userName = "Maya Rossi"
        preferences.setAboutMe("maya@example.com", for: .email)
        preferences.learnedWords = ["Kaan", "BZZ"]
        preferences.learnedPhrases = ["see you at the station"]
        preferences.textShortcuts = [TextShortcut(trigger: ";addr", expansion: "12 Elm Street\n8001 Zurich")]
        preferences.rewritePresets = [RewritePreset(id: .custom(UUID()), ownName: "Pirate", ownPrompt: "Write like a pirate.")]
            + RewritePreset.defaults
        preferences.writingStyleDefault = .short
        preferences.writingStyleApps = [AppWritingStyle(bundleID: "com.example.chat", name: "Chat", style: .casual),
                                        AppWritingStyle(bundleID: "com.example.new", name: "New", style: nil)]
        preferences.writingInstructions = "I write short."
        preferences.writingInstructionsApps = [AppInstructions(bundleID: "com.example.chat", text: "No capitals.")]
        preferences.blockedApps = [BlockedApp(bundleID: "com.example.bank", name: "Bank")]
        preferences.blockedSites = ["example.com"]
        return preferences
    }

    func testASavedSetupArrivesWholeOnAFreshMac() throws {
        let old = filledPreferences()
        let new = makePreferences()
        new.blockedApps = []
        new.blockedSites = []
        try SetupFile.read(SetupFile(preferences: old).data()).add(to: new)
        XCTAssertEqual(SetupFile(preferences: new), SetupFile(preferences: old))
    }

    func testWhatThisMacAlreadyHasStays() throws {
        let here = makePreferences()
        here.userName = "Kai"
        here.setAboutMe("kai@example.com", for: .email)
        here.learnedWords = ["KAAN"]
        here.textShortcuts = [TextShortcut(trigger: ";ADDR", expansion: "Somewhere else")]
        here.writingStyleDefault = .professional
        here.writingInstructions = "I write long."
        here.rewritePresets = [RewritePreset(id: .translate)] + RewritePreset.defaults.filter { $0.id != .translate }
        SetupFile(preferences: filledPreferences()).add(to: here)

        XCTAssertEqual(here.userName, "Kai")
        XCTAssertEqual(here.aboutMe(.email), "kai@example.com")
        XCTAssertEqual(here.learnedWords, ["KAAN", "BZZ"])
        XCTAssertEqual(here.textShortcuts.map(\.expansion), ["Somewhere else"])
        XCTAssertEqual(here.writingStyleDefault, .professional)
        XCTAssertEqual(here.writingInstructions, "I write long.")
        XCTAssertEqual(here.rewritePresets.first?.id, .translate)
        XCTAssertEqual(here.rewritePresets.last?.name, "Pirate")
    }

    func testOpeningTheSameFileTwiceAddsNothingTheSecondTime() {
        let file = SetupFile(preferences: filledPreferences())
        let preferences = makePreferences()
        file.add(to: preferences)
        let once = SetupFile(preferences: preferences)
        file.add(to: preferences)
        XCTAssertEqual(SetupFile(preferences: preferences), once)
    }

    func testAFullWordListKeepsItsOldWords() {
        let preferences = makePreferences()
        preferences.learnedWords = (0..<VocabularyStore.maximumWords).map { "Word\($0)" }
        var file = SetupFile()
        file.learnedWords = ["Newcomer"]
        file.add(to: preferences)
        XCTAssertEqual(preferences.learnedWords.first, "Word0")
        XCTAssertFalse(preferences.learnedWords.contains("Newcomer"))
    }

    func testEntriesThisVersionDoesNotKnowAreLeftOutOnTheirOwn() throws {
        let json = """
        {"tabbitSetup": 1, "learnedWords": ["Kaan", 7], "writingStyle": "poetic", "somethingNew": true,
         "textShortcuts": [{"trigger": "noMark", "expansion": "x"}, {"trigger": ";ok", "expansion": "fine"}],
         "rewritePresets": [{"id": "tone-from-the-future"}], "blockedSites": ["https://www.Example.com/a", "not a site"]}
        """
        let preferences = makePreferences()
        preferences.blockedSites = []
        try SetupFile.read(Data(json.utf8)).add(to: preferences)
        XCTAssertEqual(preferences.learnedWords, ["Kaan"])
        XCTAssertEqual(preferences.writingStyleDefault, .automatic)
        XCTAssertEqual(preferences.textShortcuts.map(\.trigger), [";ok"])
        XCTAssertEqual(preferences.rewritePresets, RewritePreset.defaults)
        XCTAssertEqual(preferences.blockedSites, ["example.com"])
    }

    func testOtherFilesAndNewerSetupsAreRefused() {
        for (text, problem) in [("hello", SetupFile.Problem.notASetup), ("{\"learnedWords\": [\"Kaan\"]}", .notASetup),
                                ("{\"tabbitSetup\": 99}", .tooNew)] {
            XCTAssertThrowsError(try SetupFile.read(Data(text.utf8)), text) { XCTAssertEqual($0 as? SetupFile.Problem, problem) }
        }
    }
}
