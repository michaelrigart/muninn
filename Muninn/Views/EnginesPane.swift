import MuninnCore
import MuninnSystem
import os
import SwiftUI

private let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "engines")

/// What each engine's card shows, with the tasks that fill it. The board drops results that are no longer current: a
/// newer check, saving or removing the Claude key, or leaving the pane makes older results stale.
@MainActor
final class EngineStatusModel: ObservableObject {
    @Published private var board = EngineStatusBoard()

    var statuses: [EngineKind: EngineStatus] { board.statuses }

    private var tasks: [EngineKind: Task<Void, Never>] = [:]

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = EngineCheck.timeout
        configuration.timeoutIntervalForResource = EngineCheck.timeout
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    private enum KeyRead: Sendable {
        case key(String), missing, unreadable

        var state: ClaudeKeyState {
            switch self {
            case .key: .saved
            case .missing: .missing
            case .unreadable: .unreadable
            }
        }
    }

    /// Checks This Mac or the Network Mac against its model server.
    func check(_ engine: EngineKind, settings: MuninnCore.Settings) {
        guard engine != .claude else { return }
        let endpoint = engine == .macbook ? settings.macbook : settings.studio
        let generation = begin(engine, status: .checking)
        let session = Self.session
        tasks[engine] = Task { [weak self] in
            let result = await EngineCheck.check(endpoint, engine: engine, session: session)
            self?.finish(engine, generation: generation, status: result)
        }
    }

    /// Reads the Claude key off the main actor, then asks Anthropic for its model list. This is the only place the
    /// pane contacts Anthropic.
    func testClaude(secrets: KeychainSecrets) {
        let generation = begin(.claude, status: .checking)
        let session = Self.session
        tasks[.claude] = Task { [weak self] in
            let readBegan = ContinuousClock.now
            let read = await Task.detached { () -> KeyRead in
                do {
                    guard let key = try secrets.get(LiveEnvironmentProbe.claudeKeyName), !key.isEmpty else { return .missing }
                    return .key(key)
                } catch {
                    logger.error("Reading the Claude key failed: \(String(describing: error), privacy: .public)")
                    return .unreadable
                }
            }.value
            guard let self, board.isCurrent(.claude, generation) else { return }
            board.claudeTestRead(read.state, at: readBegan)
            switch read {
            case .unreadable: finish(.claude, generation: generation, status: .key(.unreadable))
            case .missing: finish(.claude, generation: generation, status: .key(.missing))
            case .key(let key):
                let result = await EngineCheck.checkClaude(apiKey: key, session: session)
                finish(.claude, generation: generation, status: result)
            }
        }
    }

    /// Shows the key state the owner just saved or removed and drops a Test still in flight.
    func showKey(_ state: ClaudeKeyState) {
        cancelTask(.claude)
        board.showClaudeKey(state, knownAt: .now)
    }

    /// Shows a Claude key state a Keychain lookup begun at `lookedUpAt` reported, unless the card learned newer.
    func reportKey(_ state: ClaudeKeyState, lookedUpAt: ContinuousClock.Instant) {
        board.reportClaudeKey(state, lookedUpAt: lookedUpAt)
    }

    /// Stops every check and clears every status, so the pane starts afresh when it appears again.
    func cancelAll() {
        for task in tasks.values { task.cancel() }
        tasks = [:]
        board.reset()
    }

    @discardableResult
    private func begin(_ engine: EngineKind, status: EngineStatus) -> Int {
        cancelTask(engine)
        return board.begin(engine, status: status)
    }

    private func cancelTask(_ engine: EngineKind) {
        tasks[engine]?.cancel()
        tasks[engine] = nil
    }

    private func finish(_ engine: EngineKind, generation: Int, status: EngineStatus) {
        guard board.isCurrent(engine, generation) else { return }
        board.finish(engine, generation: generation, status: status)
        tasks[engine] = nil
    }
}

struct EnginesPane: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var statusModel = EngineStatusModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                ForEach(EngineKind.allCases, id: \.self) { engine in
                    EngineCard(engine: engine, statusModel: statusModel)
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    Toggle("Use LLM cleanup", isOn: model.settingsBinding(\.useLLMCleanup))
                    SettingsHelp("Runs the transcript through an engine before the recap is written. It waits when no engine is available.")
                }
                .padding(.horizontal, Space.xs)
            }
            .padding(Space.m)
        }
        .task(id: model.settings.macbook) { statusModel.check(.macbook, settings: model.settings) }
        .task(id: model.settings.studio) { statusModel.check(.studio, settings: model.settings) }
        .onChange(of: model.claudeKey) { _, state in statusModel.reportKey(state, lookedUpAt: model.claudeKeyLookedUpAt) }
        .onAppear(perform: model.refreshClaudeKey)
        .onDisappear(perform: statusModel.cancelAll)
    }
}

private struct EngineCard: View {
    @EnvironmentObject private var model: AppModel
    let engine: EngineKind
    @ObservedObject var statusModel: EngineStatusModel

    @State private var apiKey = ""
    @State private var issue: SettingsIssue?
    @State private var showsAdvanced = false

    private static let efforts = ["low", "medium", "high", "xhigh", "max"]

    private var isDefault: Bool { model.editedSettings.defaultEngine == engine }

    private var status: EngineStatus {
        statusModel.statuses[engine] ?? (engine == .claude ? .key(model.claudeKey) : .checking)
    }

    private var endpointPath: WritableKeyPath<MuninnCore.Settings, EngineEndpoint>? {
        switch engine {
        case .macbook: \.macbook
        case .studio: \.studio
        case .claude: nil
        }
    }

    private var summary: String {
        switch engine {
        case .macbook: "Writes the recap on this Mac with Ollama or another local model server."
        case .studio: "Writes the recap on another Mac on your network."
        case .claude: "Sends the transcript to Anthropic to write the recap."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            header
            statusLine
            fields
            DisclosureGroup("Advanced", isExpanded: $showsAdvanced) {
                advancedFields
                    .padding(.top, Space.s)
            }
        }
        .settingsCard()
    }

    private var header: some View {
        HStack(alignment: .top, spacing: Space.s) {
            Button {
                model.settingsBinding(\.defaultEngine).wrappedValue = engine
            } label: {
                Image(systemName: isDefault ? "largecircle.fill.circle" : "circle")
                    .imageScale(.large)
                    .foregroundStyle(isDefault ? Theme.accent : Theme.secondaryText)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Use \(engine.displayName) by default")
            .accessibilityAddTraits(isDefault ? .isSelected : [])
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(engine.displayName)
                    .font(Theme.interface.weight(.semibold))
                    .foregroundStyle(Theme.primaryText)
                SettingsHelp(summary)
            }
        }
    }

    private var statusLine: some View {
        HStack(spacing: Space.s) {
            if status == .checking {
                ProgressView().controlSize(.small)
            }
            Text(status.line)
                .font(Theme.meta)
                .foregroundStyle(Self.colour(for: status.tone))
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Test", action: test)
                .disabled(status == .checking)
                .accessibilityLabel("Test \(engine.displayName)")
        }
    }

    private static func colour(for tone: EngineStatus.Tone) -> Color {
        switch tone {
        case .neutral: Theme.secondaryText
        case .success: Theme.success
        case .attention: Theme.attentionText
        case .problem: Theme.problem
        }
    }

    private func test() {
        switch engine {
        case .macbook, .studio: statusModel.check(engine, settings: model.settings)
        case .claude: statusModel.testClaude(secrets: model.secrets)
        }
    }

    // MARK: Always-visible rows

    @ViewBuilder
    private var fields: some View {
        if let path = endpointPath {
            let endpoint = model.editedSettings[keyPath: path]
            VStack(alignment: .leading, spacing: Space.s) {
                SettingsRow("Model") {
                    DebouncedText("Model", id: "engine.\(engine.rawValue).model", value: endpoint.model) { text in
                        endpointChange(path, \.model, text)
                    }
                }
                if engine == .studio {
                    SettingsRow("Base URL") {
                        DebouncedText(
                            "Base URL",
                            id: "engine.\(engine.rawValue).baseURL",
                            value: endpoint.baseURL,
                            prompt: "http://my-mac.local:11434",
                            validate: SettingsValidation.baseURL
                        ) { text in
                            endpointChange(path, \.baseURL, text)
                        }
                    }
                    SettingsHelp("Muninn skips the Network Mac until it has an address.")
                }
            }
        } else {
            VStack(alignment: .leading, spacing: Space.s) {
                SettingsRow("Model") {
                    DebouncedText("Model", id: "claude.model", value: model.editedSettings.claudeModel) { text in
                        { $0.claudeModel = text.trimmingCharacters(in: .whitespacesAndNewlines) }
                    }
                }
                SettingsRow("API key") {
                    HStack(spacing: Space.s) {
                        SecureField("API key", text: $apiKey, prompt: Text(model.claudeKeyPresent ? "Replace the saved key" : "sk-ant-…"))
                            .onSubmit(save)
                        Button("Save", action: save)
                            .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Button("Remove", role: .destructive, action: remove)
                            .disabled(!model.claudeKeyPresent)
                    }
                }
                if let issue {
                    SettingsIssueCard(issue: issue, dismiss: { self.issue = nil })
                }
            }
        }
    }

    // MARK: Advanced

    @ViewBuilder
    private var advancedFields: some View {
        if let path = endpointPath {
            let endpoint = model.editedSettings[keyPath: path]
            VStack(alignment: .leading, spacing: Space.s) {
                SettingsRow("API") {
                    Picker("API", selection: model.settingsBinding(path.appending(path: \.api))) {
                        Text("Ollama").tag(EndpointAPI.ollama)
                        Text("OpenAI compatible").tag(EndpointAPI.openAICompatible)
                    }
                }
                SettingsHelp("Ollama, or a server that speaks the OpenAI API.")
                if engine == .macbook {
                    SettingsRow("Base URL") {
                        DebouncedText(
                            "Base URL", id: "engine.\(engine.rawValue).baseURL", value: endpoint.baseURL, validate: SettingsValidation.baseURL
                        ) { text in
                            endpointChange(path, \.baseURL, text)
                        }
                    }
                    SettingsHelp("Where the model server listens; Ollama's is http://127.0.0.1:11434.")
                }
                SettingsRow("Keep alive") {
                    DebouncedText("Keep alive", id: "engine.\(engine.rawValue).keepAlive", value: endpoint.keepAlive) { text in
                        endpointChange(path, \.keepAlive, text)
                    }
                }
                SettingsHelp("How long the server keeps the model loaded after a recap, for example 10m.")
            }
        } else {
            let effort = model.editedSettings.claudeEffort
            VStack(alignment: .leading, spacing: Space.s) {
                SettingsRow("Effort") {
                    Picker("Effort", selection: model.settingsBinding(\.claudeEffort)) {
                        ForEach(Self.efforts.contains(effort) ? Self.efforts : Self.efforts + [effort], id: \.self) { Text($0) }
                    }
                }
                SettingsHelp("Higher thinks longer and costs more.")
            }
        }
    }

    // MARK: Saving

    /// The change a field of this card's endpoint makes: its trimmed text.
    private func endpointChange(
        _ path: WritableKeyPath<MuninnCore.Settings, EngineEndpoint>,
        _ field: WritableKeyPath<EngineEndpoint, String>,
        _ text: String
    ) -> SettingsChange {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return { $0[keyPath: path][keyPath: field] = value }
    }

    private func save() {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        do {
            try model.secrets.set(key, for: LiveEnvironmentProbe.claudeKeyName)
            apiKey = ""
            issue = nil
            statusModel.showKey(.saved)
            model.refreshClaudeKey()
        } catch {
            issue = .keychainWrite(error, area: .engines, activity: model.activity, retry: save)
        }
    }

    private func remove() {
        do {
            try model.secrets.delete(LiveEnvironmentProbe.claudeKeyName)
            apiKey = ""
            issue = nil
            statusModel.showKey(.missing)
            model.refreshClaudeKey()
        } catch {
            issue = .keychainWrite(error, area: .engines, activity: model.activity, retry: remove)
        }
    }
}
