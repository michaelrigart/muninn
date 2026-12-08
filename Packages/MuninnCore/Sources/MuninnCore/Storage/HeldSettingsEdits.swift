/// A change to the settings, applied to whatever they hold when it runs.
public typealias SettingsChange = (inout Settings) -> Void

/// The text-field edits whose save failed, held as changes in the order they were made, each under its field's stable id,
/// until a save succeeds. Holding changes, never copies of the settings, means applying them to newer settings keeps every
/// later save. Not `Sendable`: it holds closures, and lives on the main actor with the model that saves the settings.
public struct HeldSettingsEdits {
    private struct Edit {
        let id: String
        let problem: Problem
        let change: SettingsChange
    }

    private var edits: [Edit] = []

    public init() {}

    /// Why the edit of this field couldn't be saved, while it is held.
    public func problem(for id: String) -> Problem? {
        edits.first { $0.id == id }?.problem
    }

    /// The stored settings with the held edits applied, oldest first.
    public func applied(to stored: Settings) -> Settings {
        var settings = stored
        for edit in edits { edit.change(&settings) }
        return settings
    }

    /// What a save writes: the held edits oldest first, then `change`, so the newest edit wins. A field's own held edit
    /// is left out, because its new edit supersedes it.
    public func candidate(from stored: Settings, change: SettingsChange, fieldID: String?) -> Settings {
        var settings = stored
        for edit in edits where edit.id != fieldID { edit.change(&settings) }
        change(&settings)
        return settings
    }

    /// Holds a field's failed edit; it replaces that field's older edit and becomes the newest.
    public mutating func hold(_ id: String, problem: Problem, change: @escaping SettingsChange) {
        edits.removeAll { $0.id == id }
        edits.append(Edit(id: id, problem: problem, change: change))
    }

    public mutating func removeAll() {
        edits.removeAll()
    }
}
