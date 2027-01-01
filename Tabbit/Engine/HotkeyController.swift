import KeyboardShortcuts

/// The user-recorded global shortcuts that turn suggestions on and off.
@MainActor
final class HotkeyController {
    private let preferences: Preferences
    private let focus: FocusReading

    /// Called after a shortcut changed whether suggestions run, e.g. to hide the one on screen.
    var onToggle: (() -> Void)?

    init(preferences: Preferences, focus: FocusReading) {
        self.preferences = preferences
        self.focus = focus
    }

    func start() {
        stop()
        KeyboardShortcuts.onKeyUp(for: .toggleGlobally) { [weak self] in self?.toggleGlobally() }
        KeyboardShortcuts.onKeyUp(for: .toggleCurrentApp) { [weak self] in self?.toggleCurrentApp() }
    }

    func stop() {
        KeyboardShortcuts.removeHandler(for: .toggleGlobally)
        KeyboardShortcuts.removeHandler(for: .toggleCurrentApp)
    }

    /// Turns suggestions off everywhere, or back on (which also ends a pause).
    func toggleGlobally() {
        if preferences.isActive {
            preferences.suggestionsEnabled = false
        } else {
            preferences.suggestionsEnabled = true
            preferences.pausedUntil = nil
        }
        onToggle?()
    }

    /// Turns suggestions off in the frontmost app, or back on.
    func toggleCurrentApp() {
        guard let app = focus.frontmostApp(), app.bundleID != Brand.bundleID else { return }
        preferences.setBlocked(!preferences.isBlocked(bundleID: app.bundleID), app: BlockedApp(bundleID: app.bundleID, name: app.name))
        onToggle?()
    }
}
