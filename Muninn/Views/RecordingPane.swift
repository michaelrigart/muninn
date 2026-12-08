import MuninnCore
import MuninnSpeech
import SwiftUI

struct RecordingPane: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section("Call apps") {
                WatchListPicker()
                SettingsHelp("Muninn offers to record when one of these apps starts using the microphone.")
            }
            Section("Shortcuts") {
                ForEach(RecordingShortcut.allCases, id: \.self) { shortcut in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        SettingsRow(shortcut.title) {
                            ShortcutRecorder(shortcut: shortcut)
                        }
                        if let problem = model.shortcutProblems[shortcut] {
                            ProblemCard(
                                problem: problem,
                                compact: true,
                                handlers: ProblemHandlers(),
                                showInActivity: { model.showInActivity(problem) }
                            )
                        }
                    }
                }
                SettingsHelp("The Record shortcut records the call Muninn offers, or starts a conversation when none is offered.")
            }
            Section("Recording") {
                Toggle("Show the recording pill", isOn: model.settingsBinding(\.showPill))
                Toggle("Echo cancellation (use when on speakers)", isOn: model.settingsBinding(\.recording.voiceProcessing))
                SettingsHelp("Removes the call from the microphone track when the call plays on the laptop speakers. It applies from the next recording.")
            }
            Section("Speech models") {
                LiveModelPicker()
                ModelPicker(title: "Final model", selection: model.settingsBinding(\.finalModel))
            }
        }
        .formStyle(.grouped)
    }
}

private func modelName(_ id: String) -> String {
    SpeechModelID(rawValue: id)?.pickerName ?? id
}

private struct LiveModelPicker: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let ids = SpeechModelID.allCases.filter(\.supportsLive).map(\.rawValue)
        Picker("Live model", selection: Binding(
            get: { SpeechModelID.liveModel(named: model.editedSettings.liveModel).rawValue },
            set: { value in model.updateSettings { $0.liveModel = value } }
        )) {
            ForEach(ids, id: \.self) { Text(modelName($0)) }
        }
    }
}

private struct ModelPicker: View {
    let title: String
    @Binding var selection: String

    var body: some View {
        let ids = SpeechModelID.allCases.map(\.rawValue)
        Picker(title, selection: $selection) {
            ForEach(ids.contains(selection) ? ids : ids + [selection], id: \.self) { Text(modelName($0)) }
        }
    }
}
