import Foundation
import Testing
@testable import MuninnCore

@Suite struct ProblemTranslatorTests {
    private let system = SystemInfo(appVersion: "test (1)", osVersion: "26.1")
    private let request = RequestFacts(method: "POST", path: "/api/chat", host: "127.0.0.1")

    private func engineContext(_ engine: EngineKind, stage: ProblemStage = .writingRecap, settings: Settings = .defaults, claudeKeyPresent: Bool = false) -> ProblemContext {
        .engine(engine, settings: settings, stage: stage, claudeKeyPresent: claudeKeyPresent)
    }

    private func translate(_ error: Error, _ context: ProblemContext) -> Problem {
        ProblemTranslator.problem(for: error, in: context, system: system)
    }

    @Test func connectionRefusedOnThisMacWithAKey() {
        let error = LLMError.connection(code: -1004, request: request)
        let problem = translate(error, engineContext(.macbook, claudeKeyPresent: true))
        #expect(problem.title == Problems.thisMacServerNotRunning(api: .ollama, claudeKeyPresent: true, waiting: false).title)
        #expect(problem.actions == [.writeWithClaude, .tryAgain, .engineSettings])
        #expect(problem.details.errorCode == -1004 && problem.details.request?.path == "/api/chat")
        #expect(problem.details.stage == .writingRecap && problem.details.engine == .macbook && problem.details.provider == .ollama && problem.details.model == "qwen3:8b")
        #expect(problem.details.appVersion == "test (1)" && problem.details.osVersion == "26.1")
    }

    @Test func timeoutOnAnOpenAICompatibleThisMacWithoutAKey() {
        var settings = Settings.defaults
        settings.macbook.api = .openAICompatible
        let problem = translate(URLError(.timedOut), engineContext(.macbook, settings: settings))
        #expect(problem.title == Problems.thisMacServerNotRunning(api: .openAICompatible, claudeKeyPresent: false, waiting: false).title)
        #expect(problem.actions == [.tryAgain, .engineSettings])
        #expect(problem.details.errorDomain == NSURLErrorDomain && problem.details.errorCode == -1001)
        #expect(problem.details.provider == .openAICompatible)
    }

    @Test func aBareURLErrorTakesItsRequestFromTheFailingURL() {
        let url = URL(string: "http://studio.local:11434/api/chat?x=1")!
        let error = URLError(.cannotConnectToHost, userInfo: [NSURLErrorFailingURLErrorKey: url])
        let problem = translate(error, engineContext(.studio))
        #expect(problem.details.request == RequestFacts(method: "GET", path: "/api/chat", host: "studio.local"))
    }

    @Test func networkMacUnreachable() {
        let error = LLMError.connection(code: -1004, request: request)
        let problem = translate(error, engineContext(.studio))
        #expect(problem.title == Problems.networkMacUnreachable().title)
        #expect(problem.details.errorDomain == NSURLErrorDomain && problem.details.errorCode == -1004)
    }

    @Test func claudeUnreachable() {
        let problem = translate(LLMError.connection(code: -1009, request: request), engineContext(.claude))
        #expect(problem.title == Problems.claudeUnreachable().title)
        #expect(problem.details.provider == .anthropic)
    }

    @Test(arguments: [ProblemStage.readingCalendar, .searchingPeople, .signingIn, .changingEvent])
    func connectionWithoutAnEngineAtAMicrosoftStage(stage: ProblemStage) {
        let problem = translate(URLError(.notConnectedToInternet), ProblemContext(stage: stage))
        #expect(problem.title == Problems.microsoftUnreachable().title)
    }

    @Test func connectionWhilePreparingTheSpeechModel() {
        let named = translate(URLError(.notConnectedToInternet), ProblemContext(stage: .preparingSpeechModel, model: "parakeet"))
        #expect(named.title == Problems.speechModelUnavailable(model: "parakeet").title)
        #expect(named.explanation == Problems.speechModelUnavailable(model: "parakeet").explanation)
        let unnamed = translate(URLError(.notConnectedToInternet), ProblemContext(stage: .preparingSpeechModel))
        #expect(unnamed.explanation == Problems.speechModelUnavailable(model: "the speech model").explanation)
    }

    @Test func connectionAnywhereElseIsGeneric() {
        let problem = translate(URLError(.notConnectedToInternet), ProblemContext(stage: .filingNote))
        #expect(problem.title == Problems.somethingWentWrong(stage: .filingNote).title)
    }

    @Test func muninnErrorsDontReportBridgedCodes() {
        let error = LLMError.http(status: 429, category: .rateLimited, request: request)
        let problem = translate(error, engineContext(.claude))
        #expect(problem.details.errorDomain == "LLMError" && problem.details.errorCode == nil)
        #expect(problem.details.httpStatus == 429 && problem.details.category == .rateLimited)
        #expect(problem.details.request == request)
    }

    @Test func modelNotFoundOnTheNetworkMac() {
        let error = LLMError.http(status: 404, category: .modelNotFound, request: request)
        let problem = translate(error, engineContext(.studio))
        #expect(problem.title == Problems.modelNotInstalled(model: "gpt-oss:20b", engine: .studio, api: .ollama).title)
        #expect(problem.explanation == Problems.modelNotInstalled(model: "gpt-oss:20b", engine: .studio, api: .ollama).explanation)
        #expect(problem.actions == [.tryAgain])
    }

    @Test func aKeyPastedAsTheModelNameNeverReachesTheText() {
        var settings = Settings.defaults
        settings.macbook.model = "sk-ant-api03-abcdefghijklmnop"
        let error = LLMError.http(status: 404, category: .modelNotFound, request: request)
        let problem = translate(error, engineContext(.macbook, settings: settings))
        #expect(problem.title.contains(Redaction.marker) && problem.explanation.contains(Redaction.marker))
        #expect(!problem.title.contains("sk-ant-api03") && !problem.explanation.contains("sk-ant-api03"))
        #expect(!problem.details.text(includeHost: true).contains("sk-ant-api03"))
    }

    @Test func redactedProblemsCoverTitleExplanationAndDetails() {
        let problem = Problems.modelNotInstalled(model: "sk-ant-api03-abcdefghijklmnop", engine: .macbook, api: .ollama, details: ProblemDetails(model: "sk-ant-api03-abcdefghijklmnop"))
        let safe = problem.redacted()
        #expect(!safe.title.contains("sk-ant-api03") && !safe.explanation.contains("sk-ant-api03") && safe.details.model == Redaction.marker)
        #expect(safe.actions == problem.actions && safe.severity == problem.severity)
    }

    @Test(arguments: [401, 403]) func claudeRejectsTheKey(status: Int) {
        let error = LLMError.http(status: status, category: .unauthorized, request: request)
        let problem = translate(error, engineContext(.claude))
        #expect(problem.title == Problems.claudeKeyRejected().title)
        #expect(problem.actions == [.changeKey, .tryAgain])
    }

    @Test(arguments: [ProviderErrorCategory.rateLimited, .overloaded]) func claudeIsBusy(category: ProviderErrorCategory) {
        let error = LLMError.http(status: 529, category: category, request: request)
        let problem = translate(error, engineContext(.claude))
        #expect(problem.title == Problems.claudeBusy().title)
        #expect(problem.actions == [.tryAgain, .writeOnThisMac])
    }

    @Test func rateLimitingOnAnotherEngineIsGeneric() {
        let error = LLMError.http(status: 429, category: .rateLimited, request: request)
        #expect(translate(error, engineContext(.studio)).title == Problems.somethingWentWrong(stage: .writingRecap).title)
    }

    @Test func contextTooLongNamesTheModel() {
        let error = LLMError.http(status: 400, category: .contextTooLong, request: request)
        #expect(translate(error, engineContext(.macbook)).title == Problems.transcriptTooLong(model: "qwen3:8b").title)
    }

    @Test func incompleteRepliesAtTheRecapStage() {
        let errors: [Error] = [LLMError.truncated, LLMError.emptyResponse, LLMError.decoding, SummaryParseError.notJSON, SummaryParseError.schemaMismatch]
        for error in errors {
            for stage in [ProblemStage.writingRecap, .cleaningUp] {
                let problem = translate(error, engineContext(.studio, stage: stage))
                #expect(problem.title == Problems.recapIncomplete(engine: .studio).title)
                #expect(problem.actions == [.tryAgain, .writeWithAnotherEngine])
            }
        }
    }

    @Test func incompleteRepliesElsewhereAreGeneric() {
        let problem = translate(LLMError.truncated, ProblemContext(stage: .identifyingSpeakers))
        #expect(problem.title == Problems.somethingWentWrong(stage: .identifyingSpeakers).title)
    }

    @Test func summaryParseErrorsNameTheirType() {
        let problem = translate(SummaryParseError.notJSON, engineContext(.macbook))
        #expect(problem.details.errorDomain == "SummaryParseError" && problem.details.errorCode == nil)
    }

    @Test func promptTruncatedIsTooLong() {
        let problem = translate(LLMError.promptTruncated(model: "qwen3:8b", contextTokens: 32768), engineContext(.macbook))
        #expect(problem.title == Problems.transcriptTooLong(model: "qwen3:8b").title)
    }

    @Test func refusalNamesTheEngine() {
        let problem = translate(LLMError.refused(nil), engineContext(.claude))
        #expect(problem.title == Problems.recapRefused(engine: .claude).title)
    }

    @Test func expiredSignIn() {
        let context = ProblemContext(stage: .readingCalendar, accountName: "Work")
        let errors: [Error] = [GraphError.auth("invalid_grant"), GraphError.notSignedIn, GraphError.http(status: 401, code: nil, request: request)]
        for error in errors {
            let problem = translate(error, context)
            #expect(problem.title == Problems.signInExpired(account: "Work").title)
            #expect(problem.actions == [.signInAgain])
            #expect(problem.details.account == "Work")
        }
    }

    @Test func expiredSignInWithoutAnAccountName() {
        let problem = translate(GraphError.notSignedIn, ProblemContext(stage: .readingCalendar))
        #expect(problem.title == Problems.signInExpired(account: "your Microsoft account").title)
    }

    @Test func signInThatFails() {
        let problem = translate(GraphError.auth("authorization_declined"), ProblemContext(stage: .signingIn, accountName: "Work"))
        #expect(problem.title == Problems.signInFailed(account: "Work").title)
        #expect(problem.details.provider == .microsoftSignIn)
    }

    @Test func graphErrorDetails() {
        let graphRequest = RequestFacts(method: "GET", path: "/v1.0/me/calendarView", host: "graph.microsoft.com")
        let error = GraphError.http(status: 500, code: "ErrorInternalServerError", request: graphRequest)
        let problem = translate(error, ProblemContext(stage: .readingCalendar, accountName: "Work"))
        #expect(problem.title == Problems.calendarUnreadable(account: "Work").title)
        #expect(problem.details.httpStatus == 500 && problem.details.graphCode == "ErrorInternalServerError")
        #expect(problem.details.provider == .microsoftGraph && problem.details.request == graphRequest)
        #expect(problem.details.errorDomain == "GraphError" && problem.details.errorCode == nil)
    }

    @Test(arguments: [ProblemStage.readingCalendar, .changingEvent]) func graphErrorWhileReadingTheCalendar(stage: ProblemStage) {
        let error = GraphError.http(status: 503, code: nil, request: request)
        let problem = translate(error, ProblemContext(stage: stage, accountName: "Work"))
        #expect(problem.title == Problems.calendarUnreadable(account: "Work").title)
    }

    @Test func graphErrorAtAnotherStageIsGeneric() {
        let error = GraphError.http(status: 503, code: nil, request: request)
        #expect(translate(error, ProblemContext(stage: .searchingPeople)).title == Problems.somethingWentWrong(stage: .searchingPeople).title)
        #expect(translate(GraphError.decoding, ProblemContext(stage: .searchingPeople)).title == Problems.somethingWentWrong(stage: .searchingPeople).title)
    }

    @Test func microsoftUnreachableWhileSearchingPeople() {
        let error = GraphError.connection(code: -1009, request: request)
        let problem = translate(error, ProblemContext(stage: .searchingPeople))
        #expect(problem.title == Problems.microsoftUnreachable().title)
        #expect(problem.details.errorDomain == NSURLErrorDomain && problem.details.errorCode == -1009)
    }

    @Test func engineClientErrors() {
        let context = ProblemContext(stage: .writingRecap)
        let studio = translate(EngineClientError.invalidBaseURL(.studio), context)
        #expect(studio.title == Problems.networkMacNotSetUp().title)
        #expect(studio.details.errorDomain == "EngineClientError" && studio.details.errorCode == nil)
        #expect(translate(EngineClientError.invalidBaseURL(.macbook), context).title == Problems.thisMacAddressInvalid().title)
        #expect(translate(EngineClientError.missingClaudeKey, context).title == Problems.claudeKeyMissing().title)
    }

    @Test func diskWriteFailures() {
        let cocoa = CocoaError(.fileWriteOutOfSpace, userInfo: [NSFilePathErrorKey: "/x/summary.json"])
        let context = ProblemContext(stage: .savingEdits, subject: "the recap")
        let first = translate(cocoa, context)
        #expect(first.title == Problems.couldNotSave(what: "the recap").title)
        #expect(first.details.path == "/x/summary.json")
        let second = translate(POSIXError(.ENOSPC), context)
        #expect(second.title == Problems.couldNotSave(what: "the recap").title)
        #expect(second.details.errorDomain == NSPOSIXErrorDomain && second.details.errorCode == Int(ENOSPC))
    }

    @Test func isDiskWriteFailureCoversFileWriteAndDiskErrorsOnly() {
        #expect(ProblemTranslator.isDiskWriteFailure(CocoaError(.fileWriteOutOfSpace)))
        #expect(ProblemTranslator.isDiskWriteFailure(CocoaError(.fileWriteNoPermission)))
        #expect(ProblemTranslator.isDiskWriteFailure(POSIXError(.EDQUOT)))
        #expect(ProblemTranslator.isDiskWriteFailure(POSIXError(.EROFS)))
        #expect(!ProblemTranslator.isDiskWriteFailure(CocoaError(.fileNoSuchFile)))
        #expect(!ProblemTranslator.isDiskWriteFailure(POSIXError(.ENOENT)))
        #expect(!ProblemTranslator.isDiskWriteFailure(URLError(.notConnectedToInternet)))
    }

    @Test func diskWriteFailureTakesItsPathFromTheURLKeyAndDefaultsTheSubject() {
        let error = CocoaError(.fileWriteNoPermission, userInfo: [NSURLErrorKey: URL(fileURLWithPath: "/x/meeting.json")])
        let problem = translate(error, ProblemContext(stage: .savingEdits))
        #expect(problem.title == Problems.couldNotSave(what: "the meeting").title)
        #expect(problem.details.path == "/x/meeting.json")
    }

    @Test func aDiskFailureWhileDeletingSaysDeleting() {
        let error = CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: "/x/m"])
        let named = translate(error, ProblemContext(stage: .deletingMeeting, subject: "the folder"))
        #expect(named.title == Problems.couldNotDelete(what: "the folder").title)
        #expect(named.details.path == "/x/m")
        #expect(translate(error, ProblemContext(stage: .deletingMeeting)).title == Problems.couldNotDelete(what: "the meeting").title)
    }

    @Test func aDiskFailureWhileTrashingSaysMovingToTheTrash() {
        let error = NSError(domain: NSCocoaErrorDomain, code: 513, userInfo: [NSFilePathErrorKey: "/x/m"])
        let named = translate(error, ProblemContext(stage: .trashingMeeting, subject: "the folder"))
        #expect(named.title == Problems.couldNotMoveToTrash(what: "the folder").title)
        #expect(named.details.path == "/x/m")
        #expect(translate(error, ProblemContext(stage: .trashingMeeting)).title == Problems.couldNotMoveToTrash(what: "the meeting").title)
    }

    @Test func otherCocoaErrorsAreGeneric() {
        let problem = translate(CocoaError(.fileNoSuchFile), ProblemContext(stage: .loadingMeetings))
        #expect(problem.title == Problems.somethingWentWrong(stage: .loadingMeetings).title)
    }

    @Test func anythingElseNamesTheStage() {
        struct Boom: Error {}
        let problem = translate(Boom(), ProblemContext(stage: .identifyingSpeakers))
        #expect(problem.title == Problems.somethingWentWrong(stage: .identifyingSpeakers).title)
        #expect(problem.actions == [.tryAgain])
        #expect(problem.details.errorDomain?.contains("Boom") == true)
    }

    @Test func contextFieldsFillTheDetails() {
        let context = ProblemContext(stage: .writingRecap, engine: .studio, endpointAPI: .openAICompatible, model: "m", accountName: "Work", elapsed: 12.5)
        let problem = translate(NSError(domain: "Test", code: 7), context)
        #expect(problem.details.errorDomain == "Test" && problem.details.errorCode == 7)
        #expect(problem.details.engine == .studio && problem.details.provider == .openAICompatible && problem.details.model == "m")
        #expect(problem.details.account == "Work" && problem.details.elapsedSeconds == 12.5)
    }

    private struct Convertible: ProblemConvertible {
        func problem(in context: ProblemContext) -> Problem {
            Problems.hotkeyInUse(.flag, keys: "⌃⌥⌘F")
        }
    }

    @Test func convertibleErrorsSpeakForThemselves() {
        let problem = translate(Convertible(), ProblemContext(stage: .savingSettings))
        #expect(problem.title == Problems.hotkeyInUse(.flag, keys: "⌃⌥⌘F").title)
        #expect(problem.details.stage == .savingSettings)
        #expect(problem.details.appVersion == "test (1)" && problem.details.osVersion == "26.1")
    }

    private struct Coded: ProblemConvertible {
        var code: Int?

        func problem(in context: ProblemContext) -> Problem {
            Problems.keychainUnreadable(details: ProblemDetails(errorDomain: "Own", errorCode: code))
        }
    }

    @Test func aConvertibleErrorKeepsItsOwnDomainAndCodeNilIncluded() {
        let none = translate(Coded(code: nil), ProblemContext(stage: .savingSettings))
        #expect(none.details.errorDomain == "Own" && none.details.errorCode == nil)
        let set = translate(Coded(code: 5), ProblemContext(stage: .savingSettings))
        #expect(set.details.errorDomain == "Own" && set.details.errorCode == 5)
    }

    @Test func fieldsARuleAlreadySetSurvive() {
        let problem = translate(GraphError.notSignedIn, ProblemContext(stage: .readingCalendar, accountName: "Other"))
        #expect(problem.details.account == "Other")
        let named = translate(GraphError.notSignedIn, ProblemContext(stage: .readingCalendar))
        #expect(named.details.account == "your Microsoft account")
    }

    @Test func detailsAreRedacted() {
        let key = "sk-ant-" + String(repeating: "a", count: 20)
        let problem = translate(NSError(domain: key, code: 1), ProblemContext(stage: .writingRecap))
        #expect(problem.details.errorDomain?.contains(key) == false)
    }

    @Test func translatedProblemsNeverCarryErrorText() throws {
        let error = NSError(domain: "Test", code: 7, userInfo: [NSLocalizedDescriptionKey: SEED, NSLocalizedFailureReasonErrorKey: SEED])
        let problem = translate(error, ProblemContext(stage: .writingRecap))
        let encoded = String(decoding: try JSONEncoder().encode(problem), as: UTF8.self)
        #expect(!encoded.contains("Henderson"))
    }

    @Test func refusedSpeakerChangeSaysWhy() {
        let refused = SpeakerChangeRefused(reason: "Wait until Muninn has finished this meeting")
        let context = ProblemContext(stage: .savingEdits)
        let problem = translate(refused, context)
        #expect(problem.severity == .warning)
        #expect(problem.title == refused.problem(in: context).title)
        #expect(problem.explanation == refused.problem(in: context).explanation)
        #expect(problem.explanation.contains(refused.reason))
        #expect(problem.actions.isEmpty)
    }

    @Test func transcriptFilesProblemOffersTryAgain() {
        let error = TranscriptFilesNotUpdated(CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: "/tmp/m/transcript.md"]))
        let problem = translate(error, ProblemContext(stage: .savingEdits))
        #expect(problem.severity == .problem)
        #expect(problem.title == Problems.transcriptFilesNotUpdated().title)
        #expect(problem.explanation == Problems.transcriptFilesNotUpdated().explanation)
        #expect(problem.actions == [.tryAgain])
        #expect(problem.details.errorDomain == NSCocoaErrorDomain && problem.details.errorCode == CocoaError.fileWriteNoPermission.rawValue)
        #expect(problem.details.path == "/tmp/m/transcript.md")
    }

    @Test func transcriptFilesProblemTakesThePathFromTheURLKey() {
        let error = TranscriptFilesNotUpdated(CocoaError(.fileWriteNoPermission, userInfo: [NSURLErrorKey: URL(fileURLWithPath: "/tmp/m/transcript.clean.md")]))
        #expect(error.details.path == "/tmp/m/transcript.clean.md")
    }
}
