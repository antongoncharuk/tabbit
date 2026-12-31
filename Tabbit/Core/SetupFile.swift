import Foundation

/// What the user taught Tabbit, in one readable JSON file to take to another Mac: their words, phrases, shortcuts,
/// presets, styles, instructions, details and blocklist. Not the switches, keys and models, which fit one Mac.
///
/// Reading is lenient: an entry a different version of Tabbit wrote and this one does not know is left out on its own.
struct SetupFile: Codable, Equatable {
    static let currentFormat = 1
    /// Far more than the limits of all lists allow.
    static let maxBytes = 5_000_000

    var format = SetupFile.currentFormat
    var userName = ""
    var aboutMe: [String: String] = [:]
    var learnedWords: [String] = []
    var learnedPhrases: [String] = []
    var textShortcuts: [TextShortcut] = []
    var rewritePresets: [RewritePreset] = []
    var writingStyle: WritingStyle?
    var writingStyleApps: [AppWritingStyle] = []
    var writingInstructions = ""
    var writingInstructionsApps: [AppInstructions] = []
    var blockedApps: [BlockedApp] = []
    var blockedSites: [String] = []

    enum Problem: LocalizedError, Equatable {
        case notASetup, tooNew

        var errorDescription: String? {
            switch self {
            case .notASetup: return "This is not a \(Brand.name) setup file."
            case .tooNew: return "This file comes from a newer version of \(Brand.name). Update \(Brand.name) on this Mac first."
            }
        }
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func list<T: Decodable>(_ key: CodingKeys) -> [T] {
            ((try? container.decode([Lenient<T>].self, forKey: key)) ?? []).compactMap(\.value)
        }
        format = try container.decode(Int.self, forKey: .format)
        userName = (try? container.decode(String.self, forKey: .userName)) ?? ""
        aboutMe = (try? container.decode([String: String].self, forKey: .aboutMe)) ?? [:]
        learnedWords = list(.learnedWords)
        learnedPhrases = list(.learnedPhrases)
        textShortcuts = list(.textShortcuts)
        rewritePresets = list(.rewritePresets)
        writingStyle = try? container.decode(WritingStyle.self, forKey: .writingStyle)
        writingStyleApps = list(.writingStyleApps)
        writingInstructions = (try? container.decode(String.self, forKey: .writingInstructions)) ?? ""
        writingInstructionsApps = list(.writingInstructionsApps)
        blockedApps = list(.blockedApps)
        blockedSites = list(.blockedSites)
    }

    private enum CodingKeys: String, CodingKey {
        case format = "tabbitSetup"
        case userName, aboutMe, learnedWords, learnedPhrases, textShortcuts, rewritePresets
        case writingStyle, writingStyleApps, writingInstructions, writingInstructionsApps, blockedApps, blockedSites
    }

    private struct Lenient<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) { value = try? T(from: decoder) }
    }

    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    static func read(_ data: Data) throws -> SetupFile {
        guard data.count <= maxBytes, let file = try? JSONDecoder().decode(SetupFile.self, from: data) else { throw Problem.notASetup }
        guard file.format <= currentFormat else { throw Problem.tooNew }
        return file
    }
}

extension SetupFile {
    @MainActor
    init(preferences: Preferences) {
        self.init()
        userName = preferences.userName
        for detail in AboutMeDetail.allCases where !preferences.aboutMe(detail).isEmpty {
            aboutMe[detail.rawValue] = preferences.aboutMe(detail)
        }
        learnedWords = preferences.learnedWords
        learnedPhrases = preferences.learnedPhrases
        textShortcuts = preferences.textShortcuts
        rewritePresets = preferences.rewritePresets == RewritePreset.defaults ? [] : preferences.rewritePresets
        writingStyle = preferences.writingStyleDefault == .automatic ? nil : preferences.writingStyleDefault
        writingStyleApps = preferences.writingStyleApps
        writingInstructions = preferences.writingInstructions
        writingInstructionsApps = preferences.writingInstructionsApps
        blockedApps = preferences.blockedApps
        blockedSites = preferences.blockedSites
    }

    /// Adds what is missing here. Whatever this Mac already has stays as it is, so opening a file can not lose anything.
    /// Every value goes through the same checks as one typed in Settings.
    @MainActor
    func add(to preferences: Preferences) {
        if preferences.userName.isEmpty { preferences.userName = userName }
        for (key, value) in AboutMe.normalized(aboutMe) {
            guard let detail = AboutMeDetail(rawValue: key), preferences.aboutMe(detail).isEmpty else { continue }
            preferences.setAboutMe(value, for: detail)
        }
        let words = Set(preferences.learnedWords.map { $0.lowercased() })
        for word in learnedWords.compactMap(PhraseRules.addableWord) where !word.contains(where: \.isWhitespace)
            && !words.contains(word.lowercased()) && preferences.learnedWords.count < VocabularyStore.maximumWords {
            PhraseStore.add(word, to: preferences)
        }
        let phrases = Set(preferences.learnedPhrases.map(PhraseRules.key(for:)))
        for phrase in learnedPhrases.map(PhraseRules.collapsingWhitespace) where phrase.contains(" ")
            && !phrases.contains(PhraseRules.key(for: phrase)) && preferences.learnedPhrases.count < PhraseStore.maximumPhrases {
            PhraseStore.add(phrase, to: preferences)
        }
        preferences.textShortcuts = TextShortcutRules.sanitized(preferences.textShortcuts + textShortcuts)
        addPresets(to: preferences)
        if preferences.writingStyleDefault == .automatic, let writingStyle { preferences.writingStyleDefault = writingStyle }
        preferences.writingStyleApps = Self.joined(preferences.writingStyleApps, writingStyleApps)
        if preferences.writingInstructions.isEmpty {
            preferences.writingInstructions = String(writingInstructions.prefix(WritingInstructions.maxLength))
        }
        preferences.writingInstructionsApps = Self.joined(preferences.writingInstructionsApps, writingInstructionsApps.map {
            AppInstructions(bundleID: $0.bundleID, text: String($0.text.prefix(WritingInstructions.maxLength)))
        })
        preferences.blockedApps = Self.joined(preferences.blockedApps, blockedApps)
        for host in blockedSites.compactMap(BlocklistEditing.normalizedHost(from:)) {
            preferences.blockedSites = BlocklistEditing.adding(host: host, to: preferences.blockedSites)
        }
    }

    /// The whole list, order and hidden ones included, on a Mac whose presets nobody changed; else only the user's own.
    @MainActor
    private func addPresets(to preferences: Preferences) {
        guard !rewritePresets.isEmpty else { return }
        if preferences.rewritePresets == RewritePreset.defaults {
            preferences.rewritePresets = RewritePresetRules.sanitized(rewritePresets)
            return
        }
        var list = preferences.rewritePresets
        for preset in rewritePresets where preset.isCustom && !list.contains(where: { $0.id == preset.id }) {
            guard RewritePresetRules.problems(name: preset.name, prompt: preset.ownPrompt ?? "", existing: list).isEmpty else { continue }
            list.append(preset)
        }
        preferences.rewritePresets = RewritePresetRules.sanitized(list)
    }

    private static func joined<T: Identifiable>(_ here: [T], _ more: [T]) -> [T] {
        var seen = Set(here.map(\.id))
        return here + more.filter { seen.insert($0.id).inserted }
    }
}
