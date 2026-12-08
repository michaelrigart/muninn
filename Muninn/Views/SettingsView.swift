import AppKit
import AVFoundation
import MuninnCore
import MuninnSpeech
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
        .environment(\.keepFailedFieldEdit, model.keepFailedFieldEdit)
        .environment(\.showProblemInActivity) { problem in model.showInActivity(problem) }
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
                        handlers: model.problemHandlers(tryAgain: model.failedSettings.map { failed in { model.saveSettings(failed) } }),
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
        case .recording: RecordingTab()
        case .vocabulary: VocabularyPane()
        case .permissions: PermissionsTab()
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
        Form {
            Section("Vault") {
                HStack {
                    DebouncedText("Vault path", value: model.settings.vaultPath, prompt: "Choose your Obsidian vault folder") { text in
                        model.updateSettingsFromField { $0.vaultPath = text.trimmingCharacters(in: .whitespacesAndNewlines) }
                    }
                    Button("Choose…", action: chooseVault)
                }
                DebouncedText("Note pattern", value: model.settings.notePattern, validate: SettingsValidation.notePattern) { text in
                    model.updateSettingsFromField { $0.notePattern = text }
                }
                SettingsHelp("Placeholders: {area}, {client}, {date}, {title}. {title} is required.")
                DebouncedText("Inbox folder", value: model.settings.inboxFolder) { text in
                    model.updateSettingsFromField { $0.inboxFolder = text.trimmingCharacters(in: .whitespacesAndNewlines) }
                }
            }
            Section("Filing") {
                Toggle("File to Obsidian automatically", isOn: model.settingsBinding(\.autoFileToObsidian))
                Toggle("Include the transcript", isOn: model.settingsBinding(\.vaultIncludesTranscript))
                Toggle("Include the audio", isOn: model.settingsBinding(\.vaultIncludesAudio))
            }
            Section("Client domains") {
                ClientDomainsEditor(value: model.settings.clientDomains) { domains in
                    model.updateSettingsFromField { $0.clientDomains = domains }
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

// MARK: - Recording

private struct RecordingTab: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section("Watch list") {
                DebouncedText(
                    "Bundle identifiers, one per line",
                    value: model.settings.watchList.joined(separator: "\n"),
                    multiline: true
                ) { text in
                    model.updateSettingsFromField { $0.watchList = SettingsValidation.lines(text) }
                }
            }
            Section("Flag") {
                DebouncedText(
                    "Flag hotkey",
                    value: HotkeyText.format(model.settings.flagHotkey),
                    validate: SettingsValidation.hotkey
                ) { text in
                    guard let hotkey = HotkeyText.parse(text) else { return nil }
                    return model.updateSettingsFromField { $0.flagHotkey = hotkey }
                }
                if let hotkeyError = model.hotkeyError {
                    ProblemCard(
                        problem: hotkeyError,
                        compact: true,
                        handlers: ProblemHandlers(),
                        showInActivity: { model.showInActivity(hotkeyError) }
                    )
                }
                Toggle("Show the recording pill", isOn: model.settingsBinding(\.showPill))
            }
            Section("Echo") {
                Toggle("Echo cancellation (use when on speakers)", isOn: model.settingsBinding(\.recording.voiceProcessing))
                SettingsHelp("Removes the call from the microphone track when the call plays on the laptop speakers. It applies from the next recording.")
            }
            Section("Models") {
                LiveModelPicker()
                ModelPicker(title: "Final model", selection: model.settingsBinding(\.finalModel))
            }
        }
        .formStyle(.grouped)
    }
}

private struct LiveModelPicker: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let ids = SpeechModelID.allCases.filter(\.supportsLive).map(\.rawValue)
        Picker("Live model", selection: Binding(
            get: { SpeechModelID.liveModel(named: model.settings.liveModel).rawValue },
            set: { value in model.updateSettings { $0.liveModel = value } }
        )) {
            ForEach(ids, id: \.self) { Text($0) }
        }
    }
}

private struct ModelPicker: View {
    let title: String
    @Binding var selection: String

    var body: some View {
        let ids = SpeechModelID.allCases.map(\.rawValue)
        Picker(title, selection: $selection) {
            ForEach(ids.contains(selection) ? ids : ids + [selection], id: \.self) { Text($0) }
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
                    value: model.settings.dictionary.joined(separator: "\n"),
                    multiline: true
                ) { text in
                    model.updateSettingsFromField { $0.dictionary = SettingsValidation.lines(text) }
                }
                SettingsHelp("Muninn gives these to the speech model, so names and terms come out right.")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Permissions

private struct PermissionsTab: View {
    @State private var microphone = AVCaptureDevice.authorizationStatus(for: .audio)

    var body: some View {
        Form {
            Section("Microphone") {
                LabeledContent("Status") {
                    Text(Self.statusText(microphone))
                        .foregroundStyle(microphone == .authorized ? .green : .secondary)
                }
                Button("Open Microphone settings") {
                    Self.open("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
                }
            }
            Section("System audio") {
                Text("macOS does not report this permission. It is requested the first time you record a call.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open System Audio Recording settings") {
                    Self.open("x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")
                }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func refresh() {
        microphone = AVCaptureDevice.authorizationStatus(for: .audio)
    }

    private static func statusText(_ status: AVAuthorizationStatus) -> String {
        switch status {
        case .authorized: "Allowed"
        case .denied: "Denied"
        case .restricted: "Restricted"
        case .notDetermined: "Not requested yet"
        @unknown default: "Unknown"
        }
    }

    private static func open(_ string: String) {
        if let url = URL(string: string) { NSWorkspace.shared.open(url) }
    }
}
