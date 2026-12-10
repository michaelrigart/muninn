/// What each engine's card shows. A result counts only while its engine's generation is current: starting a check or
/// showing a state makes older results stale, and `reset` makes every in-flight result stale.
public struct EngineStatusBoard: Equatable, Sendable {
    public private(set) var statuses: [EngineKind: EngineStatus] = [:]
    private var generations: [EngineKind: Int] = [:]

    public init() {}

    /// Shows `status` for the engine and returns the generation a result for it must carry to be applied.
    @discardableResult
    public mutating func begin(_ engine: EngineKind, status: EngineStatus) -> Int {
        let generation = generations[engine, default: 0] + 1
        generations[engine] = generation
        statuses[engine] = status
        return generation
    }

    /// Shows `status` unless a check of the engine is running, whose result then stands.
    public mutating func showUnlessChecking(_ engine: EngineKind, status: EngineStatus) {
        guard statuses[engine] != .checking else { return }
        begin(engine, status: status)
    }

    public func isCurrent(_ engine: EngineKind, _ generation: Int) -> Bool {
        generations[engine] == generation
    }

    /// Applies a result unless its generation is stale.
    public mutating func finish(_ engine: EngineKind, generation: Int, status: EngineStatus) {
        guard isCurrent(engine, generation) else { return }
        statuses[engine] = status
    }

    /// Clears every status and makes every in-flight result stale.
    public mutating func reset() {
        statuses = [:]
        for engine in EngineKind.allCases { generations[engine, default: 0] += 1 }
    }
}
