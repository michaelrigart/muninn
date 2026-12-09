import AppKit
import MuninnCore
import SwiftUI

struct MeetingDetail: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: MeetingPlayer
    @Environment(\.undoManager) private var undoManager
    let meeting: Meeting
    @Binding var tab: DetailTab
    @Binding var transcriptMode: TranscriptMode

    @State private var summary: Summary?
    @State private var document: RecapDocument?
    @State private var recapFocus = RecapFocus()
    @State private var transcript: Transcript?
    @State private var clean: CleanTranscript?
    @State private var lanes: [PlaybackLane] = []
    @State private var speakerIndices: [String: Int] = [:]
    @State private var saveError: Problem?
    @State private var speakerError: Problem?
    @State private var transcriptFilesProblem: Problem?
    @State private var showingEmailRecap = false
    @StateObject private var transcriptController = TranscriptController()

    private var summaryUnsaved: Bool { model.unsavedSummaries[meeting.id] != nil }
    private var canPlay: Bool { player.meetingID == meeting.id && player.state == .ready }

    private struct LoadKey: Hashable {
        let id: MeetingID
        let status: ProcessingStatus
        let engine: EngineKind?
        let reloadRevision: Int
    }

    var body: some View {
        VStack(spacing: 0) {
            if let speakerError {
                problemCard(speakerError, onDismiss: { self.speakerError = nil })
            }
            if let transcriptFilesProblem {
                problemCard(transcriptFilesProblem, tryAgain: retryTranscriptFiles, onDismiss: { self.transcriptFilesProblem = nil })
            }
            if let saveError {
                problemCard(saveError, tryAgain: saveRetry, onDismiss: { self.saveError = nil })
            }
            if let actionError = model.actionErrors[meeting.id] {
                problemCard(
                    actionError,
                    tryAgain: model.failedActions[meeting.id] == nil ? nil : { model.retryAction(meeting.id) },
                    onDismiss: { model.actionErrors[meeting.id] = nil }
                )
            }
            if let notice = model.actionNotices[meeting.id] {
                problemCard(notice, onDismiss: { model.actionNotices[meeting.id] = nil })
            }
            if let success = model.actionSuccesses[meeting.id] {
                successCard(success)
            }
            MeetingStatusCards(meeting: meeting)
            MeetingHeader(
                meeting: meeting,
                transcript: transcript,
                speakerIndices: speakerIndices,
                edit: edit,
                report: report,
                onRename: renameSpeaker
            )
            Divider()
            switch tab {
            case .recap:
                if summaryUnsaved {
                    Label("Unsaved recap changes", systemImage: "exclamationmark.circle")
                        .font(.callout)
                        .foregroundStyle(Theme.attentionText)
                        .padding(.vertical, Space.s)
                }
                recapEditor
            case .transcript:
                if let transcript {
                    TranscriptTextView(
                        meeting: meeting,
                        transcript: transcript,
                        clean: clean,
                        mode: transcriptMode,
                        controller: transcriptController,
                        speakerChangeRefusal: MeetingCommands.speakerChangeRefusal(
                            status: meeting.status,
                            progress: model.progress(for: meeting),
                            hasJob: model.pipelineSnapshot.jobs.contains(meeting.id)
                        ),
                        onRename: renameSpeaker,
                        onChangeSpeaker: changeSpeaker,
                        onSeek: listen(from:)
                    )
                    .overlay(alignment: .bottomTrailing) {
                        TranscriptFollowButton(controller: transcriptController, meetingID: meeting.id)
                    }
                } else {
                    ContentUnavailableView("No transcript yet", systemImage: "text.alignleft")
                }
            }
        }
        .background(Theme.contentBackground)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if meeting.status != .recording {
                PlayerBar(meeting: meeting, lanes: lanes, speakerIndices: speakerIndices)
            }
        }
        .navigationTitle(meeting.title)
        .toolbar {
            MeetingToolbar(
                meeting: meeting,
                summary: summary,
                tab: $tab,
                transcriptMode: $transcriptMode,
                transcript: transcriptController,
                hasTranscript: transcript != nil,
                restorePrevious: restorePrevious,
                openEmailRecap: { showingEmailRecap = true }
            )
        }
        .focusedSceneValue(\.meetingMenu, showingEmailRecap ? nil : menuActions)
        .sheet(isPresented: $showingEmailRecap) { EmailRecapSheet(meeting: meeting, summary: summary) }
        .onReceive(player.seeks) { _ in
            if player.meetingID == meeting.id { transcriptController.following = true }
        }
        .onChange(of: tab) { recapFocus.resign() }
        .onDisappear {
            recapFocus.resign()
            guard let document else { return }
            document.endTyping(undoManager: undoManager)
            undoManager?.removeAllActions(withTarget: document)
            self.document = nil
        }
        .task(id: LoadKey(id: meeting.id, status: meeting.status, engine: meeting.summaryEngine, reloadRevision: model.reloadRevision)) {
            let store = model.store
            let id = meeting.id
            if let unsaved = model.unsavedSummaries[id] {
                summary = unsaved.summary
                if saveError == nil { saveError = unsaved.problem }
            } else {
                summary = model.loadFile("summary.json", for: meeting) { try store.loadSummary(id) }
            }
            transcript = model.loadFile("transcript.json", for: meeting) { try store.loadTranscript(id) }
            player.timeline = transcript.map(SegmentTimeline.init(transcript:))
            clean = model.loadFile("transcript.clean.json", for: meeting) { try store.loadClean(id) }
            lanes = transcript.map(PlaybackLanes.lanes(for:)) ?? []
            speakerIndices = transcript.map(SpeakerColours.indices(for:)) ?? [:]
            adoptDocument()
        }
    }

    private var menuActions: MeetingMenuActions {
        let context = model.commandContext(for: meeting, hasRecap: summary != nil, hasTranscript: transcript != nil)
        let engine = MeetingCommands.regenerateEngine(for: meeting, defaultEngine: model.settings.defaultEngine)
        let id = meeting.id
        return MeetingMenuActions(
            regenerateTitle: MeetingCommands.regenerateTitle(engine),
            regenerate: .init(disabledReason: MeetingCommands.disabledReason(.regenerate, context)) {
                model.regenerate(id, engine: engine)
            },
            emailRecap: .init(disabledReason: MeetingCommands.disabledReason(.emailRecap, context)) {
                showingEmailRecap = true
            },
            obsidian: .init(disabledReason: MeetingCommands.disabledReason(.obsidian, context)) {
                model.exportToObsidian(id)
            },
            isPlaying: player.isPlaying && canPlay,
            playPause: .init(disabledReason: playDisabledReason) {
                if let event = NSApp.currentEvent, event.type == .keyDown, event.isARepeat { return }
                player.toggle()
            },
            find: .init(disabledReason: MeetingCommands.disabledReason(.find, context)) {
                tab = .transcript
                transcriptController.requestFind()
            },
            moveToTrash: .init(disabledReason: MeetingCommands.disabledReason(.moveToTrash, context)) {
                model.trashMeeting(id)
            }
        )
    }

    private var playDisabledReason: String? {
        if canPlay { return nil }
        if meeting.status == .recording { return "Stop the recording first" }
        switch player.meetingID == meeting.id ? player.state : .loading {
        case .unavailable: return "The recording for this meeting isn't available"
        case .failed: return "The recording couldn't be loaded"
        default: return "The recording is still loading"
        }
    }

    private var recapEditor: some View {
        let context = model.commandContext(for: meeting, hasRecap: summary != nil)
        return RecapEditor(
            meeting: meeting,
            document: document,
            focus: recapFocus,
            summary: summary,
            segmentStarts: segmentStarts,
            canPlay: canPlay,
            onSource: show(segment:),
            hasPreviousVersion: context.hasPreviousRecap,
            onPreviousVersion: restorePrevious,
            previousVersionReason: MeetingCommands.disabledReason(.previousVersion, context)
        )
    }

    private var segmentStarts: [Int: TimeInterval] {
        Dictionary(
            (transcript?.segments ?? []).map { ($0.id, $0.start) },
            uniquingKeysWith: min
        )
    }

    /// Points the recap document at the loaded summary: a new document the first time, `replace` afterwards when the
    /// recap changed, which drops the undo history of what was replaced.
    private func adoptDocument() {
        guard let summary else {
            if let document {
                recapFocus.resign()
                document.endTyping(undoManager: undoManager)
                undoManager?.removeAllActions(withTarget: document)
            }
            document = nil
            return
        }
        guard let document else {
            self.document = RecapDocument(summary: summary, save: saveSummary)
            return
        }
        var loaded = summary
        loaded.edited = document.summary.edited
        guard loaded != document.summary else { return }
        RecapEditing(document: document, undoManager: undoManager, focus: recapFocus).replace(with: summary)
    }

    private func edit(_ change: (inout Meeting) -> Void) {
        do {
            try model.mutate(meeting.id, change)
        } catch {
            report(error)
        }
    }

    private func report(_ error: Error) {
        show(problem(for: error))
    }

    private func problem(for error: Error) -> Problem {
        ProblemTranslator.problem(for: error, in: ProblemContext(stage: .savingEdits, subject: "your changes"))
    }

    private func show(_ problem: Problem) {
        if saveError != problem {
            model.activity.record(problem, area: .recap, meeting: meeting)
        }
        saveError = problem
    }

    private func saveSummary(_ updated: Summary) {
        var updated = updated
        updated.edited = true
        summary = updated
        do {
            try model.store.saveEditedSummary(updated, for: meeting.id)
            if summaryUnsaved {
                saveError = nil
                model.unsavedSummaries[meeting.id] = nil
            }
        } catch {
            let failure = problem(for: error)
            model.unsavedSummaries[meeting.id] = UnsavedSummary(summary: updated, problem: failure)
            show(failure)
        }
    }

    private func restorePrevious() {
        do {
            summary = try model.restorePreviousSummary(meeting.id)
            model.unsavedSummaries[meeting.id] = nil
            saveError = nil
            adoptDocument()
        } catch {
            do {
                summary = try model.store.loadSummary(meeting.id)
                report(error)
            } catch let reloadError {
                summary = nil
                model.activity.record(failure: reloadError, in: ProblemContext(stage: .loadingMeetings), meeting: meeting)
                report(error)
            }
            adoptDocument()
        }
    }

    private var saveRetry: (() -> Void)? {
        guard summaryUnsaved, let summary else { return nil }
        return { saveSummary(summary) }
    }

    private func problemCard(_ problem: Problem, tryAgain: (() -> Void)? = nil, onDismiss: @escaping () -> Void) -> some View {
        ProblemCard(
            problem: problem,
            role: problem.severity == .warning ? .attention : nil,
            handlers: model.problemHandlers(tryAgain: tryAgain),
            showInActivity: { model.showInActivity(problem, meeting: meeting.id) },
            onDismiss: onDismiss
        )
        .inset()
    }

    private func successCard(_ success: ActionSuccess) -> some View {
        let id = meeting.id
        let card: StatusCard
        switch success {
        case .filed(let url):
            card = StatusCard(
                role: .success,
                title: "Filed in Obsidian",
                actions: [StatusCard.Action(label: "Reveal", run: { NSWorkspace.shared.activateFileViewerSelecting([url]) })],
                onDismiss: { model.actionSuccesses[id] = nil }
            )
        }
        return card.inset()
    }

    /// With the recording ready, plays from the segment and follows it; without, scrolls to it and tints it.
    private func show(segment id: Int) {
        tab = .transcript
        if canPlay, let start = segmentStarts[id] {
            player.seek(to: start, play: true)
        } else {
            transcriptController.reveal(segmentID: id)
        }
    }

    private func listen(from time: TimeInterval) {
        guard canPlay else { return }
        player.seek(to: time, play: true)
    }

    private func renameSpeaker(_ speaker: String, to name: String) {
        do {
            let result = try model.renameSpeaker(speaker, to: name, in: meeting.id)
            speakerError = nil
            showTranscriptFiles(result.filesError)
        } catch {
            showSpeakerError(error)
        }
    }

    private func changeSpeaker(_ segmentIDs: Set<Int>, to target: SpeakerTarget) {
        let id = meeting.id
        Task {
            do {
                let result = try await model.changeSpeaker(of: segmentIDs, to: target, in: id)
                transcript = result.transcript
                lanes = PlaybackLanes.lanes(for: result.transcript)
                speakerIndices = SpeakerColours.indices(for: result.transcript)
                speakerError = nil
                showTranscriptFiles(result.filesError)
            } catch {
                showSpeakerError(error)
            }
        }
    }

    private func showSpeakerError(_ error: Error) {
        let failure = problem(for: error)
        if speakerError != failure {
            model.activity.record(failure, area: .transcription, meeting: meeting)
        }
        speakerError = failure
    }

    /// A result that reports on the Markdown files sets or clears their card; a failure that never reached them leaves it.
    private func showTranscriptFiles(_ error: TranscriptFilesNotUpdated?) {
        guard let error else {
            transcriptFilesProblem = nil
            return
        }
        let failure = problem(for: error)
        if transcriptFilesProblem != failure {
            model.activity.record(failure, area: .transcription, meeting: meeting)
        }
        transcriptFilesProblem = failure
    }

    private func retryTranscriptFiles() {
        do {
            try model.store.rewriteTranscriptMarkdown(meeting.id, userName: model.resolvedUserName)
            transcriptFilesProblem = nil
        } catch {
            showTranscriptFiles(TranscriptFilesNotUpdated(error))
        }
    }
}
