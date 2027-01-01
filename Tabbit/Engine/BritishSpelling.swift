import Foundation

/// British spelling in English suggestions: "colour", "realise", "travelling". The models mostly write the American way.
///
/// Whole words from a fixed list, plus the -ise rule, so nothing is guessed. Left out where British English has both
/// spellings with different meanings ("program", "check", "tire", "meter", "license", "practice").
enum BritishSpelling {
    /// `text` continues `prefix`. A word the user has started keeps what is typed ("colo" + "r" gives "ur", but
    /// "color" + "ful" stays). A word spelled the American way in `prefix` already, or in `keeping`, stays that way.
    static func applied(to text: String, after prefix: String = "", keeping: [String] = []) -> String {
        let characters = Array(text)
        guard characters.contains(where: \.isLetter) else { return text }
        let typed = String(prefix.reversed().prefix(while: \.isLetter).reversed())
        lazy var own = Set((words(in: prefix.dropLast(typed.count)) + keeping).map { $0.lowercased() })
        var result = ""
        var index = 0
        while index < characters.count {
            guard characters[index].isLetter else {
                result.append(characters[index])
                index += 1
                continue
            }
            let start = index
            while index < characters.count, characters[index].isLetter { index += 1 }
            let part = String(characters[start..<index])
            let begun = start == 0 ? typed : ""
            let word = begun + part
            let before = start == 0 ? prefix.dropLast(typed.count).last : characters[start - 1]
            if let british = british(word), british.hasPrefix(begun), !own.contains(word.lowercased()),
               !isCode(before: before, after: characters[index...]) {
                result += british.dropFirst(begun.count)
            } else {
                result += part
            }
        }
        return result
    }

    /// The British spelling of one American word, or nil when it is the same. Words in
    /// capitals, and ones that are often part of a name, are left alone.
    static func british(_ word: String) -> String? {
        let lower = word.lowercased()
        guard word.dropFirst().allSatisfy(\.isLowercase) else { return nil }
        let isCapital = word.first?.isUppercase == true
        // "Center", "Gray" or "Organization" with a capital is as often a name as the start of a sentence.
        guard !isCapital || !nameLike.contains(lower), let british = listed[lower] ?? ised(lower) else { return nil }
        return isCapital ? british.prefix(1).uppercased() + british.dropFirst() : british
    }

    /// On from the start where people spell the British way.
    static func isDefault(regionCode: String?) -> Bool {
        ["GB", "IE", "AU", "NZ"].contains(regionCode?.uppercased())
    }

    /// Code is written with American words ("color: red").
    static func isCodeEditor(bundleID: String) -> Bool {
        codeEditors.contains(bundleID) || bundleID.hasPrefix("com.jetbrains.")
    }

    /// Whether text whose language is not told yet may be English: "por favor" is not.
    static func mayBeEnglish(_ language: WritingLanguage?, prefix: String) -> Bool {
        if let language { return language == .english }
        return (LanguageDetection.bestGuess(String(prefix.suffix(200))) ?? .english) == .english
    }

    // MARK: The words

    private static let codeEditors: Set<String> = [
        "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.vscodium",
        "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf", "dev.zed.Zed", "com.sublimetext.3", "com.sublimetext.4",
        "com.panic.Nova", "com.barebones.bbedit", "com.google.android.studio", "com.apple.Terminal", "com.googlecode.iterm2",
    ]

    private static let nameLike: Set<String> = [
        "center", "centers", "theater", "theaters", "harbor", "gray", "organization", "defense", "labor", "armor", "catalog",
    ]

    private static func words(in text: Substring) -> [String] { text.split { !$0.isLetter }.map(String.init) }

    /// Part of an address, a file name or code: "background-color", "theater.com", "color_id".
    private static func isCode(before: Character?, after: ArraySlice<Character>) -> Bool {
        if let before, "-_./@#`\\$".contains(before) || before.isNumber { return true }
        guard let next = after.first else { return false }
        if "_/@`(=".contains(next) || next.isNumber { return true }
        return next == "." && after.dropFirst().first?.isLetter == true
    }

    /// "realize" → "realise", "organizations" → "organisations". Not the words that end in -ize everywhere.
    private static func ised(_ word: String) -> String? {
        for ending in ["izations", "ization", "izers", "izer", "izing", "ized", "izes", "ize"] where word.hasSuffix(ending) {
            let stem = word.dropLast(ending.count)
            guard stem.count >= 3, !alwaysZ.contains(stem + "iz") else { return nil }
            return stem + "is" + ending.dropFirst(2)
        }
        return nil
    }

    private static let alwaysZ: Set<String> = [
        "capsiz", "resiz", "downsiz", "upsiz", "oversiz", "undersiz", "supersiz", "rightsiz", "outsiz", "midsiz", "assiz", "beliz",
    ]

    private static let listed: [String: String] = {
        var words: [String: String] = [:]
        func add(_ american: String, _ british: String, _ endings: String...) {
            for ending in endings { words[american + ending] = british + ending }
        }
        // -or, -our. Not before -ous, -ary, -ation and -ific: "humorous", "honorary", "coloration".
        for stem in ["col", "fav", "hon", "lab", "neighb", "hum", "rum", "behavi", "flav", "harb", "endeav", "sav", "vap", "arm",
                     "parl", "od", "cand", "splend", "vig", "rig", "val", "tum", "clam", "savi", "demean", "ard", "ferv", "ranc"] {
            add(stem + "or", stem + "our", "", "s", "ed", "ing")
        }
        add("color", "colour", "ful", "fully", "less")
        add("favor", "favour", "able", "ably", "ite", "ites", "itism")
        add("honor", "honour", "able", "ably")
        add("labor", "labour", "er", "ers")
        add("neighbor", "neighbour", "hood", "hoods", "ly")
        add("behavior", "behaviour", "al", "ally")
        add("flavor", "flavour", "ful", "less", "ings")
        add("humor", "humour", "less")
        add("odor", "odour", "less")
        add("savor", "savour", "y")
        add("armor", "armour", "y")
        // -er, -re.
        for stem in ["cent", "theat", "lit", "fib", "calib", "lust", "spect", "kilomet", "centimet", "millimet", "millilit"] {
            add(stem + "er", stem + "re", "", "s")
        }
        words["centered"] = "centred"
        words["centering"] = "centring"
        words["somber"] = "sombre"
        words["meager"] = "meagre"
        words["maneuver"] = "manoeuvre"
        words["maneuvers"] = "manoeuvres"
        // -yze, -og, -ense.
        for stem in ["anal", "paral", "catal"] { add(stem + "yz", stem + "ys", "e", "es", "ed", "ing", "er", "ers") }
        add("catalog", "catalogue", "", "s")
        add("analog", "analogue", "")
        add("defens", "defenc", "e", "es", "eless")
        add("offens", "offenc", "e", "es")
        add("pretens", "pretenc", "e", "es")
        // One l or two.
        for stem in ["travel", "cancel", "model", "label", "fuel", "signal", "level", "counsel", "dial", "total", "channel",
                     "funnel", "tunnel", "quarrel", "rival", "shovel", "snorkel", "unravel", "equal", "marvel", "pedal", "refuel"] {
            add(stem, stem + "l", "ed", "ing")
        }
        add("travel", "travell", "er", "ers")
        add("counsel", "counsell", "or", "ors")
        add("model", "modell", "er", "ers")
        add("marvel", "marvell", "ous", "ously")
        add("fulfill", "fulfil", "", "s", "ment")
        add("enroll", "enrol", "", "s", "ment", "ments")
        add("installment", "instalment", "", "s")
        add("skillful", "skilful", "", "ly")
        add("willful", "wilful", "", "ly")
        // Single words.
        add("gray", "grey", "", "s", "er", "ish")
        add("mom", "mum", "", "s")
        add("mommy", "mummy", "")
        add("math", "maths", "")
        add("cozy", "cosy", "")
        add("cozi", "cosi", "er", "est", "ly", "ness")
        add("skeptic", "sceptic", "", "s", "al", "ally", "ism")
        add("plow", "plough", "", "s", "ed", "ing")
        add("mold", "mould", "", "s", "y", "ed", "ing")
        add("jewelry", "jewellery", "")
        add("pajamas", "pyjamas", "")
        add("mustache", "moustache", "", "s")
        add("aluminum", "aluminium", "")
        add("airplane", "aeroplane", "", "s")
        add("aging", "ageing", "")
        add("pediatric", "paediatric", "", "s", "ian", "ians")
        add("anesthe", "anaesthe", "sia", "tic", "tics", "tist", "tists")
        add("diarrhea", "diarrhoea", "")
        add("leukemia", "leukaemia", "")
        add("anemi", "anaemi", "a", "c")
        return words
    }()
}
