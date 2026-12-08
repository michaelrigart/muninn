import AppKit
import MuninnCore
import SwiftUI
import UniformTypeIdentifiers

/// The watched call apps as rows with their icons, and an Add app button that picks them from /Applications.
struct WatchListPicker: View {
    @EnvironmentObject private var model: AppModel
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(Array(model.editedSettings.watchList.enumerated()), id: \.offset) { _, entry in
                WatchListRow(entry: entry) {
                    model.updateSettings { $0.watchList.removeAll { $0 == entry } }
                }
            }
            Button("Add app…", action: addApps)
            if let note {
                Text(note)
                    .font(Theme.meta)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private func addApps() {
        note = nil
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        let chosen = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        guard !chosen.isEmpty else {
            note = "Muninn can't watch that app"
            return
        }
        let held = Set(model.editedSettings.watchList.map { $0.lowercased() })
        guard chosen.contains(where: { !held.contains($0.lowercased()) }) else {
            note = "Already in the list"
            return
        }
        model.updateSettings { settings in
            for identifier in chosen where !settings.watchList.contains(where: { $0.lowercased() == identifier.lowercased() }) {
                settings.watchList.append(identifier)
            }
        }
    }
}

private struct WatchListRow: View {
    let entry: String
    let remove: () -> Void

    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: entry)
        let name = url == nil ? entry : AppNames.name(bundleID: entry)
        HStack(spacing: Space.s) {
            if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 20, height: 20)
                    .accessibilityHidden(true)
                Text(name)
                    .foregroundStyle(Theme.primaryText)
            } else {
                Text(entry)
                    .foregroundStyle(Theme.secondaryText)
                Text("Not installed")
                    .font(Theme.meta)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: Space.s)
            Button(action: remove) {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(name)")
            .help("Remove \(name)")
        }
    }
}
