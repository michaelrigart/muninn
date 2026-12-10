/// What each engine's card shows. A result counts only while its engine's generation is current: starting a check or
/// showing a state makes older results stale, and `reset` makes every in-flight result stale. Claude key states are
/// ordered by when they were learned, so an older one never replaces a newer one.
public struct EngineStatusBoard: Equatable, Sendable {
    /// A Claude key state and when it was learned: when its lookup began, when a Test began reading the key, or when the
    /// owner saved or removed it.
    private struct KeyFact: Equatable, Sendable {
        let state: ClaudeKeyState
        let since: ContinuousClock.Instant
    }

    public private(set) var statuses: [EngineKind: EngineStatus] = [:]
    private var generations: [EngineKind: Int] = [:]
    /// What the card knows of the Claude key.
    private var claudeKey: KeyFact?
    /// The newest key state a lookup reported while a Test ran; it was learned after what the card knows.
    private var heldClaudeKey: KeyFact?

    public init() {}

    /// Shows `status` for the engine and returns the generation a result for it must carry to be applied.
    @discardableResult
    public mutating func begin(_ engine: EngineKind, status: EngineStatus) -> Int {
        let generation = generations[engine, default: 0] + 1
        generations[engine] = generation
        statuses[engine] = status
        return generation
    }

    /// Shows the Claude key state the owner just saved or removed, which outranks every lookup begun before it.
    public mutating func showClaudeKey(_ state: ClaudeKeyState, knownAt: ContinuousClock.Instant) {
        begin(.claude, status: .key(state))
        claudeKey = KeyFact(state: state, since: knownAt)
        heldClaudeKey = nil
    }

    /// Shows the Claude key state a lookup reported, unless the lookup began before what the card knows was learned.
    /// While a Test runs, the report waits for the Test's result.
    public mutating func reportClaudeKey(_ state: ClaudeKeyState, lookedUpAt: ContinuousClock.Instant) {
        if let known = claudeKey, lookedUpAt <= known.since { return }
        let report = KeyFact(state: state, since: lookedUpAt)
        if statuses[.claude] == .checking {
            if heldClaudeKey.map({ lookedUpAt > $0.since }) ?? true { heldClaudeKey = report }
            return
        }
        if state != claudeKey?.state { begin(.claude, status: .key(state)) }
        claudeKey = report
    }

    /// Records the key state the running Test read, having begun reading at `at`.
    public mutating func claudeTestRead(_ state: ClaudeKeyState, at: ContinuousClock.Instant) {
        claudeKey = KeyFact(state: state, since: at)
        if let held = heldClaudeKey, held.since <= at { heldClaudeKey = nil }
    }

    public func isCurrent(_ engine: EngineKind, _ generation: Int) -> Bool {
        generations[engine] == generation
    }

    /// Applies a result unless its generation is stale. A Claude key state looked up after the Test began reading, and
    /// different from what it read, then replaces the result.
    public mutating func finish(_ engine: EngineKind, generation: Int, status: EngineStatus) {
        guard isCurrent(engine, generation) else { return }
        statuses[engine] = status
        if engine == .claude, let held = heldClaudeKey {
            heldClaudeKey = nil
            if held.state != claudeKey?.state { begin(.claude, status: .key(held.state)) }
            claudeKey = held
        }
    }

    /// Clears every status and makes every in-flight result stale.
    public mutating func reset() {
        statuses = [:]
        claudeKey = nil
        heldClaudeKey = nil
        for engine in EngineKind.allCases { generations[engine, default: 0] += 1 }
    }
}
