import MuninnCore
import MuninnSystem
import SwiftUI

enum SettingsValidation {
    static func baseURL(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty else {
            return "Enter an http or https URL, or leave it empty"
        }
        return nil
    }

    static func notePattern(_ text: String) -> String? {
        text.contains("{title}") ? nil : "The pattern must contain {title}"
    }

    static func hotkey(_ text: String) -> String? {
        guard let hotkey = HotkeyText.parse(text), HotkeyParser.carbon(hotkey) != nil else {
            return "Use a key with control, option or command, for example control+option+command+F"
        }
        return nil
    }

    static func lines(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    static func domain(_ text: String) -> String {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let scheme = value.range(of: "://") { value = String(value[scheme.upperBound...]) }
        if let slash = value.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) { value = String(value[..<slash]) }
        if let at = value.lastIndex(of: "@") { value = String(value[value.index(after: at)...]) }
        return value.trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespaces))
    }

    static func commaList(_ text: String) -> [String] {
        text.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

@MainActor
final class Debouncer {
    private var task: Task<Void, Never>?

    func schedule(after delay: Duration = .milliseconds(500), _ action: @escaping @MainActor () -> Void) {
        task?.cancel()
        task = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            action()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }
}

/// Lets a view save every pending text edit in its fields at once, synchronously.
@MainActor
final class FieldFlusher {
    private var flushes: [UUID: () -> Void] = [:]

    func register(_ id: UUID, _ flush: @escaping () -> Void) {
        flushes[id] = flush
    }

    func unregister(_ id: UUID) {
        flushes[id] = nil
    }

    func flushAll() {
        for flush in flushes.values { flush() }
    }
}

private struct KeepFailedFieldEditKey: EnvironmentKey {
    static var defaultValue: ((Problem) -> Void)? { nil }
}

private struct ShowProblemInActivityKey: EnvironmentKey {
    static var defaultValue: ((Problem) -> Void)? { nil }
}

extension EnvironmentValues {
    /// Where a field hands the window a save that failed, when it leaves the screen with the edit still unsaved.
    var keepFailedFieldEdit: ((Problem) -> Void)? {
        get { self[KeepFailedFieldEditKey.self] }
        set { self[KeepFailedFieldEditKey.self] = newValue }
    }

    /// Opens a problem in Activity, for the problem cards inside fields.
    var showProblemInActivity: ((Problem) -> Void)? {
        get { self[ShowProblemInActivityKey.self] }
        set { self[ShowProblemInActivityKey.self] = newValue }
    }
}

extension View {
    /// Outlines an input while its last save has failed.
    fileprivate func failedSaveOutline(_ failed: Bool) -> some View {
        overlay {
            if failed {
                RoundedRectangle(cornerRadius: Radius.chip)
                    .stroke(Theme.attentionFill, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
    }
}

/// A text field that validates and saves after a pause in typing, on submit, and when it loses focus.
/// It writes only text the user changed, and adopts the stored value whenever it holds no unsaved edit.
/// When the save fails it keeps the text, shows the problem under itself and is outlined until a save succeeds.
struct DebouncedText: View {
    let title: String
    let value: String
    var prompt: String?
    var multiline = false
    var validate: (String) -> String? = { _ in nil }
    var flusher: FieldFlusher?
    let commit: (String) -> Problem?

    @State private var text: String
    @State private var synced: String
    @State private var error: String?
    @State private var failure: Problem?
    @State private var ownCommit = false
    @State private var registration = UUID()
    @State private var debouncer = Debouncer()
    @FocusState private var focused: Bool
    @Environment(\.keepFailedFieldEdit) private var keepFailedFieldEdit
    @Environment(\.showProblemInActivity) private var showProblemInActivity

    init(
        _ title: String,
        value: String,
        prompt: String? = nil,
        multiline: Bool = false,
        validate: @escaping (String) -> String? = { _ in nil },
        flusher: FieldFlusher? = nil,
        commit: @escaping (String) -> Problem?
    ) {
        self.title = title
        self.value = value
        self.prompt = prompt
        self.multiline = multiline
        self.validate = validate
        self.flusher = flusher
        self.commit = commit
        _text = State(initialValue: value)
        _synced = State(initialValue: value)
    }

    /// True while the text holds an edit that has not been saved.
    private var dirty: Bool { text != synced }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if multiline {
                Text(title)
                TextEditor(text: $text)
                    .font(.body.monospaced())
                    .frame(minHeight: 120)
                    .focused($focused)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(.separator))
                    .failedSaveOutline(failure != nil)
            } else {
                TextField(title, text: $text, prompt: prompt.map { Text($0) })
                    .focused($focused)
                    .onSubmit { apply() }
                    .failedSaveOutline(failure != nil)
            }
            if let error {
                ProblemCard(problem: .notice(error), role: .attention, compact: true, handlers: ProblemHandlers())
            }
            if let failure {
                ProblemCard(
                    problem: failure,
                    compact: true,
                    handlers: ProblemHandlers(tryAgain: { apply() }),
                    showInActivity: showProblemInActivity.map { show in { show(failure) } }
                )
            }
        }
        .onChange(of: text) {
            if dirty { debouncer.schedule { apply() } }
        }
        .onChange(of: focused) {
            if !focused {
                ownCommit = false
                apply()
            }
        }
        .onChange(of: value) {
            if ownCommit {
                ownCommit = false
                if focused { return }
            }
            adopt(value)
        }
        .onAppear { flusher?.register(registration) { apply() } }
        .onDisappear {
            flusher?.unregister(registration)
            if let problem = apply(), let keepFailedFieldEdit {
                keepFailedFieldEdit(problem)
                adopt(value)
            }
        }
    }

    /// Takes the stored value when the field holds no unsaved edit. A failed save counts as older than the incoming
    /// value: another control's successful save of the same setting is the newer edit.
    private func adopt(_ incoming: String) {
        guard failure != nil || (!dirty && text != incoming) else { return }
        debouncer.cancel()
        synced = incoming
        text = incoming
        error = nil
        failure = nil
    }

    /// Saves an unsaved edit that passes validation. Returns the problem when the save fails; the text stays and
    /// still counts as unsaved.
    @discardableResult
    private func apply() -> Problem? {
        debouncer.cancel()
        guard dirty else {
            error = nil
            failure = nil
            return nil
        }
        if let message = validate(text) {
            error = message
            return nil
        }
        error = nil
        let previous = synced
        synced = text
        ownCommit = true
        if let problem = commit(text) {
            synced = previous
            ownCommit = false
            failure = problem
            return problem
        }
        failure = nil
        return nil
    }
}

struct ClientDomainsEditor: View {
    let value: [String: String]
    let commit: ([String: String]) -> Problem?

    private struct Row: Identifiable, Equatable {
        let id = UUID()
        var domain: String
        var client: String

        var normalisedDomain: String { SettingsValidation.domain(domain) }
        var trimmedClient: String { client.trimmingCharacters(in: .whitespaces) }
        var isBlank: Bool { normalisedDomain.isEmpty && trimmedClient.isEmpty }
        var isComplete: Bool { !normalisedDomain.isEmpty && !trimmedClient.isEmpty }
    }

    @State private var rows: [Row]
    @State private var debouncer = Debouncer()
    @State private var failure: Problem?
    @Environment(\.keepFailedFieldEdit) private var keepFailedFieldEdit
    @Environment(\.showProblemInActivity) private var showProblemInActivity

    init(value: [String: String], commit: @escaping ([String: String]) -> Problem?) {
        self.value = value
        self.commit = commit
        _rows = State(initialValue: Self.rows(for: value))
    }

    private static func rows(for value: [String: String]) -> [Row] {
        value.sorted { $0.key < $1.key }.map { Row(domain: $0.key, client: $0.value) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            rowEditors
                .failedSaveOutline(failure != nil)
            if let failure {
                ProblemCard(
                    problem: failure,
                    compact: true,
                    handlers: ProblemHandlers(tryAgain: { save() }),
                    showInActivity: showProblemInActivity.map { show in { show(failure) } }
                )
            }
        }
        .onChange(of: rows) {
            debouncer.schedule { save() }
        }
        .onDisappear {
            if let problem = save(), let keepFailedFieldEdit {
                keepFailedFieldEdit(problem)
                debouncer.cancel()
                rows = Self.rows(for: value)
                failure = nil
            }
        }
    }

    private var rowEditors: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach($rows) { $row in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        TextField("Domain", text: $row.domain, prompt: Text("example.com"))
                        TextField("Client", text: $row.client, prompt: Text("Client name"))
                        Button {
                            rows.removeAll { $0.id == row.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove this domain")
                        .help("Remove this domain")
                    }
                    if let message = issue(for: row) {
                        ProblemCard(problem: .notice(message), role: .attention, compact: true, handlers: ProblemHandlers())
                    }
                }
            }
            Button("Add domain") {
                rows.append(Row(domain: "", client: ""))
            }
        }
    }

    private func issue(for row: Row) -> String? {
        if row.isBlank { return nil }
        if !row.isComplete { return "Enter both a domain and a client, or this row isn't saved" }
        let duplicates = rows.filter { $0.isComplete && $0.normalisedDomain == row.normalisedDomain }
        if duplicates.count > 1, duplicates.last?.id != row.id {
            return "Duplicate domain: the last row for \(row.normalisedDomain) is used"
        }
        return nil
    }

    /// Saves the complete rows when they differ from the stored domains. Returns the problem when the save fails; the
    /// rows stay as typed.
    @discardableResult
    private func save() -> Problem? {
        debouncer.cancel()
        var result: [String: String] = [:]
        for row in rows where row.isComplete {
            result[row.normalisedDomain] = row.trimmedClient
        }
        guard result != value, let problem = commit(result) else {
            failure = nil
            return nil
        }
        failure = problem
        return problem
    }
}

/// A sentence of help under a Settings field.
struct SettingsHelp: View {
    private let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(Theme.meta)
            .foregroundStyle(Theme.secondaryText)
    }
}

extension View {
    /// A Settings card: the content on the content background, with the card's corners and padding.
    func settingsCard() -> some View {
        padding(Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.contentBackground, in: RoundedRectangle(cornerRadius: Radius.card))
    }
}

/// A field's visible label beside its input, whose own label is hidden.
struct SettingsRow<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        LabeledContent {
            content
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text(title)
                .frame(minWidth: 80, alignment: .leading)
        }
    }
}
