# Changelog

All notable changes to Muninn are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions are release times,
`YYYYMMDD-HHMM` in the maintainer's local time: a version says when a release was made, not
whether it is compatible with the one before. Each section says what changed.

## [Unreleased]

### Added

- A Record shortcut, Control-Option-Command-R by default, records the call Muninn offers or
  starts a conversation.
- A Meeting menu with shortcuts: Regenerate (⌘R), Email recap (⌘D), File in Obsidian (⌘E), play
  or pause (Space), Find (⌘F) and Move to Trash (⌘⌫).

### Changed

- Choose the apps Muninn watches from a list, and set shortcuts by typing them.
- The model pickers say which model is fast and which is most accurate.
- Permissions shows all four permissions, each with a button to its pane in System Settings.
- The menu bar menu leads with what Muninn is doing and lists recent meetings with their status.
- The call prompt sits under the menu bar icon and shows the calling app's icon.
- The recording pill can pause, shows its warnings as text and remembers where you put it.
- A recording stopped while it was still starting is kept and transcribed when it already holds
  audio, instead of being deleted.
- Settings is a sidebar window, and its Dictionary pane is now called Vocabulary.
- Each engine is a card with its status and a Test button. This Mac and the Network Mac are
  checked when the Engines pane opens and when their settings change; Claude is checked only
  when you test it.
- Each Microsoft account is a card with its own status and problems.
- A setting that fails to save shows its problem next to the field and keeps what you typed.
- The sign-in sheet says when its code expires and confirms the copy.
- VoiceOver reads the player's speed, mix and times, the meeting list's counts and progress, and
  the attendees left out of the header.
- Meeting titles, times and clients cut short in the list show in full on hover.

### Fixed

- Settings no longer says there is no Claude key when the key can't be read.

## [20261108-0006] - 2026-11-08

### Added

- Muninn records calls (Teams and others) and in-person conversations without a bot, transcribes
  them on your Mac in Dutch, French and English, and writes a recap with action points that you
  copy into any mail app.
- Meetings file into your Obsidian vault.
- Install with Homebrew: `brew install --cask michaelrigart/tap/muninn`.
- Releases are signed with a stable certificate, so the permissions you give Muninn survive
  updates.
- An app icon, and a Muninn raven in the menu bar in place of the waveform.
- Muninn has a Dock icon and opens its windows in front.
- An Activity window lists what Muninn did and what went wrong, with Copy diagnostics for bug
  reports. Open it from the menu bar or the Help menu.
- Meetings show their processing step, their place in the queue and speech model downloads, and
  the sidebar and the menu bar show work in progress.
- A "Needs attention" list, and a notification, for meetings you have to act on.
- Listen back to a meeting: a player under the meeting plays the recording, and the transcript
  follows along, highlighting the passage and the word being spoken. Click a sentence or a
  recap source to play from there.
- Every recap edit can be undone with ⌘Z, including removing a subject, bullet or action.
- Find in the transcript (⌘F) highlights every match, and Copy all copies the whole transcript.
- Move a transcript line, or a selection of lines, to another speaker or a new one: right-click
  and choose Change speaker.
- A meeting without a calendar event shows its speakers in the header; click one to rename it.

### Changed

- Errors say what happened and what to do next, with the technical details one click away.
- When Ollama isn't running on This Mac, a meeting waits instead of failing, and carries on
  within about 15 seconds of starting it.
- Muninn asks for permission to send notifications the first time it has one to send.
- The Meetings window has a toolbar for the recap, the transcript, the engine, the email recap
  and Obsidian, and a calmer header, recap and transcript.
- The Email recap sheet copies the recipients, the subject and the recap, each with its own Copy
  button, to paste into any mail app. Recipients are chosen there too.
- Meetings move to the Trash instead of being deleted, so they can be put back from Finder, and
  they reappear in Muninn by themselves.
- Sidebar search also looks in recaps and transcripts, and each row shows the time, duration,
  client and status.
- Recap sources show the time in the transcript instead of a segment number.
- Renaming a speaker says that it renames them everywhere.
- Each speaker keeps their colour when lines move between speakers.

### Fixed

- Muninn's dialogs show the Muninn icon instead of a blank placeholder.

[Unreleased]: https://github.com/michaelrigart/muninn/compare/20261108-0006...HEAD
[20261108-0006]: https://github.com/michaelrigart/muninn/releases/tag/20261108-0006
