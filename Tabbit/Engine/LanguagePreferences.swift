import Foundation

extension Preferences {
    /// Whether Swiss spelling starts on: yes when the Mac's region is Switzerland.
    nonisolated static func swissSpellingDefault(regionCode: String? = Locale.autoupdatingCurrent.region?.identifier) -> Bool {
        SwissSpelling.isDefault(regionCode: regionCode)
    }

    /// Whether British spelling starts on, by the Mac's region.
    nonisolated static func britishSpellingDefault(regionCode: String? = Locale.autoupdatingCurrent.region?.identifier) -> Bool {
        BritishSpelling.isDefault(regionCode: regionCode)
    }
}
