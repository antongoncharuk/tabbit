import Foundation

/// Works out what the user typed before an "=" ("15% of 80 =" → 12, "5 km in miles =" → 3.11 miles). Plain
/// arithmetic, no model. Says nothing where the text could mean something else: a wrong number is worse than none.
enum QuickMath {
    /// - Returns: what goes in at the caret, with a space before it where the "=" has one.
    static func suggestion(prefix: String, suffix: String, locale: Locale = .autoupdatingCurrent) -> String? {
        guard suffix.prefix(while: { !$0.isNewline }).allSatisfy(\.isWhitespace) else { return nil }
        let line = prefix.suffix(maxLength).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).last ?? ""
        var body = line
        while body.last.map(CaretPosition.isHorizontalSpace) == true { body.removeLast() }
        let endsInSpace = body.endIndex < line.endIndex
        guard body.popLast() == "=" else { return nil }
        guard let answer = answer(to: body, format: MathNumberFormat(locale: locale)) else { return nil }
        return !endsInSpace && body.last.map(CaretPosition.isHorizontalSpace) == true ? " " + answer : answer
    }

    private static let maxLength = 120

    /// The longest end of the line that is a whole calculation. Nothing when what comes before it belongs to it too
    /// ("people x 3 + 4", "12 3*4").
    private static func answer(to line: Substring, format: MathNumberFormat) -> String? {
        var start = line.startIndex
        while start < line.endIndex {
            if !line[start].isWhitespace, isBoundary(line[..<start]) {
                let text = line[start...]
                if let conversion = UnitConversion.answer(to: text, format: format) {
                    return standsAlone(after: line[..<start]) ? conversion : nil
                }
                if let result = MathParser.evaluate(text, format: format) {
                    return standsAlone(after: line[..<start]) ? result : nil
                }
            }
            start = line.index(after: start)
        }
        return nil
    }

    private static func isBoundary(_ before: Substring) -> Bool {
        guard let last = before.last else { return true }
        return last.isWhitespace || "([{\"'“‘«„:".contains(last)
    }

    private static func standsAlone(after before: Substring) -> Bool {
        let words = before.split(whereSeparator: \.isWhitespace)
        guard let last = words.last, let mark = last.last else { return true }
        // A list item: "- 3 * 4 =" or "1. 3 * 4 =".
        if words.count == 1, last == "-" || last == "*" || last == "•" || last == "–" { return true }
        if words.count == 1, mark == "." || mark == ")", last.dropLast().allSatisfy(\.isNumber) { return true }
        if mark.isNumber || "+-−–*×·/÷^%.,".contains(mark) { return false }
        return !MathParser.joiningWords.contains(last.lowercased())
    }
}

/// How numbers are written, taken from the calculation itself and from the Mac's region where that leaves it open.
struct MathNumberFormat {
    private(set) var decimalMark: Character
    private let localeGrouping: Character?
    private var groupingMark: Character?
    /// Every number with decimals so far had two of them: an amount of money.
    private var looksLikeMoney = true
    private var hasDecimals = false

    init(locale: Locale) {
        decimalMark = locale.decimalSeparator?.first ?? "."
        localeGrouping = locale.groupingSeparator?.first
    }

    private static let apostrophes: Set<Character> = ["'", "’"]
    private static let spaces: Set<Character> = [" ", "\u{00A0}", "\u{202F}"]

    /// Reads "1234.5", "1,234.50", "1.234,50", "1'234.50" and "1 234,50". Nil for anything that is not clearly one number.
    mutating func number(from text: Substring) -> Decimal? {
        var text = String(text)
        let isGroupedBySpaces = text.contains(where: Self.spaces.contains)
        if isGroupedBySpaces || text.contains(where: Self.apostrophes.contains) {
            let whole = text.prefix { $0 != "." && $0 != "," }
            let groups = whole.split(omittingEmptySubsequences: false) { Self.spaces.contains($0) || Self.apostrophes.contains($0) }
            guard Self.areGroups(groups) else { return nil }
            if !isGroupedBySpaces { groupingMark = whole.first(where: Self.apostrophes.contains) }
            text = groups.joined() + text.dropFirst(whole.count)
        }
        let marks = text.filter { $0 == "." || $0 == "," }
        var decimal: Character?
        if let last = marks.last {
            let first = marks[marks.startIndex]
            let isRepeated = marks.count > 1 && first == last
            let digits = text.split(separator: last, omittingEmptySubsequences: false)
            let mayBeGrouping = Self.areGroups(digits) && digits[0] != "0"
            if isRepeated || (marks.count == 1 && mayBeGrouping && last == localeGrouping) {
                guard mayBeGrouping else { return nil }
                groupingMark = last
                text.removeAll { $0 == last }
            } else {
                if marks.count > 1 {
                    guard marks.filter({ $0 == last }).count == 1,
                          Self.areGroups(digits[0].split(separator: first, omittingEmptySubsequences: false)) else { return nil }
                    groupingMark = first
                    text.removeAll { $0 == first }
                }
                decimal = last
            }
        }
        if let decimal {
            decimalMark = decimal
            hasDecimals = true
            let places = text.split(separator: decimal, omittingEmptySubsequences: false).last?.count ?? 0
            if places != 2 { looksLikeMoney = false }
            text = text.replacingOccurrences(of: String(decimal), with: ".")
        }
        guard text.count <= 18, text.first?.isNumber == true, text.last?.isNumber == true else { return nil }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func areGroups(_ parts: [Substring]) -> Bool {
        guard parts.count > 1, let first = parts.first, (1...3).contains(first.count) else { return false }
        return parts.dropFirst().allSatisfy { $0.count == 3 }
    }

    /// Exact up to six decimals, otherwise rounded: two decimals, or four significant digits below 1.
    func string(from value: Decimal, isExact: Bool = true) -> String? {
        guard value.isFinite, abs(value) < Decimal(sign: .plus, exponent: 15, significand: 1) else { return nil }
        var rounded = Self.rounded(value, to: 6)
        if !isExact || rounded != value {
            var places = 2
            if abs(value) < 1, value != 0 {
                var size = abs(value)
                places = 4
                while size < Decimal(string: "0.1")!, places < 10 { size *= 10; places += 1 }
            }
            rounded = Self.rounded(value, to: places)
            if rounded == 0, value != 0 { return nil }
        }
        var text = NSDecimalNumber(decimal: abs(rounded)).description(withLocale: Locale(identifier: "en_US_POSIX"))
        guard !text.contains("e"), !text.contains("E") else { return nil }
        var fraction = ""
        if let point = text.firstIndex(of: ".") {
            fraction = String(text[text.index(after: point)...])
            text = String(text[..<point])
        }
        // "19.90 * 3" is 59.70, not 59.7.
        if hasDecimals, looksLikeMoney, fraction.count == 1 { fraction += "0" }
        if let groupingMark { text = Self.grouped(text, by: groupingMark) }
        return (rounded < 0 ? "-" : "") + text + (fraction.isEmpty ? "" : String(decimalMark) + fraction)
    }

    private static func rounded(_ value: Decimal, to places: Int) -> Decimal {
        var value = value
        var result = Decimal()
        NSDecimalRound(&result, &value, places, .plain)
        return result
    }

    private static func grouped(_ digits: String, by mark: Character) -> String {
        var result = ""
        for (index, digit) in digits.enumerated() {
            if index > 0, (digits.count - index).isMultiple(of: 3) { result.append(mark) }
            result.append(digit)
        }
        return result
    }
}

/// + − × ÷ ^, brackets and percent, with the usual order. "80 + 20%" adds 20 % of 80, as on a pocket calculator.
private struct MathParser {
    private enum Token: Equatable {
        case number(Decimal)
        case plus, minus, times, divide, power, open, close, percent, of
    }

    /// Words that tie a number to the one before it.
    static let joiningWords: Set<String> = ["of", "von", "de", "di", "x", "mal", "times", "plus", "minus", "by", "durch"]
    private static let ofWords: Set<String> = ["of", "von", "de", "di", "du", "del"]
    private static let currencySymbols: Set<Character> = ["$", "€", "£", "¥"]
    private static let maxDepth = 12

    private var tokens: [Token] = []
    private var index = 0
    private var depth = 0
    private var operations = 0

    /// Nil unless all of `text` is one calculation with something to work out.
    static func evaluate(_ text: Substring, format: MathNumberFormat) -> String? {
        guard !isDateOrPhoneNumber(text) else { return nil }
        var format = format
        var parser = MathParser()
        var currency: (symbol: Character, isInFront: Bool)?
        guard parser.read(text, format: &format, currency: &currency),
              let value = parser.sum(), parser.index == parser.tokens.count, parser.operations > 0,
              let number = format.string(from: value) else { return nil }
        guard let currency else { return number }
        guard currency.isInFront else { return number + String(currency.symbol) }
        return number.hasPrefix("-") ? "-\(currency.symbol)\(number.dropFirst())" : "\(currency.symbol)\(number)"
    }

    /// "2026-12-31", "31/12/2026", "044-123-45-67": numbers joined by the same mark without spaces.
    private static func isDateOrPhoneNumber(_ text: Substring) -> Bool {
        let text = text.trimmingCharacters(in: .whitespaces)
        return ["-", "–", "/"].contains { (mark: Character) in
            let parts = text.split(separator: mark, omittingEmptySubsequences: false)
            guard parts.count > 2, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return false }
            return mark == "/" || parts.contains { $0.count == 4 || $0.first == "0" }
        }
    }

    private mutating func read(_ text: Substring, format: inout MathNumberFormat,
                               currency: inout (symbol: Character, isInFront: Bool)?) -> Bool {
        var rest = text
        while let character = rest.first {
            if character.isWhitespace { rest.removeFirst(); continue }
            if character.isASCII, character.isNumber {
                let digits = Self.numberPrefix(of: rest)
                guard let number = format.number(from: digits) else { return false }
                tokens.append(.number(number))
                rest = rest[digits.endIndex...]
                continue
            }
            if Self.currencySymbols.contains(character) {
                rest.removeFirst()
                let isInFront = rest.first?.isNumber == true
                if !isInFront { guard case .number = tokens.last else { return false } }
                if let currency, currency.symbol != character || currency.isInFront != isInFront { return false }
                currency = (character, isInFront)
                continue
            }
            if character.isLetter {
                let word = rest.prefix(while: \.isLetter)
                switch word.lowercased() {
                case "x": tokens.append(.times)
                case let word where Self.ofWords.contains(word): tokens.append(.of)
                default: return false
                }
                rest = rest[word.endIndex...]
                continue
            }
            rest.removeFirst()
            switch character {
            case "+": tokens.append(.plus)
            case "-", "−", "–":
                // A minus sign belongs to its number: "- 3" at the start is a list item.
                if tokens.isEmpty, rest.first?.isWhitespace != false { return false }
                tokens.append(.minus)
            case "*", "×", "·": tokens.append(.times)
            case "/", "÷": tokens.append(.divide)
            case "^": tokens.append(.power)
            case "(": tokens.append(.open)
            case ")": tokens.append(.close)
            case "%": tokens.append(.percent)
            default: return false
            }
        }
        return !tokens.isEmpty
    }

    /// Digits with the marks between them; a space only before a group of exactly three.
    private static func numberPrefix(of text: Substring) -> Substring {
        var end = text.startIndex
        while end < text.endIndex {
            if text[end].isASCII, text[end].isNumber { end = text.index(after: end); continue }
            let next = text.index(after: end)
            guard next < text.endIndex, text[next].isASCII, text[next].isNumber else { break }
            if ".,'’".contains(text[end]) { end = next; continue }
            guard " \u{00A0}\u{202F}".contains(text[end]), text[next...].prefix(while: \.isNumber).count == 3 else { break }
            end = next
        }
        return text[..<end]
    }

    private var next: Token? { index < tokens.count ? tokens[index] : nil }

    private mutating func take(_ token: Token) -> Bool {
        guard next == token else { return false }
        index += 1
        return true
    }

    private mutating func sum() -> Decimal? {
        guard var value = product()?.value else { return nil }
        while next == .plus || next == .minus {
            let isPlus = next == .plus
            index += 1
            guard let term = product() else { return nil }
            operations += 1
            let amount = term.isPercent ? value * term.value : term.value
            value = isPlus ? value + amount : value - amount
        }
        return value
    }

    private mutating func product() -> (value: Decimal, isPercent: Bool)? {
        guard var term = signed() else { return nil }
        while let token = next, token == .times || token == .divide || token == .of {
            index += 1
            // "15 of 80" is no calculation.
            if token == .of, !term.isPercent { return nil }
            guard let factor = signed() else { return nil }
            operations += 1
            if token == .divide {
                guard factor.value != 0 else { return nil }
                term = (term.value / factor.value, false)
            } else {
                term = (term.value * factor.value, false)
            }
        }
        return term
    }

    private mutating func signed() -> (value: Decimal, isPercent: Bool)? {
        if take(.minus) { return raised().map { (-$0.value, $0.isPercent) } }
        return raised()
    }

    private mutating func raised() -> (value: Decimal, isPercent: Bool)? {
        guard let base = atom() else { return nil }
        guard take(.power) else { return base }
        let isNegative = take(.minus)
        guard let exponent = atom(), !exponent.isPercent, !base.isPercent, next != .power,
              let whole = Int(exactly: NSDecimalNumber(decimal: exponent.value).doubleValue), (0...64).contains(whole),
              abs(base.value) <= 1_000_000 else { return nil }
        operations += 1
        var result = Decimal(1)
        for _ in 0..<whole {
            result *= base.value
            guard result.isFinite, abs(result) < Decimal(sign: .plus, exponent: 30, significand: 1) else { return nil }
        }
        guard isNegative else { return (result, false) }
        return result == 0 ? nil : (1 / result, false)
    }

    private mutating func atom() -> (value: Decimal, isPercent: Bool)? {
        var value: Decimal
        if case .number(let number) = next {
            index += 1
            value = number
        } else if take(.open) {
            depth += 1
            guard depth <= Self.maxDepth, let inner = sum(), take(.close) else { return nil }
            depth -= 1
            value = inner
        } else {
            return nil
        }
        guard take(.percent) else { return (value, false) }
        value /= 100
        return (value, true)
    }
}

/// "5 km in miles", "20 °C in °F", "3 lbs to kg".
private enum UnitConversion {
    private static let connectors: Set<String> = ["in", "to", "en", "nach", "into"]

    /// Ends in the unit as the user wrote it.
    static func answer(to text: Substring, format: MathNumberFormat) -> String? {
        var format = format
        let isNegative = text.first == "-" || text.first == "−"
        let body = isNegative ? text.dropFirst() : text
        let digits = body.prefix { $0.isNumber || ".,'’".contains($0) }
        guard !digits.isEmpty, let number = format.number(from: digits) else { return nil }
        let words = body[digits.endIndex...].split(whereSeparator: \.isWhitespace)
        guard let middle = words.firstIndex(where: { connectors.contains($0.lowercased()) }), middle > 0,
              middle < words.count - 1 else { return nil }
        let target = words[(middle + 1)...].joined(separator: " ")
        guard let from = unit(words[..<middle].joined(separator: " ")), let to = unit(target), from != to,
              type(of: from) == type(of: to) else { return nil }
        let amount = NSDecimalNumber(decimal: number).doubleValue * (isNegative ? -1 : 1)
        guard amount >= 0 || from is UnitTemperature else { return nil }
        let result = to.converter.value(fromBaseUnitValue: from.converter.baseUnitValue(fromValue: amount))
        // Twelve digits: the noise of the conversion ("0.30000000000000004") is not part of the answer.
        guard result.isFinite, let value = Decimal(string: String(format: "%.12g", result), locale: Locale(identifier: "en_US_POSIX")),
              let written = format.string(from: value, isExact: false) else { return nil }
        return "\(written) \(target)"
    }

    private static func unit(_ name: String) -> Dimension? {
        // "Mb" is no "mb", but nobody means anything else by "KM" or "Miles".
        units[name] ?? units[name.lowercased()]
    }

    private static let units: [String: Dimension] = {
        let groups: [(Dimension, [String])] = [
            (UnitLength.millimeters, ["mm", "millimeter", "millimeters", "millimetre", "millimetres"]),
            (UnitLength.centimeters, ["cm", "centimeter", "centimeters", "centimetre", "centimetres", "zentimeter"]),
            (UnitLength.meters, ["m", "meter", "meters", "metre", "metres", "mètres", "metri", "metros"]),
            (UnitLength.kilometers, ["km", "kilometer", "kilometers", "kilometre", "kilometres", "kilomètres", "chilometri", "kilómetros"]),
            (UnitLength.inches, ["inch", "inches", "zoll", "pouces", "pollici", "pulgadas"]),
            (UnitLength.feet, ["ft", "foot", "feet", "fuss", "fuß"]),
            (UnitLength.yards, ["yd", "yard", "yards"]),
            (UnitLength.miles, ["mi", "mile", "miles", "meile", "meilen", "miglia", "millas"]),
            (UnitMass.grams, ["g", "gram", "grams", "gramm", "grammes", "grammi", "gramos"]),
            (UnitMass.kilograms, ["kg", "kilo", "kilos", "kilogram", "kilograms", "kilogramm", "chili"]),
            (UnitMass.ounces, ["oz", "ounce", "ounces", "unzen"]),
            (UnitMass.pounds, ["lb", "lbs", "pound", "pounds", "livres", "libbre", "libras"]),
            (UnitTemperature.celsius, ["°c", "c", "celsius", "degrees celsius", "grad celsius"]),
            (UnitTemperature.fahrenheit, ["°f", "f", "fahrenheit", "degrees fahrenheit", "grad fahrenheit"]),
            (UnitVolume.milliliters, ["ml", "milliliter", "milliliters", "millilitres"]),
            (UnitVolume.liters, ["l", "liter", "liters", "litre", "litres", "litri", "litros"]),
            (UnitVolume.fluidOunces, ["fl oz"]),
            (UnitVolume.cups, ["cup", "cups"]),
            (UnitVolume.gallons, ["gal", "gallon", "gallons", "gallonen"]),
            (UnitSpeed.kilometersPerHour, ["km/h", "kmh", "kph"]),
            (UnitSpeed.milesPerHour, ["mph"]),
            (UnitSpeed.metersPerSecond, ["m/s"]),
            (UnitArea.squareMeters, ["m²", "m2", "sqm", "square meters", "square metres", "quadratmeter"]),
            (UnitArea.squareFeet, ["ft²", "ft2", "sq ft", "sqft", "square feet"]),
            (UnitArea.hectares, ["ha", "hectare", "hectares", "hektar", "hektaren"]),
            (UnitArea.acres, ["acre", "acres"]),
            (UnitDuration.seconds, ["s", "sec", "seconds", "sekunden", "secondes", "secondi", "segundos"]),
            (UnitDuration.minutes, ["min", "minutes", "minuten", "minuti", "minutos"]),
            (UnitDuration.hours, ["h", "hour", "hours", "stunden", "heures", "ore", "horas"]),
        ]
        var units: [String: Dimension] = [:]
        for (unit, names) in groups {
            for name in names { units[name] = unit }
        }
        return units
    }()
}
