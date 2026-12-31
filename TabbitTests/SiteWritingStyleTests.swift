import XCTest
@testable import Tabbit

@MainActor
final class SiteWritingStyleTests: XCTestCase {
    private let suite = "SiteWritingStyleTests-\(UUID().uuidString)"
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    private func style(_ host: String?, _ sites: [SiteWritingStyle], app: WritingStyle? = nil) -> WritingStyle {
        WritingStyleResolver.style(bundleID: "com.google.Chrome", host: host, sites: sites,
                                   overrides: [AppWritingStyle(bundleID: "com.google.Chrome", name: "Chrome", style: app)],
                                   globalDefault: .automatic)
    }

    func testTheClosestSiteWins() {
        let sites = [SiteWritingStyle(host: "example.com", style: .casual), SiteWritingStyle(host: "work.example.com", style: .short)]
        XCTAssertEqual(style("example.com", sites), .casual)
        XCTAssertEqual(style("News.Example.com", sites), .casual, "subdomains count, case does not")
        XCTAssertEqual(style("a.work.example.com", sites), .short)
        XCTAssertEqual(style("notexample.com", sites), .automatic, "only whole labels")
        XCTAssertEqual(style(nil, sites), .automatic)
    }

    func testTheUsersSiteBeatsTheAppAndTheBuiltInSite() {
        let sites = [SiteWritingStyle(host: "mail.google.com", style: .casual)]
        XCTAssertEqual(style("mail.google.com", sites, app: .short), .casual)
        XCTAssertEqual(style("mail.google.com", []), .professional, "built in")
        XCTAssertEqual(style("mail.google.com", [SiteWritingStyle(host: "mail.google.com", style: .automatic)]), .automatic,
                       "an explicit Automatic counts")
    }

    func testAddingChangesNothingUntilAStyleIsPicked() {
        let prefs = Preferences(defaults: defaults)
        prefs.writingStyleDefault = .short
        prefs.addWritingStyleSite("outlook.office.com")
        prefs.addWritingStyleSite("linkedin.com")
        XCTAssertEqual(prefs.writingStyleSites.map(\.style), [.professional, .short])
        prefs.setWritingStyle(.casual, forSite: "linkedin.com")
        prefs.addWritingStyleSite("linkedin.com")
        XCTAssertEqual(prefs.writingStyleSites.map(\.style), [.professional, .casual], "adding again keeps it")

        let reloaded = Preferences(defaults: defaults)
        XCTAssertEqual(reloaded.writingStyleSites, prefs.writingStyleSites)
        XCTAssertEqual(reloaded.writingStyle(forBundleID: "com.apple.Safari", host: "www.linkedin.com"), .casual)
        reloaded.removeWritingStyleSite("linkedin.com")
        XCTAssertEqual(reloaded.writingStyle(forBundleID: "com.apple.Safari", host: "www.linkedin.com"), .short)
    }

    func testAnUnknownStoredStyleSkipsOnlyItsEntry() {
        let json = #"[{"host":"a.com","style":"pirate"},{"host":"b.com","style":"short"},{"host":"b.com","style":"casual"}]"#
        XCTAssertEqual(Preferences.decodeWritingStyleSites(Data(json.utf8)), [SiteWritingStyle(host: "b.com", style: .short)])
        XCTAssertEqual(Preferences.decodeWritingStyleSites(Data("x".utf8)), [])
    }

    func testTheModelIsAskedInTheSitesStyle() async {
        let h = EngineHarness(replies: [[" soon"]])
        h.focus.bundleID = "com.google.Chrome"
        h.focus.browserHost = "www.linkedin.com"
        h.preferences.addWritingStyleSite("linkedin.com")
        h.preferences.setWritingStyle(.casual, forSite: "linkedin.com")
        h.type("See you")
        await h.waitUntil("the model was asked") { !h.backend.requests.isEmpty }
        XCTAssertEqual(h.backend.requests.last?.writingStyle, .casual)
    }

    /// Review picture of the page with TEST_RUNNER_TABBIT_STYLE_RENDER=/some/folder.
    func testWritesTheStylePageWhenAsked() throws {
        guard let folder = ProcessInfo.processInfo.environment["TABBIT_STYLE_RENDER"] else {
            throw XCTSkip("set TABBIT_STYLE_RENDER=/some/folder to write Style page review PNGs")
        }
        let prefs = Preferences(defaults: defaults)
        prefs.addWritingStyleSite("linkedin.com")
        prefs.addWritingStyleSite("mail.google.com")
        prefs.setWritingStyle(.casual, forSite: "linkedin.com")
        let size = CGSize(width: 620, height: 1000)
        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let page = StylePage(preferences: prefs, installed: ["com.apple.mail"])
                .frame(width: size.width, height: size.height).background(Theme.canvas)
            let data = try XCTUnwrap(SettingsShortcutsRenderTests.png(of: page, size: size, appearance: appearance))
            try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("style-\(suffix).png"))
        }
    }
}
