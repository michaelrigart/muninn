import Foundation
import Testing
@testable import MuninnCore

@Suite struct PanelPlacementTests {
    private let plain = ScreenArea(
        frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
        visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875),
        besideNotch: []
    )
    private let notched = ScreenArea(
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
        besideNotch: [CGRect(x: 0, y: 950, width: 660, height: 32), CGRect(x: 852, y: 950, width: 660, height: 32)]
    )
    private let second = ScreenArea(
        frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
        visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1055),
        besideNotch: []
    )
    private let size = CGSize(width: 340, height: 120)

    @Test func belowIconCentresUnderTheIcon() {
        let icon = CGRect(x: 1200, y: 875, width: 24, height: 25)
        #expect(PanelPlacement.belowIcon(icon, size: size, screens: [plain]) == CGPoint(x: 1042, y: 867))
    }

    @Test func belowIconStaysInsideTheVisibleFrame() {
        let icon = CGRect(x: 1420, y: 875, width: 20, height: 25)
        #expect(PanelPlacement.belowIcon(icon, size: size, screens: [plain])?.x == 1092)
    }

    @Test func belowIconIsNilOffScreen() {
        let icon = CGRect(x: -500, y: 875, width: 24, height: 25)
        #expect(PanelPlacement.belowIcon(icon, size: size, screens: [plain]) == nil)
    }

    @Test func belowIconIsNilBehindTheNotch() {
        #expect(PanelPlacement.belowIcon(CGRect(x: 700, y: 950, width: 24, height: 32), size: size, screens: [notched]) == nil)
        #expect(PanelPlacement.belowIcon(CGRect(x: 1200, y: 950, width: 24, height: 32), size: size, screens: [notched]) == CGPoint(x: 1042, y: 942))
    }

    @Test func belowIconUsesTheScreenHoldingTheIcon() throws {
        let icon = CGRect(x: 2900, y: 1055, width: 24, height: 25)
        let point = PanelPlacement.belowIcon(icon, size: size, screens: [plain, second])
        #expect(point?.y == 1047)
        let x = try #require(point?.x)
        #expect(x >= second.visibleFrame.minX + PanelPlacement.margin)
        #expect(x + size.width <= second.visibleFrame.maxX - PanelPlacement.margin)
    }

    @Test func cornersOfTheVisibleFrame() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        #expect(PanelPlacement.topRight(size: size, in: visible) == CGPoint(x: 1084, y: 859))
        #expect(PanelPlacement.topCentre(size: size, in: visible) == CGPoint(x: 550, y: 859))
    }

    @Test func restoredNeedsTheWholePanelOnAScreen() {
        #expect(PanelPlacement.restored(CGPoint(x: 100, y: 800), size: size, screens: [plain]) == CGPoint(x: 100, y: 800))
        #expect(PanelPlacement.restored(CGPoint(x: 2000, y: 800), size: size, screens: [plain]) == nil)
        #expect(PanelPlacement.restored(CGPoint(x: 1300, y: 800), size: size, screens: [plain]) == nil)
        #expect(PanelPlacement.restored(CGPoint(x: 100, y: 100), size: size, screens: [plain]) == nil)
        #expect(PanelPlacement.restored(nil, size: size, screens: [plain]) == nil)
    }

    @Test func auxiliaryAreasBecomeGlobal() {
        let frame = CGRect(x: 1440, y: 0, width: 1512, height: 982)
        let visible = CGRect(x: 1440, y: 0, width: 1512, height: 950)
        let left = CGRect(x: 0, y: 950, width: 660, height: 32)
        let right = CGRect(x: 852, y: 950, width: 660, height: 32)
        let expected = [CGRect(x: 1440, y: 950, width: 660, height: 32), CGRect(x: 2292, y: 950, width: 660, height: 32)]

        #expect(ScreenArea(frame: frame, visibleFrame: visible, auxiliaryTopLeft: nil, auxiliaryTopRight: nil).besideNotch.isEmpty)
        #expect(ScreenArea(frame: frame, visibleFrame: visible, auxiliaryTopLeft: left, auxiliaryTopRight: right).besideNotch == expected)
        #expect(ScreenArea(frame: frame, visibleFrame: visible, auxiliaryTopLeft: expected[0], auxiliaryTopRight: expected[1]).besideNotch == expected)

        let atOrigin = ScreenArea(frame: notched.frame, visibleFrame: notched.visibleFrame, auxiliaryTopLeft: left, auxiliaryTopRight: right)
        #expect(atOrigin.besideNotch == notched.besideNotch)

        let offset = ScreenArea(frame: frame, visibleFrame: visible, auxiliaryTopLeft: left, auxiliaryTopRight: right)
        #expect(PanelPlacement.belowIcon(CGRect(x: 2140, y: 950, width: 24, height: 32), size: size, screens: [offset]) == nil)
        #expect(PanelPlacement.belowIcon(CGRect(x: 2500, y: 950, width: 24, height: 32), size: size, screens: [offset]) == CGPoint(x: 2342, y: 942))
    }

    @Test func auxiliaryAreasOnAScreenAboveAShortDisplayAreRelative() {
        let frame = CGRect(x: 0, y: 900, width: 1512, height: 982)
        let visible = CGRect(x: 0, y: 900, width: 1512, height: 950)
        let area = ScreenArea(
            frame: frame, visibleFrame: visible,
            auxiliaryTopLeft: CGRect(x: 0, y: 950, width: 660, height: 32),
            auxiliaryTopRight: CGRect(x: 852, y: 950, width: 660, height: 32)
        )
        #expect(area.besideNotch == [CGRect(x: 0, y: 1850, width: 660, height: 32), CGRect(x: 852, y: 1850, width: 660, height: 32)])
    }

    @Test func belowIconIsNilWhenTheIconIsOnADisplayButNotInItsMenuBar() {
        let left = ScreenArea(
            frame: CGRect(x: -1920, y: 0, width: 1920, height: 1200),
            visibleFrame: CGRect(x: -1920, y: 0, width: 1920, height: 1175),
            besideNotch: []
        )
        let pushedOff = CGRect(x: -1200, y: 875, width: 24, height: 25)
        #expect(PanelPlacement.belowIcon(pushedOff, size: size, screens: [plain, left]) == nil)
    }

    @Test func belowIconStaysBelowTheVisibleFrameTop() {
        let icon = CGRect(x: 1200, y: 880, width: 24, height: 20)
        #expect(PanelPlacement.belowIcon(icon, size: size, screens: [plain]) == CGPoint(x: 1042, y: 867))
    }

    @Test func keptInsideMovesAPanelBackFromTheRightEdge() {
        #expect(PanelPlacement.keptInside(CGPoint(x: 1300, y: 875), size: CGSize(width: 340, height: 40), screens: [plain]) == CGPoint(x: 1100, y: 875))
    }

    @Test func keptInsideMovesAPanelUpFromTheBottomEdge() {
        #expect(PanelPlacement.keptInside(CGPoint(x: 100, y: 150), size: CGSize(width: 340, height: 200), screens: [plain]) == CGPoint(x: 100, y: 200))
    }

    @Test func keptInsideLeavesAPanelThatFitsWhereItIs() {
        #expect(PanelPlacement.keptInside(CGPoint(x: 1100, y: 875), size: size, screens: [plain]) == CGPoint(x: 1100, y: 875))
        #expect(PanelPlacement.keptInside(CGPoint(x: 100, y: 500), size: size, screens: [plain]) == CGPoint(x: 100, y: 500))
    }

    @Test func keptInsideCountsAPanelFlushWithTheTopOfAScreenAsOnThatScreen() {
        let noMenuBar = ScreenArea(
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            besideNotch: []
        )
        #expect(PanelPlacement.keptInside(CGPoint(x: 1300, y: 900), size: CGSize(width: 340, height: 40), screens: [noMenuBar]) == CGPoint(x: 1100, y: 900))
    }

    @Test func keptInsideLeavesAPointOnNoScreenAlone() {
        #expect(PanelPlacement.keptInside(CGPoint(x: 5000, y: 875), size: size, screens: [plain]) == CGPoint(x: 5000, y: 875))
    }

    @Test func keptInsideKeepsTheTopLeftOfAPanelLargerThanTheScreen() {
        #expect(PanelPlacement.keptInside(CGPoint(x: 300, y: 500), size: CGSize(width: 2000, height: 1000), screens: [plain]) == CGPoint(x: 0, y: 875))
    }

    private let behindNotch = CGRect(x: 700, y: 950, width: 24, height: 32)
    private let besideNotchIcon = CGRect(x: 1200, y: 950, width: 24, height: 32)
    private let onSecond = CGRect(x: 2900, y: 1055, width: 24, height: 25)

    @Test func belowMenuBarIconSkipsAnIconBehindTheNotchOfThePointersScreen() {
        let point = PanelPlacement.belowMenuBarIcon(
            [behindNotch, onSecond], size: size, pointerScreen: notched, mainScreen: second
        )
        #expect(point == PanelPlacement.belowIcon(onSecond, size: size, screens: [second]))
        #expect(point?.y == 1047)
    }

    @Test func belowMenuBarIconPrefersTheIconOnThePointersScreen() {
        let point = PanelPlacement.belowMenuBarIcon(
            [onSecond, besideNotchIcon], size: size, pointerScreen: notched, mainScreen: second
        )
        #expect(point == CGPoint(x: 1042, y: 942))
    }

    @Test func belowMenuBarIconIsNilWithoutAUsableIcon() {
        #expect(PanelPlacement.belowMenuBarIcon(
            [behindNotch], size: size, pointerScreen: notched, mainScreen: notched
        ) == nil)
        #expect(PanelPlacement.belowMenuBarIcon(
            [], size: size, pointerScreen: notched, mainScreen: nil
        ) == nil)
    }
}

@Suite struct RememberedPositionTests {
    private func file() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("muninn-pill-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("pill.json")
    }

    @Test func savedPositionLoadsInANewInstance() {
        let url = file()
        RememberedPosition(file: url).save(CGPoint(x: 120.5, y: 640))
        #expect(RememberedPosition(file: url).load() == CGPoint(x: 120.5, y: 640))
    }

    @Test func missingFileLoadsNil() {
        #expect(RememberedPosition(file: file()).load() == nil)
    }

    @Test func unparsableFileLoadsNil() throws {
        let url = file()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        #expect(RememberedPosition(file: url).load() == nil)
    }
}
