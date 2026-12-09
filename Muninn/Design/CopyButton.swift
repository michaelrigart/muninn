import SwiftUI

/// A borderless Copy button that reads "Copied" for 1.5 s after `copy` returns true.
struct CopyButton: View {
    let part: String
    let help: String
    let disabledReason: String?
    let copy: () -> Bool

    @State private var copied = false
    @State private var copies = 0

    var body: some View {
        Button {
            if copy() {
                copied = true
                copies += 1
                AccessibilityNotification.Announcement("Copied").post()
            }
        } label: {
            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .accessibilityLabel("Copy \(part)")
        .disabled(disabledReason != nil)
        .help(disabledReason ?? help)
        .task(id: copies) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { copied = false }
        }
    }
}
