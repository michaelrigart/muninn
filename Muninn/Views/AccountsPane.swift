import AppKit
import MuninnCore
import MuninnSystem
import SwiftUI

struct AccountsPane: View {
    @EnvironmentObject private var model: AppModel
    @State private var signingIn: SigningIn?
    @State private var statuses: [String: SignInStatus] = [:]
    @State private var issues: [String: SettingsIssue] = [:]
    @State private var flusher = FieldFlusher()

    private enum SignInStatus: Equatable {
        case signedIn
        case signedOut
        case unreadable(Problem)

        var isUnreadable: Bool {
            if case .unreadable = self { true } else { false }
        }
    }

    private struct SigningIn: Identifiable {
        let account: AccountSettings
        var id: String { account.id }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                youCard
                ForEach(model.settings.accounts, id: \.id) { account in
                    accountCard(account)
                }
                Button("Add account…", action: add)
            }
            .padding(Space.m)
        }
        .onAppear(perform: refresh)
        .sheet(item: $signingIn, onDismiss: refresh) { request in
            let account = request.account
            SignInSheet(account: account, secrets: model.secrets, activity: model.activity) { addresses in
                update(account.id) { $0.selfAddresses = Self.merge($0.selfAddresses, addresses) }
                model.signInNeeded.remove(account.id)
                model.refreshCalendar()
            }
        }
    }

    private var youCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            cardTitle("You")
            SettingsRow("Your name") {
                DebouncedText("Your name", value: model.settings.userName, prompt: model.resolvedUserName, flusher: flusher) { text in
                    model.updateSettingsFromField { $0.userName = text.trimmingCharacters(in: .whitespacesAndNewlines) }
                }
            }
            SettingsHelp("Your lines in transcripts and recaps carry this name. Empty uses the first name of this Mac's user.")
        }
        .settingsCard()
    }

    private func cardTitle(_ title: String) -> some View {
        Text(title)
            .font(Theme.interface.weight(.semibold))
            .foregroundStyle(Theme.primaryText)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Account card

    private func accountCard(_ account: AccountSettings) -> some View {
        let status = statuses[account.id] ?? .signedOut
        let signInExpired = status == .signedIn && model.signInNeeded.contains(account.id)
        return VStack(alignment: .leading, spacing: Space.s) {
            cardTitle(account.displayName)
            statusLine(account, status: status, signInExpired: signInExpired)
            fields(account)
            if case .unreadable(let problem) = status {
                ProblemCard(
                    problem: problem,
                    compact: true,
                    handlers: model.problemHandlers(tryAgain: refresh),
                    showInActivity: { model.showInActivity(problem) }
                )
            }
            if signInExpired {
                let problem = Problems.signInExpired(account: account.displayName)
                ProblemCard(
                    problem: problem,
                    compact: true,
                    handlers: signInHandlers(account.id),
                    showInActivity: { model.showInActivity(problem) }
                )
            }
            if let issue = issues[account.id] {
                SettingsIssueCard(issue: issue, dismiss: { issues[account.id] = nil })
            }
            HStack {
                Spacer()
                Button("Remove account…", role: .destructive) { remove(account) }
            }
        }
        .settingsCard()
    }

    private func statusLine(_ account: AccountSettings, status: SignInStatus, signInExpired: Bool) -> some View {
        HStack(spacing: Space.s) {
            switch status {
            case .signedIn where signInExpired:
                Text("Sign-in expired").foregroundStyle(Theme.attentionText)
            case .signedIn:
                Text("Signed in").foregroundStyle(Theme.success)
            case .signedOut:
                Text("Not signed in").foregroundStyle(Theme.secondaryText)
            case .unreadable(let problem):
                Text(problem.title).foregroundStyle(Theme.problem)
            }
            Spacer()
            if status == .signedIn {
                Button("Sign out") { signOut(account) }
            }
            Button(status == .signedIn ? "Sign in again" : "Sign in") {
                signIn(account.id)
            }
        }
        .font(Theme.meta)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func fields(_ account: AccountSettings) -> some View {
        SettingsRow("Name") {
            DebouncedText("Name", value: account.displayName, flusher: flusher) { text in
                let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return nil }
                return updateFromField(account.id) { $0.displayName = name }
            }
        }
        SettingsRow("Client ID") {
            DebouncedText("Client ID", value: account.clientID, flusher: flusher) { text in
                updateFromField(account.id) { $0.clientID = text.trimmingCharacters(in: .whitespacesAndNewlines) }
            }
        }
        SettingsRow("Tenant") {
            DebouncedText("Tenant", value: account.tenant, flusher: flusher) { text in
                updateFromField(account.id) { $0.tenant = text.trimmingCharacters(in: .whitespacesAndNewlines) }
            }
        }
        SettingsRow("Vault area") {
            DebouncedText("Vault area", value: account.vaultArea, flusher: flusher) { text in
                updateFromField(account.id) { $0.vaultArea = text.trimmingCharacters(in: .whitespacesAndNewlines) }
            }
        }
        SettingsRow("Your addresses (comma separated)") {
            DebouncedText(
                "Your addresses (comma separated)",
                value: account.selfAddresses.joined(separator: ", "),
                flusher: flusher
            ) { text in
                updateFromField(account.id) { $0.selfAddresses = SettingsValidation.commaList(text) }
            }
        }
    }

    // MARK: Actions

    private func add() {
        flusher.flushAll()
        guard let name = Self.askForName() else { return }
        let id = AccountManagement.newID(
            displayName: name, accounts: model.settings.accounts, retired: model.settings.retiredAccountIDs, meetings: model.meetings
        )
        let account = AccountSettings(id: id, displayName: name, vaultArea: name, tenant: "organizations", clientID: "", selfAddresses: [])
        model.updateSettings { $0.accounts.append(account) }
        refresh()
    }

    private func remove(_ account: AccountSettings) {
        flusher.flushAll()
        guard AccountManagement.busyMeetings(for: account.id, in: model.meetings).isEmpty else {
            issues[account.id] = .notice(AccountManagement.removalRefusal(accountName: account.displayName))
            return
        }
        let answer = Alerts.ask(
            "Remove \(account.displayName)?",
            "This signs the account out and deletes its stored sign-in from the Keychain. Meetings already recorded keep their data.",
            buttons: ["Remove account", "Cancel"],
            destructive: 0
        )
        guard answer == 0 else { return }
        do {
            try TokenAccess.signOut(account: account.id, store: KeychainTokenStore(secrets: model.secrets))
        } catch {
            issues[account.id] = .keychainWrite(error, area: .accounts, activity: model.activity) { remove(account) }
            refresh()
            return
        }
        model.updateSettings { AccountManagement.remove(account.id, from: &$0) }
        model.calendar.forget(account.id)
        model.signInNeeded.remove(account.id)
        model.refreshCalendar()
        issues[account.id] = nil
        refresh()
    }

    private static func askForName() -> String? {
        let alert = Alerts.makeAlert()
        alert.messageText = "Add an account"
        alert.informativeText = "Name it after the organisation whose calendar it signs in to, for example Work or Acme."
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    /// A change to one account's settings, for `updateSettings` or `updateSettingsFromField`.
    private func accountEdit(_ id: String, _ change: @escaping (inout AccountSettings) -> Void) -> (inout MuninnCore.Settings) -> Void {
        { settings in
            guard let index = settings.accounts.firstIndex(where: { $0.id == id }) else { return }
            change(&settings.accounts[index])
        }
    }

    /// A save by something other than a field: a failure shows as the window's card.
    private func update(_ id: String, _ change: @escaping (inout AccountSettings) -> Void) {
        model.updateSettings(accountEdit(id, change))
    }

    /// A save by a text field: a failure shows under the field.
    private func updateFromField(_ id: String, _ change: @escaping (inout AccountSettings) -> Void) -> Problem? {
        model.updateSettingsFromField(accountEdit(id, change))
    }

    private func signInHandlers(_ id: String) -> ProblemHandlers {
        var handlers = model.problemHandlers()
        handlers.signInAgain = { signIn(id) }
        return handlers
    }

    private func signIn(_ id: String) {
        flusher.flushAll()
        guard let account = model.settings.accounts.first(where: { $0.id == id }) else { return }
        guard !account.clientID.isEmpty, !account.tenant.isEmpty else {
            issues[id] = .notice("Enter a client ID and tenant for \(account.displayName) first")
            return
        }
        issues[id] = nil
        signingIn = SigningIn(account: account)
    }

    private func refresh() {
        let store = KeychainTokenStore(secrets: model.secrets)
        var result: [String: SignInStatus] = [:]
        for account in model.settings.accounts {
            do {
                result[account.id] = try store.load(account: account.id) == nil ? .signedOut : .signedIn
            } catch {
                let context = ProblemContext(stage: .signingIn, accountName: account.displayName)
                let problem = ProblemTranslator.problem(for: error, in: context).with(actions: [.tryAgain])
                if statuses[account.id]?.isUnreadable != true {
                    model.activity.record(problem, area: .accounts)
                }
                result[account.id] = .unreadable(problem)
            }
        }
        statuses = result
    }

    private func signOut(_ account: AccountSettings) {
        do {
            try TokenAccess.signOut(account: account.id, store: KeychainTokenStore(secrets: model.secrets))
            model.signInNeeded.remove(account.id)
            model.activity.record(.info, .accounts, "Signed out of \(account.displayName)", details: ProblemDetails(account: account.displayName))
            issues[account.id] = nil
        } catch {
            issues[account.id] = .keychainWrite(error, area: .accounts, activity: model.activity) { signOut(account) }
        }
        refresh()
    }

    private static func merge(_ existing: [String], _ new: [String]) -> [String] {
        var seen = Set(existing.map { $0.lowercased() })
        return existing + new.filter { seen.insert($0.lowercased()).inserted }
    }
}
