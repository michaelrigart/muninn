import CoreGraphics
import Foundation

public struct ScreenArea: Equatable, Sendable {
    public var frame: CGRect
    public var visibleFrame: CGRect
    public var besideNotch: [CGRect]

    public init(frame: CGRect, visibleFrame: CGRect, besideNotch: [CGRect]) {
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.besideNotch = besideNotch
    }

    public init(frame: CGRect, visibleFrame: CGRect, auxiliaryTopLeft: CGRect?, auxiliaryTopRight: CGRect?) {
        let areas = [auxiliaryTopLeft, auxiliaryTopRight].compactMap { $0 }.map { area in
            frame.contains(area) && area.maxY == frame.maxY ? area : area.offsetBy(dx: frame.origin.x, dy: frame.origin.y)
        }
        self.init(frame: frame, visibleFrame: visibleFrame, besideNotch: areas)
    }
}

public enum PanelPlacement {
    public static let margin: CGFloat = 8
    private static let cornerInset: CGFloat = 16

    /// The panel's top-left under a menu bar icon, nil when the icon is not in a screen's menu bar.
    public static func belowIcon(_ icon: CGRect, size: CGSize, screens: [ScreenArea]) -> CGPoint? {
        let centre = CGPoint(x: icon.midX, y: icon.midY)
        guard let screen = screens.first(where: { screen in
            screen.frame.contains(centre)
                && icon.minY >= screen.visibleFrame.maxY - 1
                && (screen.besideNotch.isEmpty || screen.besideNotch.contains { $0.contains(centre) })
        }) else { return nil }
        let visible = screen.visibleFrame
        let lowest = visible.minX + margin
        let highest = max(lowest, visible.maxX - size.width - margin)
        let x = min(max(icon.midX - size.width / 2, lowest), highest)
        return CGPoint(x: x, y: min(icon.minY, visible.maxY) - margin)
    }

    /// The panel's top-left under the first of `icons` that sits in the menu bar of the pointer's screen, else of the main
    /// screen; nil when none does.
    public static func belowMenuBarIcon(
        _ icons: [CGRect], size: CGSize, pointerScreen: ScreenArea?, mainScreen: ScreenArea?
    ) -> CGPoint? {
        for screen in [pointerScreen, mainScreen].compactMap({ $0 }) {
            for icon in icons {
                if let point = belowIcon(icon, size: size, screens: [screen]) { return point }
            }
        }
        return nil
    }

    public static func topRight(size: CGSize, in visible: CGRect) -> CGPoint {
        CGPoint(x: visible.maxX - size.width - cornerInset, y: visible.maxY - cornerInset)
    }

    public static func topCentre(size: CGSize, in visible: CGRect) -> CGPoint {
        CGPoint(x: visible.midX - size.width / 2, y: visible.maxY - cornerInset)
    }

    /// The top-left moved the least it takes for the panel to sit wholly inside the visible frame of the screen holding
    /// that point; a panel larger than the visible frame keeps its top-left edge inside. Unchanged on no screen.
    public static func keptInside(_ topLeft: CGPoint, size: CGSize, screens: [ScreenArea]) -> CGPoint {
        guard let screen = screens.first(where: {
            let frame = $0.frame
            return topLeft.x >= frame.minX && topLeft.x < frame.maxX && topLeft.y > frame.minY && topLeft.y <= frame.maxY
        }) else { return topLeft }
        let visible = screen.visibleFrame
        let x = max(min(topLeft.x, visible.maxX - size.width), visible.minX)
        let y = min(max(topLeft.y, visible.minY + size.height), visible.maxY)
        return CGPoint(x: x, y: y)
    }

    /// The saved top-left, when the whole panel still lies on one connected screen.
    public static func restored(_ saved: CGPoint?, size: CGSize, screens: [ScreenArea]) -> CGPoint? {
        guard let saved else { return nil }
        let panel = CGRect(x: saved.x, y: saved.y - size.height, width: size.width, height: size.height)
        return screens.contains { $0.frame.contains(panel) } ? saved : nil
    }
}
