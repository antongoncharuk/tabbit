import AppKit
import XCTest
@testable import Tabbit

final class RewriteKeyCommandTests: XCTestCase {
    private func command(
        _ keyCode: UInt16,
        _ characters: String?,
        _ modifiers: NSEvent.ModifierFlags = [],
        held: Bool = false,
        editing: Bool = false,
        result: Bool = false,
        retry: Bool = false,
        changes: Bool = false,
        naming: Bool = false,
        presets: [RewritePreset] = RewritePreset.defaults,
        languages: [WritingLanguage]? = nil
    ) -> RewriteKeyCommand? {
        RewriteKeyCommand.command(
            keyCode: keyCode, characters: characters, modifiers: modifiers,
            isRepeat: held, isEditingText: editing, hasResult: result, canRetry: retry,
            canShowChanges: changes, isNaming: naming, presets: presets, languages: languages
        )
    }

    private let langs: [WritingLanguage] = [.german, .french, .italian, .spanish]

    func testNumberKeysPickTones() {
        XCTAssertEqual(command(18, "1"), .choosePreset(.tone(.professional)))
        XCTAssertEqual(command(26, "7"), .choosePreset(.tone(.simplify)))
        // AZERTY: digits need Shift.
        XCTAssertEqual(command(19, "2", .shift), .choosePreset(.tone(.casual)))
        XCTAssertEqual(command(28, "8"), .toggleLanguages, "8 is Translate, the key after the tones")
        XCTAssertEqual(command(25, "9"), .typeInstruction("9"))
    }

    func testTheLanguageRowTakesTheNumberKeys() {
        XCTAssertEqual(command(18, "1", languages: langs), .chooseLanguage(.german))
        XCTAssertEqual(command(21, "4", languages: langs), .chooseLanguage(.spanish))
        // AZERTY: digits need Shift.
        XCTAssertEqual(command(19, "2", .shift, languages: langs), .chooseLanguage(.french))
        XCTAssertEqual(command(23, "5", languages: langs), .typeInstruction("5"), "the tones are hidden")
        XCTAssertEqual(command(26, "7", languages: langs), .typeInstruction("7"))
        XCTAssertEqual(command(28, "8", languages: langs), .toggleLanguages, "8 goes back to the tones")
        XCTAssertNil(command(18, "1", editing: true, languages: langs))
        XCTAssertEqual(command(36, "\r", result: true, languages: langs), .replace)
        XCTAssertEqual(command(23, "5", languages: WritingLanguage.allCases), .chooseLanguage(.spanish))
    }

    func testNumbersFollowThePresetsThatShow() {
        let custom = RewritePreset.ID.custom(UUID())
        let presets = [RewritePreset(id: custom, ownName: "Boss", ownPrompt: "Make it polite."),
                       RewritePreset(id: .translate), RewritePreset(id: .tone(.simplify))]
        XCTAssertEqual(command(18, "1", presets: presets), .choosePreset(custom))
        XCTAssertEqual(command(19, "2", presets: presets), .toggleLanguages)
        XCTAssertEqual(command(20, "3", presets: presets), .choosePreset(.tone(.simplify)))
        XCTAssertEqual(command(21, "4", presets: presets), .typeInstruction("4"), "a freed number types")
        XCTAssertEqual(command(18, "1", presets: []), .typeInstruction("1"), "with everything hidden, digits are text")
        XCTAssertEqual(command(29, "0", presets: presets), .typeInstruction("0"))
    }

    func testTheKeyBackFromTheLanguagesNeverHidesALanguage() {
        let first = [RewritePreset(id: .translate), RewritePreset(id: .tone(.casual))]
        XCTAssertEqual(command(18, "1", presets: first, languages: langs), .chooseLanguage(.german), "languages come first")
        XCTAssertEqual(command(23, "5", presets: first, languages: langs), .toggleLanguages, "the number after the last language")
        XCTAssertEqual(command(23, "5", presets: first, languages: WritingLanguage.allCases), .chooseLanguage(.spanish))
        XCTAssertEqual(command(22, "6", presets: first, languages: WritingLanguage.allCases), .toggleLanguages)
    }

    func testEscapeLeavesTheNamingFirst() {
        XCTAssertEqual(command(53, "\u{1b}", editing: true, naming: true), .cancelNaming)
        XCTAssertEqual(command(53, "\u{1b}", naming: true), .cancelNaming)
    }

    func testHoldingReturnDoesNothingMore() {
        XCTAssertEqual(command(36, "\r", held: true, result: true), .ignore, "the first press may have saved a preset")
        XCTAssertEqual(command(76, "\u{3}", held: true, editing: true, result: true), .ignore)
        XCTAssertNil(command(0, "a", held: true, editing: true), "other keys repeat in a text field")
    }

    func testEscapeAlwaysCloses() {
        XCTAssertEqual(command(53, "\u{1b}"), .close)
        XCTAssertEqual(command(53, "\u{1b}", editing: true), .close)
        XCTAssertEqual(command(53, "\u{1b}", languages: langs), .close, "Esc closes the panel from the language row too")
    }

    func testReturnReplacesOnlyWithAResult() {
        XCTAssertEqual(command(36, "\r", result: true), .replace)
        XCTAssertEqual(command(76, "\u{3}", result: true), .replace)
        XCTAssertNil(command(36, "\r"))
    }

    func testCommandShortcuts() {
        XCTAssertEqual(command(8, "c", .command, result: true), .copy)
        XCTAssertNil(command(8, "c", .command))
        XCTAssertEqual(command(15, "r", .command, retry: true), .retry)
        XCTAssertNil(command(15, "r", .command))
        XCTAssertEqual(command(2, "d", .command, changes: true), .toggleChanges)
        XCTAssertNil(command(2, "d", .command))
        XCTAssertNil(command(2, "d", .command, editing: true, changes: true))
        XCTAssertEqual(command(2, "d", changes: true), .typeInstruction("d"), "a plain letter still types")
        XCTAssertNil(command(12, "q", .command))
    }

    func testTheInstructionFieldGetsKeysWhileEditing() {
        XCTAssertNil(command(18, "1", editing: true))
        XCTAssertNil(command(36, "\r", editing: true, result: true))
        XCTAssertNil(command(8, "c", .command, editing: true, result: true))
    }

    func testTypingStartsAnInstruction() {
        XCTAssertEqual(command(0, "a"), .typeInstruction("a"))
        XCTAssertEqual(command(0, "A", .shift), .typeInstruction("A"))
        XCTAssertNil(command(49, " "))
        XCTAssertNil(command(48, "\t"))
        XCTAssertNil(command(123, "\u{F702}"), "Arrow keys are not text")
        XCTAssertNil(command(0, "a", .control))
        XCTAssertNil(command(0, "å", .option))
    }
}
