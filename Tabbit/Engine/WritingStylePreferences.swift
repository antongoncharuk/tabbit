import Foundation

extension Preferences {
    /// The style for a field in this app (and web page, in a browser). See `WritingStyleResolver`.
    func writingStyle(forBundleID bundleID: String, host: String?) -> WritingStyle {
        WritingStyleResolver.style(bundleID: bundleID, host: host, sites: writingStyleSites, overrides: writingStyleApps,
                                   globalDefault: writingStyleDefault)
    }

    /// Sets the style for an app. Picking a built-in app's own default again forgets the choice, so the app
    /// simply follows its built-in style.
    func setWritingStyle(_ style: WritingStyle, for app: BlockedApp) {
        writingStyleApps = WritingStyleEditing.setting(style, for: app, in: writingStyleApps)
    }

    /// Puts an app on the Style list without picking a style for it, so nothing changes until the user does.
    func addWritingStyleApp(_ app: BlockedApp) {
        writingStyleApps = WritingStyleEditing.adding(app, to: writingStyleApps)
    }

    /// Forgets the user's style for an app: a built-in app goes back to its default, any other app leaves the list.
    func resetWritingStyle(bundleID: String) {
        writingStyleApps.removeAll { $0.bundleID == bundleID }
    }

    /// Puts a website on the Style list with the style it has now (outside any app's own), so nothing changes until
    /// the user picks another. A site that is listed already stays as it is.
    func addWritingStyleSite(_ host: String) {
        guard !writingStyleSites.contains(where: { $0.host == host }) else { return }
        let style = WritingStyleResolver.style(bundleID: "", host: host, sites: writingStyleSites, overrides: [],
                                               globalDefault: writingStyleDefault)
        writingStyleSites.append(SiteWritingStyle(host: host, style: style))
    }

    func setWritingStyle(_ style: WritingStyle, forSite host: String) {
        guard let index = writingStyleSites.firstIndex(where: { $0.host == host }) else { return }
        writingStyleSites[index].style = style
    }

    func removeWritingStyleSite(_ host: String) {
        writingStyleSites.removeAll { $0.host == host }
    }

    /// Reads the stored per-website styles one by one, like the ones per app.
    nonisolated static func decodeWritingStyleSites(_ data: Data?) -> [SiteWritingStyle] {
        guard let data, let entries = try? JSONDecoder().decode([Lossy<SiteWritingStyle>].self, from: data) else { return [] }
        var seen = Set<String>()
        return entries.compactMap(\.value).filter { seen.insert($0.host).inserted }
    }

    /// Reads the stored per-app styles one by one. An entry with a style this version does not know (written by a
    /// newer Tabbit) is skipped and the others are kept; a repeated app keeps its first entry.
    nonisolated static func decodeWritingStyleApps(_ data: Data?) -> [AppWritingStyle] {
        guard let data, let entries = try? JSONDecoder().decode([Lossy<AppWritingStyle>].self, from: data) else { return [] }
        var seen = Set<String>()
        return entries.compactMap(\.value).filter { seen.insert($0.bundleID).inserted }
    }
}

/// One stored entry that may fail to decode on its own without failing the whole list.
private struct Lossy<Entry: Decodable>: Decodable {
    var value: Entry?

    init(from decoder: Decoder) throws {
        value = try? Entry(from: decoder)
    }
}
