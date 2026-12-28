import AppKit
import XCTest
@testable import Tabbit

@MainActor
final class RewritePasteboardTests: XCTestCase {
    private var pasteboard: NSPasteboard!

    override func setUp() async throws {
        pasteboard = NSPasteboard(name: NSPasteboard.Name("RewritePasteboardTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
    }

    override func tearDown() async throws {
        pasteboard.releaseGlobally()
        pasteboard = nil
    }

    func testCopierReadsTheCopiedTextAndPutsTheClipboardBack() async {
        pasteboard.setString("what the user had copied", forType: .string)
        let pasteboard = pasteboard!
        var copyCommands = 0
        let copier = RewriteSelectionCopier(pasteboard: pasteboard, timeout: .seconds(1)) {
            copyCommands += 1
            pasteboard.clearContents()
            pasteboard.setString("the selected text", forType: .string)
        }

        let copied = await copier.copySelection()

        XCTAssertEqual(copyCommands, 1)
        XCTAssertEqual(copied, "the selected text")
        XCTAssertEqual(pasteboard.string(forType: .string), "what the user had copied")
    }

    func testCopierReturnsNilWhenNothingGetsCopied() async {
        pasteboard.setString("untouched", forType: .string)
        let changeCount = pasteboard.changeCount
        let copier = RewriteSelectionCopier(pasteboard: pasteboard, timeout: .milliseconds(60)) {}

        let copied = await copier.copySelection()

        XCTAssertNil(copied)
        XCTAssertEqual(pasteboard.changeCount, changeCount, "Nothing was copied, so the clipboard must not be rewritten")
        XCTAssertEqual(pasteboard.string(forType: .string), "untouched")
    }

    func testCopierWaitsForAppsThatCopyAsynchronously() async {
        let pasteboard = pasteboard!
        let copier = RewriteSelectionCopier(pasteboard: pasteboard, timeout: .seconds(1)) {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(80))
                pasteboard.clearContents()
                pasteboard.setString("late copy", forType: .string)
            }
        }

        let copied = await copier.copySelection()

        XCTAssertEqual(copied, "late copy")
        XCTAssertTrue(pasteboard.pasteboardItems?.isEmpty ?? true, "The empty clipboard is restored")
    }
}
