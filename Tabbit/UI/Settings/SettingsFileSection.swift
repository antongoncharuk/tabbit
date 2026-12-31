import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// "Settings file": save every setting to a file, and load one again, for example on a new Mac.
struct SettingsFileSection: View {
    var preferences: Preferences
    /// The file that was picked, waiting for the user's OK.
    @State private var picked: SettingsFile?
    @State private var confirmsLoad = false
    @State private var result: LearnedTextEditing.Feedback?

    var body: some View {
        SettingsSection(title: "Settings file",
                        note: "Keep a copy, or take your settings to another Mac. The model, permissions and statistics stay on each Mac.") {
            SettingsCard {
                SettingsRow(title: "Save or load all settings",
                            subtitle: "The file holds your name, About me details, shortcuts and learned words as plain text, so keep it to yourself.") {
                    HStack(spacing: 8) {
                        Button("Load…", action: load)
                            .buttonStyle(.soft)
                            .accessibilityLabel("Load settings from a file")
                        Button("Save…", action: save)
                            .buttonStyle(.soft)
                            .accessibilityLabel("Save settings to a file")
                    }
                }
            }
            if let result {
                Text(result.text)
                    .font(.system(size: 12))
                    .foregroundStyle(result.isError ? AnyShapeStyle(Theme.destructive) : AnyShapeStyle(.secondary))
                    .padding(.horizontal, Theme.rowHorizontalPadding)
            }
        }
        .alert("Replace your settings?", isPresented: $confirmsLoad, presenting: picked) { file in
            Button("Replace", role: .destructive) {
                file.apply(to: preferences)
                result = .init(text: "Settings loaded.", isError: false)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The settings in this file take the place of the ones on this Mac, your shortcuts and learned words too.")
        }
    }

    private func save() {
        result = nil
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = SettingsFile.fileName()
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SettingsFile.data(from: preferences).write(to: url, options: .atomic)
            result = .init(text: "Saved as “\(url.lastPathComponent)”.", isError: false)
        } catch {
            result = .init(text: error.localizedDescription, isError: true)
        }
    }

    private func load() {
        result = nil
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            picked = try SettingsFile(data: Data(contentsOf: url))
            confirmsLoad = true
        } catch {
            result = .init(text: error.localizedDescription, isError: true)
        }
    }
}
