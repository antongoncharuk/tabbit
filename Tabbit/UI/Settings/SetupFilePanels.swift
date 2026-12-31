import AppKit
import UniformTypeIdentifiers

/// The words around the setup file, kept here so tests can check them.
enum SetupFileCopy {
    static let title = "Move to another Mac"
    static let subtitle = "Save your words, phrases, shortcuts, presets, styles, details and blocklist to a file, then open it on the other Mac."
    /// The file is plain text, so the user should know what they hand over before they put it somewhere.
    static let saveNote = "Anyone who can open this file can read your details and shortcuts."
    static let addedTitle = "Your setup was added"
    static let addedNote = "What you already had on this Mac stayed the same."
}

/// Saves the user's setup to a file and adds one from a file. Settings › About.
@MainActor
enum SetupFilePanels {
    static func save(preferences: Preferences? = nil) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(Brand.name) setup"
        panel.message = SetupFileCopy.saveNote
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SetupFile(preferences: preferences ?? .shared).data().write(to: url, options: .atomic)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    static func open(preferences: Preferences? = nil) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SetupFile.read(Data(contentsOf: url)).add(to: preferences ?? .shared)
        } catch {
            NSAlert(error: error).runModal()
            return
        }
        let alert = NSAlert()
        alert.messageText = SetupFileCopy.addedTitle
        alert.informativeText = SetupFileCopy.addedNote
        alert.runModal()
    }
}
