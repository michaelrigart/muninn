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

    @Test func showingAKeyDropsAnInFlightResult() {
        var board = EngineStatusBoard()
        let test = board.begin(.claude, status: .checking)
        _ = board.begin(.claude, status: .key(.missing))
        board.finish(.claude, generation: test, status: .reachable)
        #expect(board.statuses[.claude] == .key(.missing))
    }

    @Test func aKeyReportWithNoTestRunningIsShown() {
        var board = EngineStatusBoard()
        board.reportClaudeKey(.saved)
        #expect(board.statuses[.claude] == .key(.saved))
        board.reportClaudeKey(.missing)
        #expect(board.statuses[.claude] == .key(.missing))
    }

    @Test func aKeyReportDuringATestLeavesItsResultWhenTheTestReadTheSame() {
        var board = EngineStatusBoard()
        let test = board.begin(.claude, status: .checking)
        board.claudeTestRead(.saved)
        board.reportClaudeKey(.saved)
        #expect(board.statuses[.claude] == .checking)
        board.finish(.claude, generation: test, status: .reachable)
        #expect(board.statuses[.claude] == .reachable)
    }

    @Test func aKeyReportAfterATestLeavesItsResultWhenTheTestReadTheSame() {
        var board = EngineStatusBoard()
        let test = board.begin(.claude, status: .checking)
        board.claudeTestRead(.saved)
        board.finish(.claude, generation: test, status: .reachable)
        board.reportClaudeKey(.saved)
        #expect(board.statuses[.claude] == .reachable)
    }

    @Test func aKeyChangeReportedAfterATestReadTheKeyShowsOnceTheTestEnds() {
        var board = EngineStatusBoard()
        let test = board.begin(.claude, status: .checking)
        board.claudeTestRead(.saved)
        board.reportClaudeKey(.missing)
        #expect(board.statuses[.claude] == .checking)
        board.finish(.claude, generation: test, status: .reachable)
        #expect(board.statuses[.claude] == .key(.missing))
    }

    @Test func aKeyReportBeforeATestReadTheKeyGivesWayToTheRead() {
        var board = EngineStatusBoard()
        let test = board.begin(.claude, status: .checking)
        board.reportClaudeKey(.missing)
        board.claudeTestRead(.saved)
        board.finish(.claude, generation: test, status: .reachable)
        #expect(board.statuses[.claude] == .reachable)
    }

    @Test func savingOrRemovingTheKeyDropsAReportHeldDuringATest() {
        var board = EngineStatusBoard()
        let test = board.begin(.claude, status: .checking)
        board.claudeTestRead(.saved)
        board.reportClaudeKey(.missing)
        _ = board.begin(.claude, status: .key(.saved))
        board.finish(.claude, generation: test, status: .reachable)
        #expect(board.statuses[.claude] == .key(.saved))
        board.reportClaudeKey(.saved)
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
