import Foundation
import Testing
@testable import MuninnCore

@Suite struct RecordingShortcutTests {
    private let call = CallIdentity(appName: "Teams", bundleID: "com.microsoft.teams2", pid: 42)
    private let all = ["control", "option", "command"]

    @Test func recordShortcutStartsAConversationWhenIdle() {
        #expect(RecordingFlow.recordShortcut(in: .idle) == .startConversation)
    }

    @Test func recordShortcutRecordsTheOfferedCall() {
        #expect(RecordingFlow.recordShortcut(in: .offering(call)) == .recordCall)
    }

    @Test func recordShortcutDoesNothingWhileAskingAboutAllAudio() {
        #expect(RecordingFlow.recordShortcut(in: .confirmAllAudio(call)) == .nothing)
    }

    @Test func recordShortcutDoesNothingWhileRecordingAConversation() {
        #expect(RecordingFlow.recordShortcut(in: .recording(.micOnly, call: nil)) == .nothing)
    }

    @Test func recordShortcutDoesNothingWhileRecordingAProcess() {
        #expect(RecordingFlow.recordShortcut(in: .recording(.process(bundleID: call.bundleID, pid: call.pid), call: call)) == .nothing)
    }

    @Test func recordShortcutDoesNothingWhileRecordingAllAudio() {
        #expect(RecordingFlow.recordShortcut(in: .recording(.allSystemAudio, call: call)) == .nothing)
    }

    @Test func sameKeysIgnoreCaseAndModifierOrder() {
        #expect(Hotkey(key: "R", modifiers: all).hasSameKeys(as: Hotkey(key: "r", modifiers: ["command", "Control", "option"])))
        #expect(!Hotkey(key: "G", modifiers: all).hasSameKeys(as: Hotkey(key: "R", modifiers: all)))
        #expect(!Hotkey(key: "R", modifiers: ["control", "command"]).hasSameKeys(as: Hotkey(key: "R", modifiers: all)))
    }

    @Test func symbolsFollowOneModifierOrder() {
        #expect(Hotkey(key: "R", modifiers: ["command", "control", "option"]).symbols() == "⌃⌥⌘R")
        #expect(Hotkey(key: "F5", modifiers: ["shift", "command"]).symbols() == "⇧⌘F5")
        #expect(Hotkey(key: "Q", modifiers: all).symbols(keyLabel: "A") == "⌃⌥⌘A")
    }

    @Test func spokenSpellsTheModifiersOut() {
        #expect(Hotkey(key: "F5", modifiers: ["command", "shift", "control", "option"]).spoken() == "Control-Option-Shift-Command-F5")
        #expect(Hotkey(key: "Q", modifiers: all).spoken(keyLabel: "A") == "Control-Option-Command-A")
    }

    @Test func shortcutNamesAndKeyPaths() {
        #expect(RecordingShortcut.record.title == "Record")
        #expect(RecordingShortcut.flag.title == "Flag this moment")
        #expect(RecordingShortcut.record.noun == "Record shortcut")
        #expect(RecordingShortcut.flag.noun == "flag shortcut")
        #expect(Settings.defaults[keyPath: RecordingShortcut.record.keyPath] == Settings.defaults.recordHotkey)
        #expect(Settings.defaults[keyPath: RecordingShortcut.flag.keyPath] == Settings.defaults.flagHotkey)
    }

    @Test func conflictIsTheOtherShortcutWithTheSameKeys() {
        #expect(RecordingShortcut.record.conflict(for: Hotkey(key: "F", modifiers: all), in: .defaults) == .flag)
        #expect(RecordingShortcut.record.conflict(for: Hotkey(key: "G", modifiers: all), in: .defaults) == nil)
        #expect(RecordingShortcut.flag.conflict(for: Hotkey(key: "F", modifiers: all), in: .defaults) == nil)
    }

    @Test func captureRefusesAMissingKey() {
        #expect(ShortcutCapture.evaluate(key: nil, modifiers: all, for: .record, in: .defaults) == .refuse(.unknownKey))
    }

    @Test func captureNeedsTwoOfControlOptionAndCommand() {
        for (key, modifiers) in [("Q", ["command"]), ("Q", ["shift", "command"]), ("E", ["option"]), ("A", ["control"]), ("F", ["command"])] {
            #expect(ShortcutCapture.evaluate(key: key, modifiers: modifiers, for: .record, in: .defaults) == .refuse(.needsTwoModifiers))
        }
    }

    @Test func captureLeavesTheStoredShortcutUnchanged() {
        #expect(ShortcutCapture.evaluate(key: "R", modifiers: ["command", "control", "option"], for: .record, in: .defaults) == .unchanged)
    }

    @Test func captureRefusesTheOtherShortcutsKeys() {
        #expect(ShortcutCapture.evaluate(key: "F", modifiers: all, for: .record, in: .defaults) == .refuse(.taken(by: .flag)))
        #expect(ShortcutCapture.evaluate(key: "R", modifiers: all, for: .flag, in: .defaults) == .refuse(.taken(by: .record)))
    }

    @Test func captureAcceptsFreeKeys() {
        #expect(ShortcutCapture.evaluate(key: "G", modifiers: all, for: .record, in: .defaults) == .accept(Hotkey(key: "G", modifiers: all)))
        #expect(ShortcutCapture.evaluate(key: "G", modifiers: ["control", "command"], for: .record, in: .defaults) == .accept(Hotkey(key: "G", modifiers: ["control", "command"])))
    }

    @Test func eachShortcutHasItsOwnProblemTitle() {
        #expect(Problems.hotkeyInUse(.record, keys: "⌃⌥⌘R").title != Problems.hotkeyInUse(.flag, keys: "⌃⌥⌘R").title)
        #expect(Problems.hotkeyUnsupported(.record, keys: "⌃⌥⌘R").title == "The Record shortcut ⌃⌥⌘R can't be used")
        #expect(Problems.hotkeyInUse(.flag, keys: "⌃⌥⌘F").title == "The flag shortcut ⌃⌥⌘F is used by another app")
    }
}
