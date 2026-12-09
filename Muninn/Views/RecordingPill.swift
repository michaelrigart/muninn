import AppKit
import MuninnAudio
import MuninnCore
import SwiftUI

@MainActor
final class RecordingPillPanel {
    private let host: PanelHost<RecordingPillView>

    init(controller: RecordingController, position: RememberedPosition) {
        host = PanelHost(
            rootView: RecordingPillView(controller: controller, metrics: controller.metrics),
            movableByBackground: true,
            resetsOnHide: false,
            place: { size in
                PanelPlacement.restored(position.load(), size: size, screens: Screens.areas)
                    ?? PanelPlacement.topCentre(size: size, in: Screens.pointerVisibleFrame)
            },
            onUserMove: { position.save($0) }
        )
    }

    func show() { host.show() }
    func hide() { host.hide() }
}

struct RecordingPillView: View {
    @ObservedObject var controller: RecordingController
    @ObservedObject var metrics: LiveMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            row
            ForEach(warnings, id: \.self) { warning in
                Text(warning)
                    .font(Theme.meta)
                    .foregroundStyle(Theme.attentionText)
                    .padding(.horizontal, Space.s)
                    .padding(.vertical, Space.xs)
                    .frame(maxWidth: 300, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(Theme.contentBackground, in: RoundedRectangle(cornerRadius: Radius.chip))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .fixedSize()
    }

    /// Every interruption and the call-audio warning, as lines under the row.
    private var warnings: [String] {
        var lines: [String] = []
        if let interruption = controller.interruption { lines.append(Self.warningLine(for: interruption)) }
        if let warning = controller.callAudioWarning { lines.append(warning.title) }
        return lines
    }

    private var row: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Theme.recording)
                .frame(width: 10, height: 10)
                .opacity(controller.isPaused ? 0.35 : 1)
                .accessibilityElement()
                .accessibilityLabel(controller.isPaused ? "Paused" : "Recording")
            if controller.isStarting {
                ProgressView().controlSize(.small)
                Text("Starting…")
                    .foregroundStyle(Theme.secondaryText)
            } else {
                Text(Timestamp.format(metrics.elapsed))
                    .monospacedDigit()
                if controller.isPaused {
                    Text("Paused")
                        .foregroundStyle(Theme.secondaryText)
                }
                meter("mic.fill", level: metrics.micLevel, label: "Your level")
                if !controller.isConversation {
                    meter("speaker.wave.2.fill", level: metrics.systemLevel, label: "Call level")
                }
                Button {
                    controller.flag()
                } label: {
                    HStack(spacing: 2) {
                        Image(systemName: "flag.fill")
                        if controller.flagCount > 0 {
                            Text("\(controller.flagCount)")
                                .font(Theme.meta)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Flag this moment")
                .accessibilityValue(controller.flagCount > 0 ? (controller.flagCount == 1 ? "1 flag" : "\(controller.flagCount) flags") : "")
                .help("Flag this moment")
                Button {
                    if controller.isPaused { controller.resume() } else { controller.pause() }
                } label: {
                    Image(systemName: controller.isPaused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(.plain)
                .disabled(controller.isFinishing)
                .accessibilityLabel(controller.isPaused ? "Resume recording" : "Pause recording")
                .help(controller.isPaused ? "Resume recording" : "Pause recording")
            }
            Button {
                Task { await controller.stop() }
            } label: {
                Image(systemName: "stop.fill")
                    .foregroundStyle(Theme.recording)
            }
            .buttonStyle(.plain)
            .disabled(controller.isFinishing)
            .accessibilityLabel("Stop recording")
            .help("Stop recording")
        }
    }

    private func meter(_ symbol: String, level: Float, label: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.caption2)
                .foregroundStyle(Theme.secondaryText)
            LevelBar(level: level)
                .frame(width: 32, height: 6)
        }
        .help(label)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(Int((min(max(level, 0), 1) * 100).rounded())) percent")
    }

    /// The line an interruption shows under the row. The reasons stay in the log.
    static func warningLine(for interruption: RecordingInterruption) -> String {
        let track = interruption.track == .mic ? "Microphone" : "Call audio"
        switch interruption {
        case .configurationChanged: return "\(track): audio device changed, restarting"
        case .restartFailed: return "\(track) stopped"
        case .deviceStopped: return "\(track): device stopped"
        case .writeFailed: return Problems.recordingTrackStopped(track: interruption.track.recordingName).title
        }
    }
}

private struct LevelBar: View {
    let level: Float

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: proxy.size.width * CGFloat(min(max(level, 0), 1)))
            }
        }
    }
}
