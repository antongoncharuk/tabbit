import ApplicationServices
import Foundation

/// The slower caret probes, used only when `AXBoundsForRange` around the caret gave nothing usable.
extension AXElement {
    /// The caret's line: its character range and bounds, from `AXInsertionPointLineNumber`
    /// (or `AXLineForIndex`), then `AXRangeForLine` and `AXBoundsForRange`. Two to four IPC calls.
    /// Classic Cocoa text engines (including the ones that draw their own canvas) answer this even when
    /// they give no rect for the empty range at the caret.
    ///
    /// A line that does not hold the caret (a stale `AXInsertionPointLineNumber` right after Return) is
    /// retried once with `AXLineForIndex`, then dropped. `isTimedOut` is set when the app was too slow for a question.
    func caretLine(
        caret: Int, previousCharacterIsNewline: Bool, isTimedOut: inout Bool
    ) -> (range: Range<Int>, bounds: CGRect)? {
        var errors: [AXError] = []
        defer { isTimedOut = errors.contains(.cannotComplete) }
        func ask(_ attribute: String, _ parameter: CFTypeRef) -> CFTypeRef? {
            let answer = answer(attribute, parameter: parameter)
            errors.append(answer.error)
            return answer.value
        }
        func range(ofLine line: Int?) -> Range<Int>? {
            guard let line, line >= 0,
                  let range = AXCast.range(ask(kAXRangeForLineParameterizedAttribute, line as CFNumber)),
                  Self.line(range, holdsCaret: caret, previousCharacterIsNewline: previousCharacterIsNewline)
            else { return nil }
            return range
        }
        func lineForIndex() -> Int? {
            AXCast.int(ask(kAXLineForIndexParameterizedAttribute, caret as CFNumber))
        }
        let insertionPoint = answer(kAXInsertionPointLineNumberAttribute)
        errors.append(insertionPoint.error)
        let insertionLine = AXCast.int(insertionPoint.value)
        let found = insertionLine != nil
            ? range(ofLine: insertionLine) ?? range(ofLine: lineForIndex())
            : range(ofLine: lineForIndex())
        guard let found else { return nil }
        let box = boundsAnswer(for: found)
        errors.append(box.error)
        return box.rect.map { (found, $0) }
    }

    /// True when the caret is on the line of `range`: inside it or at its end, but not just past a line break
    /// that ends it (the caret is then at the start of the next line).
    static func line(_ range: Range<Int>, holdsCaret caret: Int, previousCharacterIsNewline: Bool) -> Bool {
        guard range.lowerBound <= caret, caret <= range.upperBound else { return false }
        return !(caret == range.upperBound && caret > range.lowerBound && previousCharacterIsNewline)
    }

    /// The caret from text markers: a zero-width rect at the caret, or else the piece of text it is in.
    ///
    /// WebKit, Chromium and Electron editors answer this where `AXBoundsForRange` returns zero rects.
    /// The marker lives on the editor or one of its parents, so up to `maxDepth` elements are tried,
    /// stopping at the web area. Native fields have no markers: pass `maxDepth: 1` there, one failing call.
    /// The first element with markers has the last word: Chromium answers from the page's one selection whichever
    /// element is asked, so its parents would only repeat the miss.
    ///
    /// - Parameters:
    ///   - accept: Validates a candidate rect; `isCaret` is true for the empty caret range and
    ///     false for the character before it. Gets the error too, so it can note why there was no rect.
    ///   - hasTimeLeft: Checked before each parent and each further question, so a slow app cannot stall typing.
    func textMarkerCaret(
        maxDepth: Int,
        hasTimeLeft: () -> Bool = { true },
        accept: (_ rect: CGRect?, _ error: AXError, _ isCaret: Bool) -> Bool
    ) -> TextMarkerAnswer {
        var current: AXElement? = self
        for depth in 0..<max(maxDepth, 1) {
            guard let element = current, depth == 0 || hasTimeLeft() else { return TextMarkerAnswer() }
            let (attributes, error) = element.answers([AXExtraAttribute.selectedTextMarkerRange, kAXRoleAttribute, kAXParentAttribute])
            if error == .cannotComplete { return TextMarkerAnswer(isTimedOut: true) }
            if let raw = attributes[AXExtraAttribute.selectedTextMarkerRange],
               CFGetTypeID(raw) == AXTextMarkerRangeGetTypeID() {
                return element.caret(inMarkerRange: unsafeDowncast(raw, to: AXTextMarkerRange.self), field: self,
                                     hasTimeLeft: hasTimeLeft, accept: accept)
            }
            if AXCast.string(attributes[kAXRoleAttribute]) == AXExtraAttribute.webAreaRole { return TextMarkerAnswer() }
            current = AXCast.element(attributes[kAXParentAttribute])
        }
        return TextMarkerAnswer()
    }

    private func caret(
        inMarkerRange range: AXTextMarkerRange,
        field: AXElement,
        hasTimeLeft: () -> Bool,
        accept: (CGRect?, AXError, Bool) -> Bool
    ) -> TextMarkerAnswer {
        var found = TextMarkerAnswer(hasMarkers: true)
        // A real selection has no single caret.
        if let length = AXCast.int(parameterized(AXExtraAttribute.lengthForTextMarkerRange, parameter: range)), length != 0 {
            return found
        }
        let box = markerBounds(range)
        if accept(box.rect, box.error, true), let rect = box.rect {
            found.rect = CGRect(x: rect.minX, y: rect.minY, width: 1, height: rect.height)
            return found
        }
        // The empty range gave a line box or nothing: use the right edge of the character before the caret.
        let caret = AXTextMarkerRangeCopyEndMarker(range)
        if let previous = parameterized(AXExtraAttribute.previousTextMarker, parameter: caret),
           let pair = parameterized(AXExtraAttribute.textMarkerRangeForUnorderedMarkers,
                                    parameter: [previous, caret] as CFArray),
           let character = AXCast.string(parameterized(AXExtraAttribute.stringForTextMarkerRange, parameter: pair)),
           character.last?.isNewline == false {
            let box = markerBounds(pair)
            if accept(box.rect, box.error, false), let rect = box.rect {
                found.rect = CGRect(x: rect.maxX, y: rect.minY, width: 1, height: rect.height)
                return found
            }
        }
        found.run = textRun(at: caret, field: field, hasTimeLeft: hasTimeLeft)
        return found
    }

    /// True when the caret's text marker is at the start of its piece of text, or on an empty line. Chromium and Electron.
    func isCaretAtStartOfText() -> Bool {
        guard let raw = value(AXExtraAttribute.selectedTextMarkerRange), CFGetTypeID(raw) == AXTextMarkerRangeGetTypeID()
        else { return false }
        let caret = AXTextMarkerRangeCopyStartMarker(unsafeDowncast(raw, to: AXTextMarkerRange.self))
        return AXCast.int(parameterized(AXExtraAttribute.indexForTextMarker, parameter: caret)) == 0
    }

    private func markerBounds(_ range: CFTypeRef) -> (rect: CGRect?, error: AXError) {
        let answer = answer(AXExtraAttribute.boundsForTextMarkerRange, parameter: range)
        return (AXCast.rect(answer.value), answer.error)
    }

    /// The piece of text that holds the caret marker, inside `field`. Its frame comes from the page's layout, so
    /// Chromium gives it even while it has no boxes for characters. nil when the caret is not in a piece of text: next to
    /// a picture or a mention, or in a plain text area, which is one element.
    private func textRun(at caret: AXTextMarker, field: AXElement, hasTimeLeft: () -> Bool) -> TextRun? {
        guard hasTimeLeft(),
              let run = AXCast.element(parameterized(AXExtraAttribute.elementForTextMarker, parameter: caret)),
              !CFEqual(run.raw, field.raw), hasTimeLeft()
        else { return nil }
        let attributes = run.values([kAXRoleAttribute, kAXValueAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute])
        guard let origin = AXCast.point(attributes[kAXPositionAttribute]), let size = AXCast.size(attributes[kAXSizeAttribute])
        else { return nil }
        let frame = CGRect(origin: origin, size: size)
        let text = AXCast.string(attributes[kAXValueAttribute]) ?? ""
        switch AXCast.string(attributes[kAXRoleAttribute]) {
        case kAXGroupRole:
            // A paragraph with nothing in it, or a list item with only its bullet. One with other children has the caret
            // beside a mention or a picture instead.
            let children = AXCast.elements(attributes[kAXChildrenAttribute])
            guard text.isEmpty, children.count <= 1 else { return nil }
            guard let child = children.first else { return TextRun(frame: frame, before: "", after: "") }
            guard hasTimeLeft() else { return nil }
            let marker = child.values([kAXRoleAttribute, kAXValueAttribute, kAXPositionAttribute, kAXSizeAttribute])
            guard AXCast.string(marker[kAXRoleAttribute]) == AXExtraAttribute.listMarkerRole else { return nil }
            var bullet: CGRect?
            if let origin = AXCast.point(marker[kAXPositionAttribute]), let size = AXCast.size(marker[kAXSizeAttribute]) {
                bullet = CGRect(origin: origin, size: size)
            }
            return .emptyListItem(frame: frame, bullet: bullet, marker: AXCast.string(marker[kAXValueAttribute]) ?? "")
        case kAXStaticTextRole:
            guard !text.isEmpty, hasTimeLeft(),
                  let whole = parameterized(AXExtraAttribute.textMarkerRangeForElement, parameter: run.raw),
                  CFGetTypeID(whole) == AXTextMarkerRangeGetTypeID(),
                  let head = parameterized(
                    AXExtraAttribute.textMarkerRangeForUnorderedMarkers,
                    parameter: [AXTextMarkerRangeCopyStartMarker(unsafeDowncast(whole, to: AXTextMarkerRange.self)), caret] as CFArray),
                  let before = AXCast.string(parameterized(AXExtraAttribute.stringForTextMarkerRange, parameter: head)),
                  text.hasPrefix(before)
            else { return nil }
            return TextRun(frame: frame, before: before, after: String(text.dropFirst(before.count)))
        default:
            return nil
        }
    }

    /// Most pieces of text asked by `pageHasTextBoxes`.
    static let maxTextsAsked = 6

    /// Whether the visible text of this web area has character boxes, going by its first few pieces of text; nil when
    /// they do not tell. Text geometry is one switch for the whole app, so any text on the page can answer for a field
    /// that cannot. One search and two calls per piece, about 1 ms in VS Code, after the walk up to the web area (24
    /// parents there).
    func pageHasTextBoxes(hasTimeLeft: () -> Bool) -> Bool? {
        guard hasTimeLeft() else { return nil }
        let search: [String: Any] = [
            "AXSearchKey": "AXStaticTextSearchKey", "AXDirection": "AXDirectionNext",
            "AXVisibleOnly": true, "AXImmediateDescendantsOnly": false, "AXResultsLimit": Self.maxTextsAsked,
        ]
        let found = AXCast.elements(parameterized(AXExtraAttribute.elementsForSearchPredicate, parameter: search as CFDictionary))
        var texts: [(frame: CGRect?, box: CGRect?)] = []
        for text in found.prefix(Self.maxTextsAsked) {
            // The text not asked yet may be the one that has boxes.
            guard hasTimeLeft() else { return nil }
            let attributes = text.values([kAXPositionAttribute, kAXSizeAttribute])
            guard let origin = AXCast.point(attributes[kAXPositionAttribute]), let size = AXCast.size(attributes[kAXSizeAttribute])
            else { continue }
            texts.append((CGRect(origin: origin, size: size), text.bounds(for: 0..<1)))
            if Self.hasTextBoxes(texts) == true { return true }
        }
        return Self.hasTextBoxes(texts)
    }

    /// - Parameter texts: The frame of each piece of text, and the box of its first character (nil: no answer).
    static func hasTextBoxes(_ texts: [(frame: CGRect?, box: CGRect?)]) -> Bool? {
        // Text without a size of its own is hidden and has no box either way.
        let boxes = texts.filter { ($0.frame?.width ?? 0) > 0 && ($0.frame?.height ?? 0) > 0 }.compactMap(\.box)
        return boxes.isEmpty ? nil : boxes.contains { $0.height > 0 }
    }
}

/// What `AXElement.textMarkerCaret` found.
struct TextMarkerAnswer {
    /// The exact caret, 1 pt wide.
    var rect: CGRect?
    /// Tells an app without text markers from one that has them and only gave no usable caret this time.
    var hasMarkers = false
    /// The app was too slow to say whether it has text markers.
    var isTimedOut = false
    /// Without an exact caret: the piece of text the caret is in.
    var run: TextRun?
}

/// A stretch of text in one style, or an empty line (no text), with the caret in it.
struct TextRun {
    var frame: CGRect
    var before: String
    var after: String

    var isEmptyLine: Bool { before.isEmpty && after.isEmpty }

    /// The bullets Chromium draws itself, as they read in Accessibility, where editors that keep white space
    /// (`pre-wrap`) add a space. A page that sets "•" as its own marker reads the same but has no gap after it, so there
    /// the caret is up to one font size too far right.
    private static let drawnBullets: Set<String> = ["•", "◦", "■"]
    /// Chromium leaves one font size free after such a bullet, which is in no box. The bullet's box is as tall as the
    /// font, so the gap is taken from its height, zoom included: 0.80 to 0.89 of it in the fonts measured.
    private static let gapPerBulletHeight: CGFloat = 0.87

    /// A list item without text: its line starts after the `bullet` when that is inside the item's frame. Usually the
    /// bullet hangs in the margin to the left of it. `marker` is how the bullet reads: "•", or "2." for a number.
    static func emptyListItem(frame: CGRect, bullet: CGRect?, marker: String) -> TextRun {
        var line = frame
        if let bullet, bullet.minX >= frame.minX, bullet.maxX < frame.maxX {
            let gap = drawnBullets.contains(marker.trimmingCharacters(in: .whitespaces)) ? bullet.height * gapPerBulletHeight : 0
            let start = min(bullet.maxX + gap, frame.maxX)
            line = CGRect(x: start, y: frame.minY, width: frame.maxX - start, height: frame.height)
        }
        return TextRun(frame: line, before: "", after: "")
    }

    /// Whether the app says the caret is on an empty line that `estimate` is not on. The text before the caret reads the
    /// same at the end of a line and on the empty line after it, so the remembered caret alone cannot tell them apart.
    func rulesOut(_ estimate: CGRect) -> Bool {
        isEmptyLine && !(frame.minY..<frame.maxY).contains(estimate.midY)
    }
}
