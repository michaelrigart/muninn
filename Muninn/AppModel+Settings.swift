import MuninnCore
import SwiftUI

extension AppModel {
    /// What the Settings window shows: the stored settings with the held field edits applied. The rest of the app reads
    /// `settings`.
    var editedSettings: MuninnCore.Settings {
        heldEdits.applied(to: settings)
    }

    /// A control's binding: it shows the edited settings and saves a change of its own setting.
    func settingsBinding<T>(_ keyPath: WritableKeyPath<MuninnCore.Settings, T>) -> Binding<T> {
        Binding(
            get: { self.editedSettings[keyPath: keyPath] },
            set: { newValue in self.updateSettings { $0[keyPath: keyPath] = newValue } }
        )
    }
}
