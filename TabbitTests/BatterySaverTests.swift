import SwiftUI
import XCTest
@testable import Tabbit

@MainActor
final class BatterySaverTests: XCTestCase {
    func testOnlyInLowPowerModeAndOnlyWhenAsked() {
        let suite = "BatterySaverTests-\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let prefs = Preferences(defaults: UserDefaults(suiteName: suite)!)
        var isLow = true
        prefs.isLowPowerMode = { isLow }
        XCTAssertFalse(prefs.savesBattery, "off until the user turns it on")
        XCTAssertEqual(prefs.effectiveSuggestionLength, 6)
        XCTAssertEqual(prefs.effectiveTriggerDelayMs, 0)
        XCTAssertTrue(prefs.readsScreen)

        prefs.savesBattery = true
        XCTAssertEqual(prefs.effectiveSuggestionLength, 3)
        XCTAssertEqual(prefs.effectiveTriggerDelayMs, 300)
        XCTAssertFalse(prefs.readsScreen)
        XCTAssertEqual(prefs.suggestionLength, 6, "the user's own setting stays")
        prefs.suggestionLength = 2
        prefs.triggerDelayMs = 800
        XCTAssertEqual(prefs.effectiveSuggestionLength, 2, "a shorter length of their own counts")
        XCTAssertEqual(prefs.effectiveTriggerDelayMs, 800)

        isLow = false
        XCTAssertEqual(prefs.effectiveSuggestionLength, 2)
        XCTAssertTrue(prefs.readsScreen)
        XCTAssertTrue(Preferences(defaults: UserDefaults(suiteName: suite)!).savesBattery, "kept")
    }

    func testTheModelIsAskedForFewerWords() async {
        let h = EngineHarness(replies: [[" soon"]])
        h.preferences.isLowPowerMode = { true }
        h.preferences.savesBattery = true
        h.type("See you")
        await h.waitUntil("the model was asked") { !h.backend.requests.isEmpty }
        XCTAssertEqual(h.backend.requests.last?.maxWords, 3)
    }

    /// Review picture of the settings rows with TEST_RUNNER_TABBIT_GENERAL_RENDER=/some/folder.
    func testWritesTheSettingsFileSectionWhenAsked() throws {
        guard let folder = ProcessInfo.processInfo.environment["TABBIT_GENERAL_RENDER"] else {
            throw XCTSkip("set TABBIT_GENERAL_RENDER=/some/folder to write review PNGs")
        }
        let prefs = Preferences(defaults: UserDefaults(suiteName: "BatteryRender-\(UUID().uuidString)")!)
        let size = CGSize(width: 620, height: 260)
        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let view = VStack(alignment: .leading, spacing: 20) {
                SettingsCard { BatterySaverRow(preferences: prefs) }
                SettingsFileSection(preferences: prefs)
            }.padding(24).frame(width: size.width, height: size.height, alignment: .top).background(Theme.canvas)
            let data = try XCTUnwrap(SettingsShortcutsRenderTests.png(of: view, size: size, appearance: appearance))
            try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("general-\(suffix).png"))
        }
    }
}
