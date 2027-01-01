import AppKit
import SwiftUI

struct BlocklistPage: View {
    @Bindable private var preferences: Preferences

    /// Tests pass their own.
    @MainActor
    init(preferences: Preferences? = nil) { self.preferences = preferences ?? .shared }

    private var onlyChosen: Bool { preferences.onlyChosenApps }
    private var apps: [BlockedApp] { onlyChosen ? preferences.chosenApps : preferences.blockedApps }
    private var note: String {
        onlyChosen ? "\(Brand.name) suggests in these apps and nowhere else."
            : "\(Brand.name) suggests in every app except these. Common terminals are listed to start with; remove any you want suggestions in."
    }

    var body: some View {
        SettingsPageScroll {
            SettingsSection(title: "Apps", note: note) {
                SettingsCard {
                    SettingsRow(title: "Suggest in",
                                subtitle: "Both lists are kept, so you can switch back.") {
                        Picker("Suggest in", selection: $preferences.onlyChosenApps) {
                            Text("All apps except…").tag(false)
                            Text("Only these apps").tag(true)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .fixedSize()
                    }
                    CardDivider()
                    if apps.isEmpty {
                        EmptyStateRow(text: onlyChosen ? "No apps chosen, so \(Brand.name) suggests nowhere. Add one." : "No apps blocked")
                    } else {
                        ForEach(Array(apps.enumerated()), id: \.element.id) { index, app in
                            if index > 0 { CardDivider() }
                            AppRow(app: app, removeLabel: onlyChosen ? "Remove \(app.name)" : "Unblock \(app.name)") {
                                preferences.setBlocked(onlyChosen, app: app)
                            }
                        }
                    }
                }
                HStack {
                    Spacer()
                    AddApplicationMenu(panelTitle: onlyChosen ? "Choose an App" : "Choose an App to Block",
                                       panelPrompt: onlyChosen ? "Add" : "Block",
                                       excluding: Set(apps.map(\.bundleID))) { app in
                        preferences.setBlocked(!onlyChosen, app: app)
                    }
                }
                .padding(.top, 4)
            }

            SettingsSection(title: "Blocked Websites",
                            note: "No suggestions on these sites or their subdomains. You can also block the site you are on from the menu bar icon.") {
                BlockedSitesCard(preferences: preferences)
            }
        }
    }
}

private struct AppRow: View {
    var app: BlockedApp
    var removeLabel: String
    var onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            AppIconView(bundleID: app.bundleID, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name)
                    .font(.system(size: 13))
                Text(app.bundleID)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            RemoveButton(label: removeLabel, action: onRemove)
        }
        .padding(.horizontal, Theme.rowHorizontalPadding)
        .padding(.vertical, 9)
    }
}

private struct BlockedSitesCard: View {
    @Bindable var preferences: Preferences
    @State private var draft = ""
    @State private var showsInvalid = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsCard {
                if preferences.blockedSites.isEmpty {
                    EmptyStateRow(text: "No websites blocked")
                } else {
                    ForEach(Array(preferences.blockedSites.enumerated()), id: \.element) { index, host in
                        if index > 0 { CardDivider() }
                        HStack(spacing: 12) {
                            Image(systemName: "globe")
                                .font(.system(size: 15))
                                .foregroundStyle(.secondary)
                                .frame(width: 30)
                            Text(host)
                                .font(.system(size: 13, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            RemoveButton(label: "Unblock \(host)") {
                                preferences.blockedSites.removeAll { $0 == host }
                            }
                        }
                        .padding(.horizontal, Theme.rowHorizontalPadding)
                        .padding(.vertical, 8)
                    }
                }
            }

            HStack(spacing: 8) {
                TextField("example.com", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                    .onChange(of: draft) { showsInvalid = false }
                    .accessibilityLabel("Website to block")
                Button("Add", action: add)
                    .buttonStyle(.soft)
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if showsInvalid {
                Text("That does not look like a website address.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.destructive)
            }
        }
    }

    private func add() {
        guard let host = BlocklistEditing.normalizedHost(from: draft) else {
            showsInvalid = true
            return
        }
        preferences.blockedSites = BlocklistEditing.adding(host: host, to: preferences.blockedSites)
        draft = ""
    }
}

#Preview("Blocklist") {
    BlocklistPage()
        .frame(width: 620, height: 640)
        .background(Theme.canvas)
}
