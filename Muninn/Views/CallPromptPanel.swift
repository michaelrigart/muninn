import AppKit
import MuninnCore
import MuninnSystem
import SwiftUI

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(movableByBackground: Bool) {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        isMovableByWindowBackground = movableByBackground
    }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    var onContentSizeChange: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        onContentSizeChange?()
    }
}

extension ScreenArea {
    @MainActor
    init(_ screen: NSScreen) {
        self.init(
            frame: screen.frame,
            visibleFrame: screen.visibleFrame,
            auxiliaryTopLeft: screen.auxiliaryTopLeftArea,
            auxiliaryTopRight: screen.auxiliaryTopRightArea
        )
    }
}

@MainActor
enum Screens {
    static var areas: [ScreenArea] { NSScreen.screens.map(ScreenArea.init) }

    static var pointerScreen: NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
    }

    static var pointerVisibleFrame: CGRect {
        pointerScreen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    /// Muninn's menu bar icon: its visible status bar window on the pointer's screen, else on the main screen.
    static var menuBarIcon: CGRect? {
        let icons = NSApp.windows
            .filter { $0.isVisible && String(describing: type(of: $0)) == "NSStatusBarWindow" }
            .map(\.frame)
        for screen in [pointerScreen, NSScreen.main].compactMap({ $0 }) {
            let inMenuBar = icons.first {
                screen.frame.contains(CGPoint(x: $0.midX, y: $0.midY)) && $0.minY >= screen.visibleFrame.maxY - 1
            }
            if let icon = inMenuBar { return icon }
        }
        return nil
    }
}

/// Hosts a SwiftUI view in a floating, non-activating panel that follows its content's size. `place` gives the top-left
/// corner each time the panel is first placed; the panel then keeps that corner when the content resizes, and is placed
/// again when it shows after it no longer fits on a connected screen.
@MainActor
final class PanelHost<Content: View> {
    private let panel: FloatingPanel
    private let hosting: FirstMouseHostingView<Content>
    private let place: (NSSize) -> NSPoint
    private let onUserMove: ((NSPoint) -> Void)?
    private let resetsOnHide: Bool
    private static var settleAfterDisplayChange: TimeInterval { 2 }
    private let moveDebouncer = Debouncer()
    private var placed = false
    private var adjusting = false
    private var movePending = false
    private var screensChangedAt: Date?
    private var moveObserver: NSObjectProtocol?
    private var screensObserver: NSObjectProtocol?

    init(
        rootView: Content,
        movableByBackground: Bool,
        resetsOnHide: Bool,
        place: @escaping (NSSize) -> NSPoint,
        onUserMove: ((NSPoint) -> Void)? = nil
    ) {
        panel = FloatingPanel(movableByBackground: movableByBackground)
        hosting = FirstMouseHostingView(rootView: rootView)
        self.place = place
        self.onUserMove = onUserMove
        self.resetsOnHide = resetsOnHide
        panel.contentView = hosting
        hosting.onContentSizeChange = { [weak self] in
            DispatchQueue.main.async { if self?.panel.isVisible == true { self?.fit() } }
        }
        if onUserMove != nil {
            moveObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didMoveNotification, object: panel, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.panelMoved() }
            }
            screensObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.screensChanged() }
            }
        }
    }

    func show() {
        if !panel.isVisible, placed {
            let size = panel.frame.size
            if PanelPlacement.restored(currentTopLeft, size: size, screens: Screens.areas) == nil { placed = false }
        }
        fit()
        if !panel.isVisible { panel.orderFrontRegardless() }
        DispatchQueue.main.async { [weak self] in self?.fit() }
    }

    func hide() {
        guard panel.isVisible else { return }
        moveDebouncer.cancel()
        saveMove()
        panel.orderOut(nil)
        if resetsOnHide { placed = false }
    }

    private var currentTopLeft: NSPoint {
        NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
    }

    private func fit() {
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        guard size.width > 0, size.height > 0 else { return }
        if placed, panel.contentRect(forFrameRect: panel.frame).size == size { return }
        let topLeft = placed ? currentTopLeft : place(size)
        adjusting = true
        panel.setContentSize(size)
        panel.setFrameTopLeftPoint(topLeft)
        adjusting = false
        placed = true
    }

    private func screensChanged() {
        screensChangedAt = Date()
        movePending = false
        moveDebouncer.cancel()
    }

    private func panelMoved() {
        guard !adjusting, panel.isVisible else { return }
        if let screensChangedAt, Date().timeIntervalSince(screensChangedAt) < Self.settleAfterDisplayChange { return }
        movePending = true
        moveDebouncer.schedule { [weak self] in self?.saveMove() }
    }

    private func saveMove() {
        guard movePending else { return }
        movePending = false
        guard panel.isVisible else { return }
        onUserMove?(currentTopLeft)
    }
}

@MainActor
final class CallPromptPanel {
    private let host: PanelHost<CallPromptView>

    init(controller: RecordingController, model: AppModel) {
        host = PanelHost(
            rootView: CallPromptView(controller: controller, model: model),
            movableByBackground: false,
            resetsOnHide: true
        ) { size in
            let areas = Screens.areas
            if let icon = Screens.menuBarIcon, let point = PanelPlacement.belowIcon(icon, size: size, screens: areas) {
                return point
            }
            return PanelPlacement.topRight(size: size, in: Screens.pointerVisibleFrame)
        }
    }

    func show() { host.show() }
    func hide() { host.hide() }
}

struct CallPromptView: View {
    @ObservedObject var controller: RecordingController
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            switch controller.state {
            case .offering(let call):
                header(
                    CallAppIcon(bundleID: call.bundleID),
                    "Call in \(call.appName)",
                    "Record this call?",
                    "Muninn records your microphone and \(call.appName)'s audio."
                )
                HStack(spacing: Space.s) {
                    Button("Record") { controller.record() }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                    Button("Not this one") { controller.decline() }
                    if let hotkey = controller.recordHotkeyHint {
                        Text(HotkeyLabel.symbols(hotkey))
                            .font(Theme.meta)
                            .foregroundStyle(Theme.secondaryText)
                            .accessibilityLabel("Record shortcut, \(HotkeyLabel.spoken(hotkey))")
                    }
                }
            case .confirmAllAudio(let call):
                header(
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title2)
                        .foregroundStyle(Theme.attentionFill)
                        .accessibilityHidden(true),
                    "Can't isolate \(call.appName)'s audio",
                    "Record all system audio instead?",
                    "Every sound this Mac plays is recorded, including notifications."
                )
                HStack(spacing: Space.s) {
                    Button("Record all audio") { controller.confirmAllAudio() }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                    Button("Cancel") { controller.cancelAllAudio() }
                }
            default:
                if let notice = controller.notice, let first = notice.problems.first {
                    ProblemCard(
                        problem: first,
                        role: first.severity == .warning ? .attention : nil,
                        compact: true,
                        handlers: ProblemHandlers(recordingSettings: { controller.showRecordingSettings() }),
                        showInActivity: { controller.showInActivity(first) }
                    )
                    HStack {
                        Button("Dismiss") { controller.notice = nil }
                        if notice.problems.count > 1 {
                            Text("+\(notice.problems.count - 1) more")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(Space.m)
        .frame(width: 340, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Radius.panel))
        .fixedSize(horizontal: false, vertical: true)
    }

    private func header(_ icon: some View, _ title: String, _ question: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: Space.s + 2) {
            icon
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title).font(.headline)
                Text(question)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(Theme.meta)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct CallAppIcon: View {
    let bundleID: String

    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)
        } else {
            Image(systemName: "phone")
                .font(.title2)
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)
        }
    }
}
