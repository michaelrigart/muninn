import Foundation

public enum RecordingShortcut: CaseIterable, Sendable {
    case record, flag

    public var title: String {
        switch self {
        case .record: return "Record"
        case .flag: return "Flag this moment"
        }
    }

    public var noun: String {
        switch self {
        case .record: return "Record shortcut"
        case .flag: return "flag shortcut"
        }
    }

    public var keyPath: WritableKeyPath<Settings, Hotkey> {
        switch self {
        case .record: return \.recordHotkey
        case .flag: return \.flagHotkey
        }
    }

    /// The other shortcut when `hotkey` has the same keys as it; never this one.
    public func conflict(for hotkey: Hotkey, in settings: Settings) -> RecordingShortcut? {
        Self.allCases.first { $0 != self && settings[keyPath: $0.keyPath].hasSameKeys(as: hotkey) }
    }
}

public enum RecordShortcutAction: Equatable, Sendable {
    case recordCall, startConversation, nothing
}

extension RecordingFlow {
    public static func recordShortcut(in state: RecordingFlowState) -> RecordShortcutAction {
        switch state {
        case .idle: return .startConversation
        case .offering: return .recordCall
        case .confirmAllAudio, .recording: return .nothing
        }
    }
}

public enum ShortcutCapture {
    public enum Refusal: Equatable, Sendable {
        case unknownKey, needsTwoModifiers, taken(by: RecordingShortcut)
    }

    public enum Outcome: Equatable, Sendable {
        case accept(Hotkey), unchanged, refuse(Refusal)
    }

    public static func evaluate(key: String?, modifiers: [String], for shortcut: RecordingShortcut, in settings: Settings) -> Outcome {
        guard let key else { return .refuse(.unknownKey) }
        let held = Set(modifiers.map { $0.lowercased() })
        guard held.intersection(["control", "option", "command"]).count >= 2 else { return .refuse(.needsTwoModifiers) }
        let hotkey = Hotkey(key: key, modifiers: modifiers)
        if settings[keyPath: shortcut.keyPath].hasSameKeys(as: hotkey) { return .unchanged }
        if let other = shortcut.conflict(for: hotkey, in: settings) { return .refuse(.taken(by: other)) }
        return .accept(hotkey)
    }
}
