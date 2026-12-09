import AppKit
import MuninnCore
import MuninnSystem
import SwiftUI

/// Listens for the typed shortcut while a recorder is listening. It takes the key events of the recorder's own window and
/// passes every other event on.
@MainActor
final class ShortcutRecorderSession: ObservableObject {
    @Published var notice: String?
    weak var window: NSWindow?
    private var monitor: Any?

    private static let escape = 53

    func begin(_ shortcut: RecordingShortcut, model: AppModel) {
        end()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let consumed = MainActor.assumeIsolated { self?.consume(event, for: shortcut, model: model) ?? false }
            return consumed ? nil : event
        }
    }

    func end() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        notice = nil
    }

    /// Whether the event was a key press in the recorder's own window, which the recorder takes.
    private func consume(_ event: NSEvent, for shortcut: RecordingShortcut, model: AppModel) -> Bool {
        guard let window, event.window === window else { return false }
        handle(event, for: shortcut, model: model)
        return true
    }

    private func handle(_ event: NSEvent, for shortcut: RecordingShortcut, model: AppModel) {
        if Int(event.keyCode) == Self.escape {
            model.listeningShortcut = nil
            return
        }
        let flags = event.modifierFlags
        var modifiers: [String] = []
        if flags.contains(.control) { modifiers.append("control") }
        if flags.contains(.option) { modifiers.append("option") }
        if flags.contains(.shift) { modifiers.append("shift") }
        if flags.contains(.command) { modifiers.append("command") }
        let key = HotkeyLabel.recordableKey(forKeyCode: Int(event.keyCode), modifiers: modifiers)
        switch ShortcutCapture.evaluate(key: key, modifiers: modifiers, for: shortcut, in: model.editedSettings) {
        case .accept(let hotkey):
            model.updateSettings { $0[keyPath: shortcut.keyPath] = hotkey }
            model.listeningShortcut = nil
        case .unchanged:
            let stored = model.editedSettings[keyPath: shortcut.keyPath]
            model.updateSettings { $0[keyPath: shortcut.keyPath] = stored }
            model.listeningShortcut = nil
        case .refuse(let refusal):
            switch refusal {
            case .unknownKey:
                notice = "Use a letter, a digit or F1 to F12"
            case .needsTwoModifiers:
                notice = "Use two of control, option and command"
            case .taken(let other):
                let pressed = Hotkey(key: key ?? "", modifiers: modifiers)
                notice = "\(HotkeyLabel.symbols(pressed)) is already the \(other.noun)"
            }
        }
    }
}

/// Finds the window the recorder is in.
private struct WindowReader: NSViewRepresentable {
    let session: ShortcutRecorderSession

    func makeNSView(context: Context) -> NSView {
        let view = WindowView()
        view.session = session
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? WindowView)?.session = session
    }

    private final class WindowView: NSView {
        weak var session: ShortcutRecorderSession?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            session?.window = window
        }
    }
}

/// A button that shows a shortcut's keys and records a new one from the keys the user types.
struct ShortcutRecorder: View {
    let shortcut: RecordingShortcut

    @EnvironmentObject private var model: AppModel
    @StateObject private var session = ShortcutRecorderSession()

    private var isListening: Bool { model.listeningShortcut == shortcut }

    var body: some View {
        let stored = model.editedSettings[keyPath: shortcut.keyPath]
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.s) {
                Button {
                    model.listeningShortcut = isListening ? nil : shortcut
                } label: {
                    Text(isListening ? "Type a shortcut…" : HotkeyLabel.symbols(stored))
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("\(shortcut.title) shortcut, \(HotkeyLabel.spoken(stored))")
                .accessibilityValue(isListening ? "Listening for a shortcut" : "")
                .accessibilityHint("Click, then type a new shortcut")
                if isListening {
                    Text("Esc cancels")
                        .font(Theme.meta)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            if let notice = session.notice {
                ProblemCard(problem: .notice(notice), role: .attention, compact: true, handlers: ProblemHandlers())
            }
        }
        .background(WindowReader(session: session))
        .onChange(of: isListening) { _, listening in
            if listening {
                session.begin(shortcut, model: model)
            } else {
                session.end()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { notification in
            if isListening, let window = session.window, notification.object as? NSWindow === window {
                model.listeningShortcut = nil
            }
        }
        .onDisappear {
            session.end()
            if isListening { model.listeningShortcut = nil }
        }
    }
}
