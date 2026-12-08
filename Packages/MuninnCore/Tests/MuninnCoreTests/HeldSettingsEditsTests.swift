import Testing
@testable import MuninnCore

struct HeldSettingsEditsTests {
    private let stored = Settings.defaults
    private let readOnly = Problem(severity: .problem, title: "Muninn couldn't save the settings", explanation: "", actions: [.tryAgain])
    private let stillReadOnly = Problem(severity: .problem, title: "Muninn still couldn't save the settings", explanation: "", actions: [.tryAgain])

    @Test func heldEditsOfDifferentKeysAreBothApplied() {
        var held = HeldSettingsEdits()
        held.hold("obsidian.vaultPath", problem: readOnly) { $0.vaultPath = "/Vault" }
        held.hold("obsidian.inboxFolder", problem: readOnly) { $0.inboxFolder = "Triage" }

        let edited = held.applied(to: stored)

        #expect(edited.vaultPath == "/Vault")
        #expect(edited.inboxFolder == "Triage")
        #expect(edited.notePattern == stored.notePattern)
    }

    @Test func holdingAnIDAgainReplacesItsEditAndMakesItTheNewest() {
        var held = HeldSettingsEdits()
        held.hold("vocabulary.terms", problem: readOnly) { $0.dictionary.append("older") }
        held.hold("vocabulary.terms", problem: readOnly) { $0.dictionary.append("newer") }
        #expect(held.applied(to: stored).dictionary == ["newer"])

        held.hold("obsidian.vaultPath", problem: readOnly) { $0.vaultPath = "/First" }
        held.hold("another.field", problem: readOnly) { $0.vaultPath = "/Second" }
        held.hold("obsidian.vaultPath", problem: readOnly) { $0.vaultPath = "/Third" }
        #expect(held.applied(to: stored).vaultPath == "/Third")
    }

    @Test func aCandidateCarriesOtherHeldEditsAndSupersedesItsOwnField() {
        var held = HeldSettingsEdits()
        held.hold("obsidian.notePattern", problem: readOnly) { $0.notePattern = "Held/{title}" }
        held.hold("vocabulary.terms", problem: readOnly) { $0.dictionary.append("held") }

        let terms = held.candidate(from: stored, change: { $0.dictionary.append("typed") }, fieldID: "vocabulary.terms")
        #expect(terms.dictionary == ["typed"])
        #expect(terms.notePattern == "Held/{title}")

        let pattern = held.candidate(from: stored, change: { $0.notePattern = "Typed/{title}" }, fieldID: "obsidian.notePattern")
        #expect(pattern.notePattern == "Typed/{title}")
        #expect(pattern.dictionary == ["held"])
    }

    @Test func aControlChangeWinsOverAHeldFieldEditOfTheSameSetting() {
        var held = HeldSettingsEdits()
        held.hold("obsidian.vaultPath", problem: readOnly) { $0.vaultPath = "/Typed" }
        held.hold("vocabulary.terms", problem: readOnly) { $0.dictionary.append("held") }

        let chosen = held.candidate(from: stored, change: { $0.vaultPath = "/Chosen" }, fieldID: nil)

        #expect(chosen.vaultPath == "/Chosen")
        #expect(chosen.dictionary == ["held"])
    }

    @Test func problemsFollowTheHoldsAndRemoveAllClearsThem() {
        var held = HeldSettingsEdits()
        #expect(held.problem(for: "obsidian.vaultPath") == nil)

        held.hold("obsidian.vaultPath", problem: readOnly) { $0.vaultPath = "/Vault" }
        held.hold("vocabulary.terms", problem: readOnly) { $0.dictionary = ["term"] }
        held.hold("obsidian.vaultPath", problem: stillReadOnly) { $0.vaultPath = "/Vault2" }
        #expect(held.problem(for: "obsidian.vaultPath") == stillReadOnly)
        #expect(held.problem(for: "vocabulary.terms") == readOnly)
        #expect(held.problem(for: "obsidian.inboxFolder") == nil)

        held.removeAll()
        #expect(held.problem(for: "obsidian.vaultPath") == nil)
        #expect(held.problem(for: "vocabulary.terms") == nil)
        #expect(held.applied(to: stored) == stored)
    }
}
