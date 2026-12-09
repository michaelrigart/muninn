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
}

extension FocusedValues {
    @Entry var meetingMenu: MeetingMenuActions?
}
