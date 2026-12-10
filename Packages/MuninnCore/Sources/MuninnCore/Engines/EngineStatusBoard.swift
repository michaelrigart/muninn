/// What each engine's card shows. A result counts only while its engine's generation is current: starting a check or
/// showing a state makes older results stale, and `reset` makes every in-flight result stale. A Claude key state the
/// Keychain reports never replaces a Test's result with what the Test itself read.
public struct EngineStatusBoard: Equatable, Sendable {
    public private(set) var statuses: [EngineKind: EngineStatus] = [:]
    private var generations: [EngineKind: Int] = [:]
    /// The Claude key state the card last showed or a Test last read.
    private var knownClaudeKey: ClaudeKeyState?
    /// A Claude key state the Keychain reported after the running Test read the key.
    private var heldClaudeKey: ClaudeKeyState?

    public init() {}

    /// Shows `status` for the engine and returns the generation a result for it must carry to be applied.
    @discardableResult
    public mutating func begin(_ engine: EngineKind, status: EngineStatus) -> Int {
        let generation = generations[engine, default: 0] + 1
        generations[engine] = generation
        statuses[engine] = status
        if engine == .claude, case .key(let state) = status { knownClaudeKey = state }
        return generation
    }

    /// Shows the Claude key state the Keychain reports, unless the card already knows it. While a Test runs, the report
    /// waits for the Test's result.
    public mutating func reportClaudeKey(_ state: ClaudeKeyState) {
        if statuses[.claude] == .checking {
            heldClaudeKey = state
        } else if state != knownClaudeKey {
            begin(.claude, status: .key(state))
        }
    }

    /// Records the key state the running Test read. A report that came before the read is older than it.
    public mutating func claudeTestRead(_ state: ClaudeKeyState) {
        knownClaudeKey = state
        heldClaudeKey = nil
    }

    public func isCurrent(_ engine: EngineKind, _ generation: Int) -> Bool {
        generations[engine] == generation
    }

    /// Applies a result unless its generation is stale. A Claude key state reported after the Test read a different one
    /// then replaces the result.
    public mutating func finish(_ engine: EngineKind, generation: Int, status: EngineStatus) {
        guard isCurrent(engine, generation) else { return }
        statuses[engine] = status
        if engine == .claude, let held = heldClaudeKey {
            heldClaudeKey = nil
            if held != knownClaudeKey { begin(.claude, status: .key(held)) }
        }
    }

    /// Clears every status and makes every in-flight result stale.
    public mutating func reset() {
        statuses = [:]
        knownClaudeKey = nil
        heldClaudeKey = nil
        for engine in EngineKind.allCases { generations[engine, default: 0] += 1 }
    }
}
