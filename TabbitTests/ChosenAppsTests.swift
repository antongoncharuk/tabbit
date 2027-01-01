import SwiftUI
import XCTest
@testable import Tabbit

@MainActor
final class ChosenAppsTests: XCTestCase {
    private let notes = BlockedApp(bundleID: "com.apple.Notes", name: "Notes")

    private func makePreferences() -> Preferences {
        let suite = "ChosenAppsTests-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return Preferences(defaults: UserDefaults(suiteName: suite)!)
    }

    func testOnlyChosenAppsAreAllowed() {
        let prefs = makePreferences()
        let terminal = Preferences.defaultBlockedApps[0]
        XCTAssertFalse(prefs.isBlocked(bundleID: notes.bundleID))
        prefs.onlyChosenApps = true
        XCTAssertTrue(prefs.isBlocked(bundleID: notes.bundleID))
        XCTAssertFalse(prefs.isBlocked(bundleID: Brand.bundleID), "Tabbit's own windows have their own rule")

        prefs.setBlocked(false, app: notes)
        prefs.setBlocked(false, app: terminal)
        XCTAssertFalse(prefs.isBlocked(bundleID: notes.bundleID))
        XCTAssertFalse(prefs.isBlocked(bundleID: terminal.bundleID))
        prefs.setBlocked(true, app: notes)
        XCTAssertEqual(prefs.chosenApps, [terminal])

        prefs.onlyChosenApps = false
        XCTAssertEqual(prefs.blockedApps, Preferences.defaultBlockedApps, "the other list was left alone")
        XCTAssertTrue(prefs.isBlocked(bundleID: terminal.bundleID))
    }

    func testTheHotkeyChoosesTheApp() {
        let prefs = makePreferences()
        prefs.onlyChosenApps = true
        let focus = FakeFocus()
        focus.bundleID = notes.bundleID
        focus.appName = notes.name
        let hotkeys = HotkeyController(preferences: prefs, focus: focus)
        hotkeys.toggleCurrentApp()
        XCTAssertEqual(prefs.chosenApps, [notes])
        hotkeys.toggleCurrentApp()
        XCTAssertEqual(prefs.chosenApps, [])
    }

    func testNoSuggestionInAnAppThatIsNotChosen() async {
        let h = EngineHarness(replies: [[" soon"]])
        h.preferences.onlyChosenApps = true
        h.type("See you")
        await h.settle()
        XCTAssertTrue(h.backend.requests.isEmpty)
        h.preferences.setBlocked(false, app: BlockedApp(bundleID: h.focus.bundleID, name: h.focus.appName))
        h.type(" there")
        await h.waitUntil("the model was asked") { !h.backend.requests.isEmpty }
    }

    /// Review pictures of the page with TEST_RUNNER_TABBIT_BLOCKLIST_RENDER=/some/folder.
    func testWritesTheBlocklistPageWhenAsked() throws {
        guard let folder = ProcessInfo.processInfo.environment["TABBIT_BLOCKLIST_RENDER"] else {
            throw XCTSkip("set TABBIT_BLOCKLIST_RENDER=/some/folder to write review PNGs")
        }
        let prefs = makePreferences()
        prefs.onlyChosenApps = true
        prefs.setBlocked(false, app: notes)
        let size = CGSize(width: 620, height: 520)
        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let page = BlocklistPage(preferences: prefs).frame(width: size.width, height: size.height).background(Theme.canvas)
            let data = try XCTUnwrap(SettingsShortcutsRenderTests.png(of: page, size: size, appearance: appearance))
            try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("blocklist-\(suffix).png"))
        }
    }
}
