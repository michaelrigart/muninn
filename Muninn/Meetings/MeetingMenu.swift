import SwiftUI

/// What the Meeting menu runs for the meeting the Meetings window shows, and why each action is unavailable.
struct MeetingMenuActions {
    struct Item {
        var disabledReason: String?
        var run: () -> Void
    }

    var regenerateTitle: String
    var regenerate: Item
    var emailRecap: Item
    var obsidian: Item
    var isPlaying: Bool
    var playPause: Item
    var find: Item
    var moveToTrash: Item
    /// Why no item can run now, whatever its own reason; nil leaves each item to its own.
    var unavailableReason: String?
}

extension FocusedValues {
    @Entry var meetingMenu: MeetingMenuActions?
}
