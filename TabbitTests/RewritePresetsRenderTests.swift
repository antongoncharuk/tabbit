import AppKit
import SwiftUI
import XCTest
@testable import Tabbit

/// Writes review renders of Settings › Rewrite and of the rewrite panel with presets, light and dark, when
/// TABBIT_REWRITE_RENDER names a folder (pass it to xcodebuild as TEST_RUNNER_TABBIT_REWRITE_RENDER).
@MainActor
final class RewritePresetsRenderTests: XCTestCase {
    private static let pageSize = CGSize(width: 620, height: 900)
    /// Taller where the list pushes the interesting part down.
    private static let heights: [String: CGFloat] = ["full": 1_640, "editor-changed-built-in": 1_060]
    private static let appearances: [(String, NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]

    private static func custom(_ name: String, _ prompt: String, hidden: Bool = false) -> RewritePreset {
        RewritePreset(id: .custom(UUID()), ownName: name, ownPrompt: prompt, isHidden: hidden)
    }

    /// Reordered, renamed, hidden and long: more than nine show.
    private static let customized: [RewritePreset] = {
        var list = RewritePreset.defaults
        list[1].ownName = "Chill"
        list[1].ownPrompt = "Like a text to a friend."
        list[4].isHidden = true
        list.insert(custom("Boss", "Make it polite and direct. Keep it under three sentences and end with a clear next step."), at: 0)
        list.insert(custom("WWWWWWWWWWWWWWWWWWWWWWWWWWWWWW", "The widest name there can be."), at: 3)
        list.append(custom("Für meine Lehrerin am Montag", "Höflich, auf Deutsch."))
        list.append(custom("Old one", "Not used any more.", hidden: true))
        return list
    }()

    private func folder() throws -> URL {
        guard let folder = ProcessInfo.processInfo.environment["TABBIT_REWRITE_RENDER"] else {
            throw XCTSkip("set TABBIT_REWRITE_RENDER=/some/folder to write Rewrite page and panel review PNGs")
        }
        let url = URL(fileURLWithPath: folder)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testWritesPageRendersWhenAsked() throws {
        let url = try folder()
        var problems = RewritePresetEditing.Draft()
        problems.name = "translate"
        problems.triedToSave = true
        let full = RewritePreset.defaults + (1...20).map { Self.custom("Preset \($0)", "Number \($0).") }

        let shots: [(String, [RewritePreset], RewritePresetEditing.Draft?)] = [
            ("default", RewritePreset.defaults, nil),
            ("customized", Self.customized, nil),
            ("editor-new", RewritePreset.defaults, RewritePresetEditing.Draft()),
            ("editor-problems", RewritePreset.defaults, problems),
            ("editor-changed-built-in", Self.customized, RewritePresetEditing.Draft(editing: Self.customized[2])),
            ("full", full, nil),
        ]
        for (name, list, draft) in shots {
            let preferences = Preferences(defaults: UserDefaults(suiteName: "RewriteRender-\(UUID().uuidString)")!)
            preferences.rewritePresets = list
            let size = CGSize(width: Self.pageSize.width, height: Self.heights[name] ?? Self.pageSize.height)
            for (suffix, appearance) in Self.appearances {
                let page = RewritePage(preferences: preferences, draft: draft)
                    .frame(width: size.width, height: size.height)
                    .background(Theme.canvas)
                let data = try XCTUnwrap(SettingsShortcutsRenderTests.png(of: page, size: size, appearance: appearance), name)
                try data.write(to: url.appendingPathComponent("page-\(name)-\(suffix).png"))
            }
        }
        for (suffix, appearance) in Self.appearances {
            let window = SettingsRootView(navigator: SettingsNavigator(start: .rewrite)).frame(width: 860, height: 640)
            let data = try XCTUnwrap(SettingsShortcutsRenderTests.png(of: window, size: CGSize(width: 860, height: 640), appearance: appearance))
            try data.write(to: url.appendingPathComponent("page-window-\(suffix).png"))
        }
    }

    func testWritesPanelRendersWhenAsked() throws {
        let url = try folder()
        let hidden = RewritePreset.defaults.map { RewritePreset(id: $0.id, isHidden: true) }
        let translateFirst = RewritePresetEditing.moving(.translate, by: -7, in: RewritePreset.defaults)
        let shots: [(String, [RewritePreset], (RewriteSession) -> Void)] = [
            ("default", RewritePreset.defaults, { _ in }),
            ("customized", Self.customized, { _ in }),
            ("all-hidden", hidden, { _ in }),
            ("languages", RewritePreset.defaults, { $0.toggleLanguages() }),
            ("languages-translate-first", translateFirst, { $0.toggleLanguages() }),
            ("typed", RewritePreset.defaults, { $0.customInstruction = "Make it rhyme" }),
            ("save", RewritePreset.defaults, {
                $0.customInstruction = "Make it rhyme"
                $0.startNamingPreset()
                $0.presetName = "Poem"
            }),
            ("save-problem", RewritePreset.defaults, {
                $0.customInstruction = "Make it rhyme"
                $0.startNamingPreset()
                $0.presetName = "Casual"
            }),
            ("saved", RewritePreset.defaults, {
                $0.customInstruction = "Make it rhyme"
                $0.startNamingPreset()
                $0.presetName = "Poem"
                $0.saveAsPreset()
            }),
        ]
        for (name, list, setUp) in shots {
            for (suffix, appearance) in Self.appearances {
                try write(name: "panel-\(name)-\(suffix)", to: url, appearance: appearance, session: session(list, setUp: setUp))
            }
        }
        for (suffix, appearance) in Self.appearances {
            let instruction = RewriteInstruction(preset: Self.customized[3], custom: "no emoji")
            try write(name: "panel-result-\(suffix)", to: url, appearance: appearance,
                      session: session(Self.customized, phase: .done("Could you send me the Q3 numbers before Friday?"), instruction: instruction))
        }
    }

    /// The Changes / Result switch: a light edit, one that is mostly new, one that changed nothing, a translation.
    func testWritesChangesRendersWhenAsked() throws {
        let url = try folder()
        let tone = RewriteInstruction(tone: .casual, custom: nil)
        let old = "Hi Sam, thanks for joining the call this morning. We agreed to move the product launch to next month because the "
            + "design team needs more time to finish the new onboarding flow. I will update the project plan and share it with everyone."
        let new = "Hi Sam, thanks for joining the call this morning. We agreed to push the product launch to next month so the "
            + "design team has more time to finish the new onboarding flow. I'll update and share the project plan with everyone."
        let shots: [(String, String, RewriteInstruction?, Bool)] = [
            ("marked", new, tone, true),
            ("plain", new, tone, false),
            ("mostly-new", "Morning! The launch slips by four weeks, design is still busy.", tone, true),
            ("none", old, tone, true),
            ("translation", "Hallo Sam, danke, dass du heute Morgen dabei warst.", RewriteInstruction(translation: .german, custom: nil), true),
        ]
        for (name, result, instruction, showChanges) in shots {
            for (suffix, appearance) in Self.appearances {
                let session = RewriteSession(originalText: old, sourceAppName: "Notes", backend: { nil }, writerName: "",
                                             showChanges: showChanges, phase: .done(result), lastInstruction: instruction)
                try write(name: "changes-\(name)-\(suffix)", to: url, appearance: appearance, session: session)
            }
        }
        // As the user may have dragged it: wider, and taller than the result.
        let layout = RewritePanelLayout(size: RewritePanelSize(width: 600, resultHeight: 160))
        layout.keepsResultHeight = true
        for (suffix, appearance) in Self.appearances {
            let session = RewriteSession(originalText: old, sourceAppName: "Notes", backend: { nil }, writerName: "",
                                         phase: .done(new), lastInstruction: tone)
            try write(name: "changes-resized-\(suffix)", to: url, appearance: appearance, session: session, layout: layout)
        }
    }

    private func session(_ list: [RewritePreset], phase: RewriteSession.Phase = .choosing, instruction: RewriteInstruction? = nil,
                         setUp: (RewriteSession) -> Void = { _ in }) -> RewriteSession {
        let session = RewriteSession(originalText: "hey, can u send me the numbers for q3 before friday? need them for the board deck. thx",
                                     sourceAppName: "Mail", backend: { nil }, writerName: "", sourceLanguage: .english,
                                     savedPresets: { list }, phase: phase, lastInstruction: instruction)
        setUp(session)
        return session
    }

    private func write(name: String, to url: URL, appearance: NSAppearance.Name, session: RewriteSession,
                       layout: RewritePanelLayout? = nil) throws {
        // The real panel is a material; a plain fill close to it stands in for it here.
        let panel = RewritePanelView(session: session, actions: .inert, layout: layout ?? RewritePanelLayout())
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: RewritePanelView.cornerRadius, style: .continuous))
            .padding(20)
        let size = NSHostingView(rootView: panel).fittingSize
        let data = try XCTUnwrap(SettingsShortcutsRenderTests.png(of: panel.background(Color(nsColor: .underPageBackgroundColor)),
                                                                  size: size, appearance: appearance), name)
        try data.write(to: url.appendingPathComponent("\(name).png"))
    }
}
