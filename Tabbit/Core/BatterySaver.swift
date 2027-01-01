import Foundation

/// What changes while the Mac is in Low Power Mode and the user asked Tabbit to save battery: the model runs after a
/// short pause instead of after every key, for fewer words, and nothing on screen is read. The user's own settings stay
/// as they are and count again as soon as Low Power Mode is off.
enum BatterySaver {
    static let minimumDelayMs = 300
    static let maximumWords = 3
}

extension Preferences {
    /// True while the battery is being saved right now.
    var isSavingBattery: Bool { savesBattery && isLowPowerMode() }

    /// Milliseconds to wait after the last key.
    var effectiveTriggerDelayMs: Int {
        max(isSavingBattery ? BatterySaver.minimumDelayMs : 0, triggerDelayMs)
    }

    /// Most words to suggest at once, 1...10.
    var effectiveSuggestionLength: Int {
        min(max(suggestionLength, 1), isSavingBattery ? BatterySaver.maximumWords : 10)
    }

    /// Whether the text in the window may be read right now.
    var readsScreen: Bool { useScreenContext && !isSavingBattery }
}
