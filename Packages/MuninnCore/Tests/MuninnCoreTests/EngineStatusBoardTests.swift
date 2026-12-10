import Testing
@testable import MuninnCore

struct EngineStatusBoardTests {
    @Test func aCurrentResultIsApplied() {
        var board = EngineStatusBoard()
        let generation = board.begin(.macbook, status: .checking)
        #expect(board.statuses[.macbook] == .checking)
        board.finish(.macbook, generation: generation, status: .connected(model: "qwen3:8b"))
        #expect(board.statuses[.macbook] == .connected(model: "qwen3:8b"))
    }

    @Test func aResultForAnOlderGenerationIsDropped() {
        var board = EngineStatusBoard()
        let old = board.begin(.studio, status: .checking)
        let current = board.begin(.studio, status: .checking)
        #expect(current != old)
        #expect(!board.isCurrent(.studio, old))
        #expect(board.isCurrent(.studio, current))
        board.finish(.studio, generation: old, status: .connected(model: "stale"))
        #expect(board.statuses[.studio] == .checking)
        board.finish(.studio, generation: current, status: .noAddress)
        #expect(board.statuses[.studio] == .noAddress)
    }

    @Test func savingOrRemovingTheKeyDropsAnInFlightResult() {
        var board = EngineStatusBoard()
        let test = board.begin(.claude, status: .checking)
        board.showClaudeKey(.missing, knownAt: .now)
        board.finish(.claude, generation: test, status: .reachable)
        #expect(board.statuses[.claude] == .key(.missing))
    }

    /// Instants a second apart, in order.
    private let t = (0..<8).map { ContinuousClock.now + .seconds($0) }

    @Test func aKeyReportWithNoTestRunningIsShown() {
        var board = EngineStatusBoard()
        board.reportClaudeKey(.saved, lookedUpAt: t[1])
        #expect(board.statuses[.claude] == .key(.saved))
        board.reportClaudeKey(.missing, lookedUpAt: t[2])
        #expect(board.statuses[.claude] == .key(.missing))
    }

    @Test func aReportFromALookupBegunBeforeAnotherShownIsDropped() {
        var board = EngineStatusBoard()
        board.reportClaudeKey(.saved, lookedUpAt: t[2])
        board.reportClaudeKey(.missing, lookedUpAt: t[1])
        #expect(board.statuses[.claude] == .key(.saved))
    }

    @Test func aLookupBegunBeforeTheTestReadNeverReplacesItsResult() {
        var board = EngineStatusBoard()
        let test = board.begin(.claude, status: .checking)
        board.reportClaudeKey(.saved, lookedUpAt: t[1])
        #expect(board.statuses[.claude] == .checking)
        board.reportClaudeKey(.missing, lookedUpAt: t[2])
        board.claudeTestRead(.saved, at: t[3])
        board.reportClaudeKey(.missing, lookedUpAt: t[2])
        board.finish(.claude, generation: test, status: .reachable)
        #expect(board.statuses[.claude] == .reachable)
        board.reportClaudeKey(.missing, lookedUpAt: t[0])
        board.reportClaudeKey(.saved, lookedUpAt: t[2])
        #expect(board.statuses[.claude] == .reachable)
    }

    @Test func aKeyChangeLookedUpAfterTheTestReadTheKeyShowsOnceTheTestEnds() {
        var board = EngineStatusBoard()
        let test = board.begin(.claude, status: .checking)
        board.claudeTestRead(.saved, at: t[1])
        board.reportClaudeKey(.missing, lookedUpAt: t[2])
        #expect(board.statuses[.claude] == .checking)
        board.finish(.claude, generation: test, status: .reachable)
        #expect(board.statuses[.claude] == .key(.missing))
    }

    @Test func aKeyChangeLookedUpAfterTheReadBeganShowsEvenWhenItArrivesFirst() {
        var board = EngineStatusBoard()
        let test = board.begin(.claude, status: .checking)
        board.reportClaudeKey(.missing, lookedUpAt: t[2])
        board.claudeTestRead(.saved, at: t[1])
        board.finish(.claude, generation: test, status: .reachable)
        #expect(board.statuses[.claude] == .key(.missing))
    }

    @Test func aTestWaitsForTheNewestLookupNotTheLastToArrive() {
        var board = EngineStatusBoard()
        let test = board.begin(.claude, status: .checking)
        board.claudeTestRead(.saved, at: t[1])
        board.reportClaudeKey(.missing, lookedUpAt: t[3])
        board.reportClaudeKey(.saved, lookedUpAt: t[2])
        board.finish(.claude, generation: test, status: .reachable)
        #expect(board.statuses[.claude] == .key(.missing))
    }

    @Test func aLookupAfterTheTestThatDisagreesWithItsReadShows() {
        var board = EngineStatusBoard()
        let test = board.begin(.claude, status: .checking)
        board.claudeTestRead(.missing, at: t[1])
        board.finish(.claude, generation: test, status: .key(.missing))
        board.reportClaudeKey(.saved, lookedUpAt: t[2])
        #expect(board.statuses[.claude] == .key(.saved))
    }

    @Test func aLookupAfterTheReadThatAgreesWithItLeavesTheResult() {
        var board = EngineStatusBoard()
        let test = board.begin(.claude, status: .checking)
        board.claudeTestRead(.saved, at: t[1])
        board.reportClaudeKey(.saved, lookedUpAt: t[2])
        board.finish(.claude, generation: test, status: .reachable)
        #expect(board.statuses[.claude] == .reachable)
        board.reportClaudeKey(.saved, lookedUpAt: t[3])
        #expect(board.statuses[.claude] == .reachable)
    }

    @Test func savingOrRemovingTheKeyOutranksEveryEarlierLookup() {
        var board = EngineStatusBoard()
        let test = board.begin(.claude, status: .checking)
        board.claudeTestRead(.saved, at: t[1])
        board.reportClaudeKey(.missing, lookedUpAt: t[2])
        board.showClaudeKey(.saved, knownAt: t[4])
        board.finish(.claude, generation: test, status: .reachable)
        let retest = board.begin(.claude, status: .checking)
        board.finish(.claude, generation: retest, status: .reachable)
        #expect(board.statuses[.claude] == .reachable)
        board.reportClaudeKey(.missing, lookedUpAt: t[3])
        #expect(board.statuses[.claude] == .reachable)
        board.reportClaudeKey(.missing, lookedUpAt: t[5])
        #expect(board.statuses[.claude] == .key(.missing))
    }

    @Test func aRemovedKeySavedAgainElsewhereShows() {
        var board = EngineStatusBoard()
        let test = board.begin(.claude, status: .checking)
        board.claudeTestRead(.saved, at: t[1])
        board.finish(.claude, generation: test, status: .reachable)
        board.showClaudeKey(.missing, knownAt: t[2])
        board.reportClaudeKey(.saved, lookedUpAt: t[3])
        #expect(board.statuses[.claude] == .key(.saved))
    }

    @Test func beginOnOneEngineLeavesTheOthersAlone() {
        var board = EngineStatusBoard()
        let macbook = board.begin(.macbook, status: .checking)
        board.finish(.macbook, generation: macbook, status: .connected(model: "m"))
        let studio = board.begin(.studio, status: .checking)
        #expect(board.isCurrent(.macbook, macbook))
        #expect(board.statuses[.macbook] == .connected(model: "m"))
        board.finish(.macbook, generation: macbook, status: .noAddress)
        #expect(board.statuses[.macbook] == .noAddress)
        #expect(board.isCurrent(.studio, studio))
    }

    @Test func resetClearsEveryStatusAndDropsInFlightResults() {
        var board = EngineStatusBoard()
        let macbook = board.begin(.macbook, status: .checking)
        let claude = board.begin(.claude, status: .checking)
        board.finish(.claude, generation: claude, status: .reachable)
        let studio = board.begin(.studio, status: .checking)
        board.reset()
        #expect(board.statuses.isEmpty)
        board.finish(.macbook, generation: macbook, status: .connected(model: "late"))
        board.finish(.studio, generation: studio, status: .connected(model: "late"))
        #expect(board.statuses.isEmpty)
        #expect(!board.isCurrent(.macbook, macbook))
    }
}
