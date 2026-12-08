import AppKit
import MuninnCore
import MuninnSystem
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    private static let width: CGFloat = 720
    private static let sidebarWidth: CGFloat = 190
    private static let heights: ClosedRange<CGFloat> = 420...680

    @State private var columnVisibility = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
                .navigationSplitViewColumnWidth(min: Self.sidebarWidth, ideal: Self.sidebarWidth, max: Self.sidebarWidth)
                .toolbar(removing: .sidebarToggle)
        } detail: {
            detail
        }
        .onChange(of: columnVisibility) { columnVisibility = .all }
        .frame(width: Self.width, height: min(max(model.settingsTab.idealHeight, Self.heights.lowerBound), Self.heights.upperBound))
    }

    private var sidebar: some View {
        List(selection: Binding<SettingsTab?>(
            get: { model.settingsTab },
            set: { if let tab = $0 { model.settingsTab = tab } }
        )) {
            ForEach(SettingsTab.allCases, id: \.self) { tab in
                Label(tab.title, systemImage: tab.symbol).tag(tab)
            }
        }
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(model.settingsTab.title)
                    .font(Theme.subject)
                    .foregroundStyle(Theme.primaryText)
                    .accessibilityAddTraits(.isHeader)
                if let problem = model.settingsProblem {
                    ProblemCard(
                        problem: problem,
                        compact: true,
                        handlers: model.problemHandlers(tryAgain: { model.retrySettings() }),
                        showInActivity: { model.showInActivity(problem) },
                        onDismiss: { model.dismissSettingsProblem() }
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            .background(Theme.contentBackground)
            pane
        }
    }

    @ViewBuilder
    private var pane: some View {
        switch model.settingsTab {
        case .engines: EnginesPane()
        case .accounts: AccountsPane()
        case .obsidian: ObsidianTab()
        case .recording: RecordingPane()
        case .vocabulary: VocabularyPane()
        case .permissions: PermissionsPane()
        }
    }
}

/// A problem a Settings pane shows under its fields, with what runs the action again.
struct SettingsIssue {
    let problem: Problem
    var retry: (() -> Void)?

    static func notice(_ title: String) -> SettingsIssue {
        SettingsIssue(problem: .notice(title))
    }

    /// A Keychain write that failed, recorded in Activity.
    @MainActor
    static func keychainWrite(_ error: Error, area: ActivityArea, activity: ActivityCenter, retry: @escaping () -> Void) -> SettingsIssue {
        let details = ProblemTranslator.problem(for: error, in: ProblemContext(stage: .savingSettings)).details
        let problem = Problems.keychainUnwritable(details: details)
        activity.record(problem, area: area)
        return SettingsIssue(problem: problem, retry: retry)
    }
}

struct SettingsIssueCard: View {
    @EnvironmentObject private var model: AppModel
    let issue: SettingsIssue
    let dismiss: () -> Void

    var body: some View {
        ProblemCard(
            problem: issue.problem,
            role: issue.problem.severity == .warning ? .attention : nil,
            compact: true,
            handlers: model.problemHandlers(tryAgain: issue.retry),
            showInActivity: { model.showInActivity(issue.problem) },
            onDismiss: dismiss
        )
    }
}

// MARK: - Obsidian

private struct ObsidianTab: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let settings = model.editedSettings
        Form {
            Section("Vault") {
                HStack {
                    DebouncedText(
                        "Vault path", id: "obsidian.vaultPath", value: settings.vaultPath, prompt: "Choose your Obsidian vault folder"
                    ) { text in
                        { $0.vaultPath = text.trimmingCharacters(in: .whitespacesAndNewlines) }
                    }
                    Button("Choose…", action: chooseVault)
                }
                DebouncedText(
                    "Note pattern", id: "obsidian.notePattern", value: settings.notePattern, validate: SettingsValidation.notePattern
                ) { text in
                    { $0.notePattern = text }
                }
                SettingsHelp("Placeholders: {area}, {client}, {date}, {title}. {title} is required.")
                DebouncedText("Inbox folder", id: "obsidian.inboxFolder", value: settings.inboxFolder) { text in
                    { $0.inboxFolder = text.trimmingCharacters(in: .whitespacesAndNewlines) }
                }
            }
            Section("Filing") {
                Toggle("File to Obsidian automatically", isOn: model.settingsBinding(\.autoFileToObsidian))
                Toggle("Include the transcript", isOn: model.settingsBinding(\.vaultIncludesTranscript))
                Toggle("Include the audio", isOn: model.settingsBinding(\.vaultIncludesAudio))
            }
            Section("Client domains") {
                ClientDomainsEditor(id: "obsidian.clientDomains", value: settings.clientDomains) { domains in
                    { $0.clientDomains = domains }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func chooseVault() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url {
            model.updateSettings { $0.vaultPath = url.path }
        }
    }
}

// MARK: - Vocabulary

private struct VocabularyPane: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section {
                DebouncedText(
                    "Names and terms, one per line",
                    id: "vocabulary.terms",
                    value: model.editedSettings.dictionary.joined(separator: "\n"),
                    multiline: true
                ) { text in
                    { $0.dictionary = SettingsValidation.lines(text) }
                }
                SettingsHelp("Muninn gives these to the speech model, so names and terms come out right.")
            }
        }
        .formStyle(.grouped)
    }
}
