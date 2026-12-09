import AppKit
import AVFoundation
import MuninnCore
import SwiftUI
import UserNotifications

struct PermissionsPane: View {
    @State private var microphone = AVCaptureDevice.authorizationStatus(for: .audio)
    @State private var notifications = NotificationsReport.loading

    private enum NotificationsReport {
        case loading
        case notReported
        case status(UNAuthorizationStatus)
    }

    private enum Role {
        case success
        case attention
        case problem
        case secondary
    }

    private static let privacy = "x-apple.systempreferences:com.apple.preference.security?"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                card(
                    "Microphone",
                    state: microphoneState,
                    "macOS asks the first time a recording starts. Without it, Muninn can't record.",
                    button: "Open Microphone settings",
                    url: Self.privacy + "Privacy_Microphone"
                )
                card(
                    "Notifications",
                    state: notificationsState,
                    "macOS asks the first time Muninn has a recap ready or a meeting needs you.",
                    button: "Open Notifications settings",
                    url: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=" + AppIdentity.bundleIdentifier
                )
                card(
                    "System Audio Recording",
                    state: ("Not reported by macOS", .secondary),
                    "macOS asks the first time Muninn records a call. If it's denied, the call's side of the recording is silent, and after a minute the pill warns that it hears no call audio.",
                    button: "Open System Audio Recording settings",
                    url: Self.privacy + "Privacy_AudioCapture"
                )
                card(
                    "Local Network",
                    state: ("Not reported by macOS", .secondary),
                    "macOS asks the first time Muninn contacts the Network Mac. If it's denied, the Network Mac's card says it can't be reached.",
                    button: "Open Local Network settings",
                    url: Self.privacy + "Privacy_LocalNetwork"
                )
            }
            .padding(Space.m)
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func card(_ name: String, state: (String, Role), _ sentence: String, button: String, url: String) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(name)
                .font(Theme.interface.weight(.semibold))
                .foregroundStyle(Theme.primaryText)
                .accessibilityAddTraits(.isHeader)
            Text(state.0.isEmpty ? " " : state.0)
                .font(Theme.meta)
                .foregroundStyle(Self.color(state.1))
            Text(sentence)
                .font(Theme.meta)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Button(button) {
                if let url = URL(string: url) { NSWorkspace.shared.open(url) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .settingsCard()
    }

    private var microphoneState: (String, Role) {
        switch microphone {
        case .authorized: ("Allowed", .success)
        case .denied: ("Denied", .problem)
        case .restricted: ("Restricted", .problem)
        case .notDetermined: ("Not asked yet", .secondary)
        @unknown default: ("Not reported by macOS", .secondary)
        }
    }

    private var notificationsState: (String, Role) {
        switch notifications {
        case .loading: ("", .secondary)
        case .notReported: ("Not reported by macOS", .secondary)
        case .status(let status):
            switch status {
            case .authorized, .provisional, .ephemeral: ("Allowed", .success)
            case .denied: ("Off", .attention)
            case .notDetermined: ("Not asked yet", .secondary)
            @unknown default: ("Not reported by macOS", .secondary)
            }
        }
    }

    private static func color(_ role: Role) -> Color {
        switch role {
        case .success: Theme.success
        case .attention: Theme.attentionText
        case .problem: Theme.problem
        case .secondary: Theme.secondaryText
        }
    }

    private func refresh() {
        microphone = AVCaptureDevice.authorizationStatus(for: .audio)
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            notifications = .notReported
            return
        }
        Task {
            notifications = .status(await UNUserNotificationCenter.current().notificationSettings().authorizationStatus)
        }
    }
}
