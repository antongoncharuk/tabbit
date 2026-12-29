import AppKit

/// What a key press means while the rewrite panel is key. Pure mapping, unit-tested.
enum RewriteKeyCommand: Equatable {
    case choosePreset(RewritePreset.ID)
    /// The Translate chip's number key: shows the language row, or the presets again.
    case toggleLanguages
    case chooseLanguage(WritingLanguage)
    case replace
    case copy
    case retry
    /// Marks what the rewrite changed, or shows the plain result again.
    case toggleChanges
    case close
    /// Esc while a preset is being named: only the naming stops.
    case cancelNaming
    /// Printable characters typed outside the instruction field start a custom instruction.
    case typeInstruction(String)
    /// Return held down: saving a preset with it must not go on to run the instruction or replace the selection.
    case ignore

    private enum KeyCode {
        static let escape: UInt16 = 53
        static let returnKey: UInt16 = 36
        static let keypadEnter: UInt16 = 76
    }

    /// - Parameters:
    ///   - isRepeat: the key is being held down.
    ///   - isEditingText: a text field has focus; it then gets every key except Esc and a held Return.
    ///   - hasResult: a finished rewrite is showing, so Replace and Copy are available.
    ///   - canRetry: an instruction has run before.
    ///   - canShowChanges: the finished rewrite can be compared with the selection.
    ///   - isNaming: the "Save as preset" name row is open.
    ///   - presets: the presets in the panel, in order.
    ///   - languages: the language chips in order while they show; nil while the presets show.
    static func command(
        keyCode: UInt16,
        characters: String?,
        modifiers: NSEvent.ModifierFlags,
        isRepeat: Bool = false,
        isEditingText: Bool,
        hasResult: Bool,
        canRetry: Bool,
        canShowChanges: Bool = false,
        isNaming: Bool = false,
        presets: [RewritePreset],
        languages: [WritingLanguage]? = nil
    ) -> RewriteKeyCommand? {
        if keyCode == KeyCode.escape { return isNaming ? .cancelNaming : .close }
        let isReturn = keyCode == KeyCode.returnKey || keyCode == KeyCode.keypadEnter
        if isReturn, isRepeat { return .ignore }
        if isEditingText { return nil }

        let flags = modifiers.intersection([.command, .option, .control, .shift])
        if flags == .command {
            switch characters?.lowercased() {
            case "c": return hasResult ? .copy : nil
            case "r": return canRetry ? .retry : nil
            case "d": return canShowChanges ? .toggleChanges : nil
            default: return nil
            }
        }
        guard flags.isDisjoint(with: [.command, .control, .option]) else { return nil }

        if isReturn {
            return hasResult ? .replace : nil
        }
        guard let characters, !characters.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        if let number = Int(characters) {
            if let languages {
                // The presets do not show: their numbers pick languages, or type like any other key.
                if languages.indices.contains(number - 1) { return .chooseLanguage(languages[number - 1]) }
                if number == RewritePresetKeys.backNumber(in: presets, languageCount: languages.count) { return .toggleLanguages }
            } else if let preset = RewritePresetKeys.preset(for: number, in: presets) {
                return preset.id == .translate ? .toggleLanguages : .choosePreset(preset.id)
            }
        }
        let isPrintable = characters.unicodeScalars.allSatisfy {
            !CharacterSet.controlCharacters.contains($0) && !(0xF700...0xF8FF).contains($0.value)
        }
        return isPrintable ? .typeInstruction(characters) : nil
    }
}
