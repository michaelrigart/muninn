import AppKit

/// Sends ⌘⌫ to the window while text is being edited, because the main menu's ⌘⌫ would otherwise take the key from it.
@MainActor
enum TextEditingKeys {
    private static var monitor: Any?

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let handled = MainActor.assumeIsolated { handle(event) }
            return handled ? nil : event
        }
    }

    /// Whether the event was a ⌘⌫ the window's editable text view took.
    private static func handle(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command, event.keyCode == 51,
              let window = event.window,
              let text = window.firstResponder as? NSTextView, text.isEditable else { return false }
        window.sendEvent(event)
        return true
    }
}
