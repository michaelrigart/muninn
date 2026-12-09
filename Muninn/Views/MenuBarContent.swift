import AppKit
import MuninnCore
import MuninnSystem
import SwiftUI

struct MenuBarContent: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var recorder: RecordingController
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        statusBlock
        controls
        if recorder.isActive {
            Button("Show live transcript") {
                WindowPresenter.present { openWindow(id: "live-transcript") }
            }
        }
        let recent = Array(model.meetings.prefix(5))
        if !recent.isEmpty {
            Divider()
            Text("Recent")
            ForEach(recent) { meeting in
                recentItem(meeting)
            }
        }
        Divider()
        Button("Open Meetings") { openMeetings() }
            .keyboardShortcut("o")
        Button("Activity") {
            WindowPresenter.present { openWindow(id: "activity") }
        }
        Button("Settings…") {
            WindowPresenter.present { openSettings() }
        }
        .keyboardShortcut(",")
        Divider()
        Button("Quit Muninn") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    @ViewBuilder
    private var statusBlock: some View {
        let workLine = ProcessingDisplay.workLine(meetings: model.meetings, snapshot: model.pipelineSnapshot)
        let attentionLine = ProcessingDisplay.attentionLine(count: model.meetings.filter { ProcessingDisplay.needsAttention($0, snapshot: model.pipelineSnapshot) }.count)
        let signIns = model.settings.accounts.filter { model.signInNeeded.contains($0.id) }
        let problems = recorder.notice?.problems ?? []
        if recorder.isActive {
            RecordingStatusLine(metrics: recorder.metrics, isStarting: recorder.isStarting, isFinishing: recorder.isFinishing, isPaused: recorder.isPaused)
        }
        if let workLine {
            Text(workLine)
        }
        if let attentionLine {
            Button(attentionLine) {
                model.sidebarFilter = .needsAttention
                openMeetings()
            }
        }
        ForEach(signIns, id: \.id) { account in
            Button("Sign in again to \(account.displayName)…") { model.showSettings(.accounts) }
        }
        if !problems.isEmpty {
            ForEach(problems, id: \.title) { problem in
                Button(MenuText.oneLine(problem.title)) { model.showInActivity(problem) }
            }
            Button("Dismiss") { recorder.notice = nil }
        }
        if recorder.isActive || workLine != nil || attentionLine != nil || !signIns.isEmpty || !problems.isEmpty {
            Divider()
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch recorder.state {
        case .recording:
            if !recorder.isStarting && !recorder.isFinishing {
                Button("Flag this moment") { recorder.flag() }
                if recorder.isPaused {
                    Button("Resume") { recorder.resume() }
                } else {
                    Button("Pause") { recorder.pause() }
                }
            }
            Button("Stop recording") { Task { await recorder.stop() } }
                .disabled(recorder.isFinishing)
        case .offering(let call):
            Button("Record call in \(call.appName)") { recorder.record() }
                .keyboardShortcut(Self.shortcut(for: recorder.recordHotkeyHint))
            Button("Not this one") { recorder.decline() }
        case .confirmAllAudio(let call):
            Button("Record all audio (can't isolate \(call.appName))") { recorder.confirmAllAudio() }
            Button("Cancel") { recorder.cancelAllAudio() }
        case .idle:
            ForEach(recorder.activeCalls, id: \.bundleID) { call in
                Button("Record call in \(call.appName)") { recorder.startCall(bundleID: call.bundleID, pid: call.pid) }
            }
            Button("Record a conversation") { recorder.startConversation() }
                .keyboardShortcut(Self.shortcut(for: recorder.recordHotkeyHint))
        }
    }

    @ViewBuilder
    private func recentItem(_ meeting: Meeting) -> some View {
        let now = Date()
        let calendar = Calendar.current
        let group = MeetingGrouping.group(of: meeting.startedAt, now: now, calendar: calendar)
        let time = MeetingLabels.sidebarTime(start: meeting.startedAt, end: meeting.endedAt, group: group, now: now, calendar: calendar, locale: .current)
        let title = "\(MenuText.oneLine(meeting.title, limit: 40)) · \(time)"
        let dot = statusDot(for: meeting)
        Button {
            model.selectedMeetingID = meeting.id
            openMeetings()
        } label: {
            if let dot {
                Label {
                    Text(title)
                } icon: {
                    Image(nsImage: dot.image)
                        .renderingMode(.original)
                        .accessibilityLabel(dot.words)
                }
            } else {
                Text(title)
            }
        }
    }

    private func statusDot(for meeting: Meeting) -> (image: NSImage, words: String)? {
        let sign = SidebarSign.sign(
            for: meeting,
            progress: model.progress(for: meeting),
            needsAttention: ProcessingDisplay.needsAttention(meeting, snapshot: model.pipelineSnapshot)
        )
        switch sign {
        case .progress(_, let label): return (Self.dot(Theme.accent, words: label), label)
        case .queued: return (Self.dot(Theme.accent, words: "Waiting its turn"), "Waiting its turn")
        case .attention: return (Self.dot(Theme.attentionFill, words: "Needs attention"), "Needs attention")
        case .recording: return (Self.dot(Theme.recording, words: "Recording"), "Recording")
        case .filed, .none: return nil
        }
    }

    private static func dot(_ color: Color, words: String) -> NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: 8, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor(color)]))
        let image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: words)?.withSymbolConfiguration(configuration) ?? NSImage()
        image.isTemplate = false
        return image
    }

    /// The Record shortcut as the menu shows it: nil when the shortcut can't be used or its key has no menu equivalent.
    private static func shortcut(for hotkey: Hotkey?) -> KeyboardShortcut? {
        guard let hotkey else { return nil }
        let name = hotkey.key.uppercased()
        let equivalent: KeyEquivalent
        if name.hasPrefix("F"), let number = Int(name.dropFirst()), (1...12).contains(number),
           let scalar = UnicodeScalar(NSF1FunctionKey + number - 1) {
            equivalent = KeyEquivalent(Character(scalar))
        } else {
            let typed = HotkeyLabel.key(hotkey).lowercased()
            guard typed.count == 1, let character = typed.first, character.isLetter || character.isNumber else { return nil }
            equivalent = KeyEquivalent(character)
        }
        var modifiers: EventModifiers = []
        for name in hotkey.modifiers {
            switch name.lowercased() {
            case "control": modifiers.insert(.control)
            case "option": modifiers.insert(.option)
            case "shift": modifiers.insert(.shift)
            case "command": modifiers.insert(.command)
            default: break
            }
        }
        return KeyboardShortcut(equivalent, modifiers: modifiers)
    }

    private func openMeetings() {
        WindowPresenter.present { openWindow(id: "meetings") }
    }
}

/// Its own view, so only this line follows the elapsed time.
private struct RecordingStatusLine: View {
    @ObservedObject var metrics: LiveMetrics
    let isStarting: Bool
    let isFinishing: Bool
    let isPaused: Bool

    var body: some View {
        if isStarting {
            Text("Starting…")
        } else if isFinishing {
            Text("Finishing…")
        } else {
            Text("\(isPaused ? "Paused" : "Recording") · \(Timestamp.format(metrics.elapsed))")
        }
    }
}

/// The menu content isn't alive while the menu is closed, so the menu bar label opens the Meetings, Activity and Settings windows on request.
struct WindowOpener: ViewModifier {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    func body(content: Content) -> some View {
        content
            .onChange(of: model.openMeetingsRequest) {
                WindowPresenter.present { openWindow(id: "meetings") }
            }
            .onChange(of: model.openActivityRequest) {
                WindowPresenter.present { openWindow(id: "activity") }
            }
            .onChange(of: model.openSettingsRequest) {
                WindowPresenter.present { openSettings() }
            }
    }
}
