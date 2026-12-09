import Carbon.HIToolbox
import Foundation
import Testing
import MuninnCore
@testable import MuninnSystem

@Test func hotkeyParserControlOptionCommandF() throws {
    let parsed = try #require(HotkeyParser.carbon(Hotkey(key: "F", modifiers: ["control", "option", "command"])))
    #expect(parsed.keyCode == 3)
    #expect(parsed.modifiers == UInt32(controlKey | optionKey | cmdKey))
}

@Test func hotkeyParserRejectsUnknownInput() {
    #expect(HotkeyParser.carbon(Hotkey(key: "?", modifiers: ["command"])) == nil)
    #expect(HotkeyParser.carbon(Hotkey(key: "F", modifiers: ["hyper"])) == nil)
}

@Test func hotkeyParserRequiresControlOptionOrCommand() throws {
    #expect(HotkeyParser.carbon(Hotkey(key: "F", modifiers: [])) == nil)
    #expect(HotkeyParser.carbon(Hotkey(key: "F", modifiers: ["shift"])) == nil)
    let parsed = try #require(HotkeyParser.carbon(Hotkey(key: "F", modifiers: ["shift", "command"])))
    #expect(parsed.modifiers == UInt32(shiftKey | cmdKey))
}

@Test func memoryPressureMapsRawValues() {
    #expect(SystemMemoryPressure.level(fromRaw: 1) == .normal)
    #expect(SystemMemoryPressure.level(fromRaw: 2) == .warning)
    #expect(SystemMemoryPressure.level(fromRaw: 4) == .critical)
    #expect(SystemMemoryPressure.level(fromRaw: 0) == nil)
    #expect(SystemMemoryPressure.level(fromRaw: 3) == nil)
    #expect(SystemMemoryPressure.level(fromRaw: 8) == nil)
}

@Test func memoryPressureReadsValidLevel() throws {
    if SystemMemoryPressure.read() == nil {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        _ = sysctlbyname("kern.memorystatus_vm_pressure_level", &value, &size, nil, 0)
        if errno == EPERM || errno == EACCES {
            withKnownIssue("Reading kern.memorystatus_vm_pressure_level is denied in this environment (agent sandbox, errno \(errno))") {
                _ = try #require(SystemMemoryPressure.read())
            }
            return
        }
    }
    _ = try #require(SystemMemoryPressure.read())
    #expect([MemoryPressureLevel.normal, .warning, .critical].contains(SystemMemoryPressure.current()))
}

@Test func keychainRoundTrip() throws {
    let secrets = KeychainSecrets(service: "com.michaelrigart.muninn.tests")
    let key = "round-trip-\(UUID().uuidString)"
    defer { try? secrets.delete(key) }
    do {
        #expect(try secrets.get(key) == nil)
        #expect(try !secrets.contains(key))
        try secrets.set("first", for: key)
        #expect(try secrets.contains(key))
        #expect(try secrets.get(key) == "first")
        try secrets.set("second", for: key)
        #expect(try secrets.get(key) == "second")

        let tokens = KeychainTokenStore(secrets: secrets)
        let account = "acct-\(UUID().uuidString)"
        defer { try? tokens.delete(account: account) }
        let set = TokenSet(accessToken: "a", refreshToken: "r", expiresAt: Date(timeIntervalSince1970: 1_800_000_000.25))
        try tokens.save(set, account: account)
        #expect(try tokens.load(account: account) == set)

        try secrets.set(#"{"accessToken":"a","refreshToken":"r","expiresAt":"2027-01-15T08:00:00Z"}"#, for: "graph.\(account)")
        #expect(try tokens.load(account: account)?.expiresAt == Date(timeIntervalSince1970: 1_800_000_000))

        try tokens.delete(account: account)
        #expect(try tokens.load(account: account) == nil)

        try secrets.delete(key)
        #expect(try secrets.get(key) == nil)
        #expect(try !secrets.contains(key))
    } catch KeychainError.status(let status)
        where status == errSecInteractionNotAllowed || status == errSecNotAvailable
            || status == errSecAuthFailed || status == errSecMissingEntitlement
    {
        withKnownIssue("Keychain access is unavailable in this environment (OSStatus \(status))") {
            throw KeychainError.status(status)
        }
    }
}

// MARK: - Probe

private struct StubSecrets: SecretsReading {
    var result: Result<String?, Error>

    func get(_ key: String) throws -> String? {
        #expect(key == "claude.apiKey")
        return try result.get()
    }
}

private final class ResponseGate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var held: [() -> Void] = []

    func whenOpen(_ run: @escaping () -> Void) {
        lock.lock()
        if isOpen {
            lock.unlock()
            run()
        } else {
            held.append(run)
            lock.unlock()
        }
    }

    func open() {
        lock.lock()
        isOpen = true
        let released = held
        held = []
        lock.unlock()
        released.forEach { $0() }
    }
}

private final class StubProtocol: URLProtocol, @unchecked Sendable {
    enum Reply {
        case status(Int)
        case failure(URLError.Code)
        case heldFailure(URLError.Code, ResponseGate)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var replies: [String: Reply] = [:]
    nonisolated(unsafe) private static var requested: [String: [String]] = [:]

    static func register(host: String, reply: Reply) {
        lock.lock()
        defer { lock.unlock() }
        replies[host] = reply
        requested[host] = []
    }

    static func paths(host: String) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return requested[host] ?? []
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let host = request.url?.host ?? ""
        Self.lock.lock()
        Self.requested[host, default: []].append("\(request.httpMethod ?? "")  \(request.url?.path ?? "")")
        let reply = Self.replies[host]
        Self.lock.unlock()
        switch reply {
        case .status(let code):
            let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data())
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .heldFailure(let code, let gate):
            gate.whenOpen { [self] in
                client?.urlProtocol(self, didFailWithError: URLError(code))
            }
        case nil:
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
        }
    }

    override func stopLoading() {}
}

private final class StubActivity: ActivityRecording, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [ActivityEntry] = []

    var entries: [ActivityEntry] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func record(_ entry: ActivityEntry) {
        lock.lock()
        defer { lock.unlock() }
        recorded.append(entry)
    }
}

private func probe(secrets: Result<String?, Error> = .success(nil), activity: ActivityRecording = NoActivity()) -> LiveEnvironmentProbe {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubProtocol.self]
    return LiveEnvironmentProbe(secrets: StubSecrets(result: secrets), activity: activity, session: URLSession(configuration: configuration))
}

private func settings(api: EndpointAPI, base: String) -> Settings {
    var settings = Settings.defaults
    settings.studio = EngineEndpoint(api: api, baseURL: base, model: "m", keepAlive: "0")
    return settings
}

@Test(arguments: ["", "  \n"])
func probeUnreachableForEmptyBaseURL(base: String) async {
    StubProtocol.register(host: "", reply: .status(200))
    let environment = await probe().environment(settings: settings(api: .ollama, base: base))
    #expect(!environment.studioConfigured)
    #expect(!environment.studioReachable)
    #expect(StubProtocol.paths(host: "").isEmpty)
}

@Test func defaultSettingsLeaveTheNetworkMacUnconfigured() async {
    let environment = await probe().environment(settings: .defaults)
    #expect(!environment.studioConfigured)
    #expect(!environment.studioReachable)
}

@Test(arguments: [(200, true), (204, true), (404, false), (500, false)])
func probeReachabilityFollowsStatus(status: Int, reachable: Bool) async {
    let host = "status-\(status).studio.test"
    StubProtocol.register(host: host, reply: .status(status))
    let environment = await probe().environment(settings: settings(api: .ollama, base: "http://\(host):11434"))
    #expect(environment.studioConfigured)
    #expect(environment.studioReachable == reachable)
}

@Test(arguments: [(EndpointAPI.ollama, "/api/tags"), (.openAICompatible, "/v1/models")])
func probeRequestsPathPerAPI(api: EndpointAPI, path: String) async {
    let host = "path-\(api.rawValue.lowercased()).studio.test"
    StubProtocol.register(host: host, reply: .status(200))
    _ = await probe().environment(settings: settings(api: api, base: "http://\(host)"))
    #expect(StubProtocol.paths(host: host) == ["GET  \(path)"])
}

@Test func probeUnreachableOnTransportError() async {
    let host = "failing.studio.test"
    StubProtocol.register(host: host, reply: .failure(.timedOut))
    let environment = await probe().environment(settings: settings(api: .ollama, base: "http://\(host)"))
    #expect(environment.studioConfigured)
    #expect(!environment.studioReachable)
}

@Test func defaultProbeSessionHasTwoSecondDeadlines() {
    let configuration = LiveEnvironmentProbe.makeSession().configuration
    #expect(configuration.timeoutIntervalForRequest == 2)
    #expect(configuration.timeoutIntervalForResource == 2)
}

private struct StubFailure: Error {}

@Test(arguments: [
    (Result<String?, Error>.success("sk-ant-test"), true),
    (.success(""), false),
    (.success(nil), false),
    (.failure(KeychainError.status(errSecInteractionNotAllowed)), false),
    (.failure(StubFailure()), false),
])
func probeClaudeKeyPresence(secrets: Result<String?, Error>, present: Bool) async {
    let environment = await probe(secrets: secrets).environment(settings: settings(api: .ollama, base: ""))
    #expect(environment.claudeKeyPresent == present)
}

@Test func probeReportsThisMacDown() async {
    let host = "down.thismac.test"
    StubProtocol.register(host: host, reply: .failure(.cannotConnectToHost))
    var settings = Settings.defaults
    settings.macbook = EngineEndpoint(api: .ollama, baseURL: "http://\(host):11434", model: "m", keepAlive: "0")
    let environment = await probe().environment(settings: settings)
    #expect(!environment.thisMacReachable)
    #expect(StubProtocol.paths(host: host) == ["GET  /api/tags"])
}

@Test func probeReportsThisMacUp() async {
    let host = "up.thismac.test"
    StubProtocol.register(host: host, reply: .status(200))
    var settings = Settings.defaults
    settings.macbook = EngineEndpoint(api: .openAICompatible, baseURL: "http://\(host):1234", model: "m", keepAlive: "0")
    let environment = await probe().environment(settings: settings)
    #expect(environment.thisMacReachable)
    #expect(StubProtocol.paths(host: host) == ["GET  /v1/models"])
}

@Test func probeTreatsAnUnparseableThisMacAddressAsReachableAndUntracked() async {
    var settings = Settings.defaults
    settings.macbook = EngineEndpoint(api: .ollama, baseURL: "not an address", model: "m", keepAlive: "0")
    let activity = StubActivity()
    let probe = probe(activity: activity)
    let environment = await probe.environment(settings: settings)
    #expect(environment.thisMacReachable)
    _ = await probe.environment(settings: settings)
    #expect(activity.entries.isEmpty)
}

@Test func probeDoesNotTrackThisMacWhenClaudeIsTheDefaultEngine() async {
    let host = "claude-default.thismac.test"
    StubProtocol.register(host: host, reply: .failure(.cannotConnectToHost))
    var settings = Settings.defaults
    settings.defaultEngine = .claude
    settings.macbook = EngineEndpoint(api: .ollama, baseURL: "http://\(host):11434", model: "m", keepAlive: "0")
    let activity = StubActivity()
    let environment = await probe(activity: activity).environment(settings: settings)
    #expect(!environment.thisMacReachable)
    #expect(activity.entries.isEmpty)
}

@Test func anOlderOverlappingProbeNeverRecordsAfterANewerOne() async throws {
    let host = "overlap.thismac.test"
    let gate = ResponseGate()
    StubProtocol.register(host: host, reply: .heldFailure(.cannotConnectToHost, gate))
    var settings = Settings.defaults
    settings.macbook = EngineEndpoint(api: .ollama, baseURL: "http://\(host):11434", model: "m", keepAlive: "0")
    let activity = StubActivity()
    let probe = probe(activity: activity)

    let older = Task { await probe.environment(settings: settings) }
    while StubProtocol.paths(host: host).isEmpty { try await Task.sleep(for: .milliseconds(5)) }
    StubProtocol.register(host: host, reply: .status(200))
    let newer = await probe.environment(settings: settings)
    gate.open()
    let olderResult = await older.value

    #expect(newer.thisMacReachable)
    #expect(!olderResult.thisMacReachable)
    #expect(activity.entries.isEmpty)
}

@Test func keychainReadFailureIsUnreadableNotMissing() async {
    let environment = await probe(secrets: .failure(KeychainError.status(-25308))).environment(settings: settings(api: .ollama, base: ""))
    #expect(environment.claudeKeyUnreadable)
    #expect(!environment.claudeKeyPresent)
}

@Test(arguments: [Result<String?, Error>.success(nil), .success(""), .success("sk-ant-test")])
func aReadableKeyIsNeverUnreadable(secrets: Result<String?, Error>) async {
    let environment = await probe(secrets: secrets).environment(settings: settings(api: .ollama, base: ""))
    #expect(!environment.claudeKeyUnreadable)
}

@Test func probeRecordsTransitionsOnce() async {
    let host = "transitions.thismac.test"
    StubProtocol.register(host: host, reply: .failure(.cannotConnectToHost))
    var settings = Settings.defaults
    settings.macbook = EngineEndpoint(api: .ollama, baseURL: "http://\(host):11434", model: "m", keepAlive: "0")
    let activity = StubActivity()
    let probe = probe(secrets: .failure(KeychainError.status(-25308)), activity: activity)

    _ = await probe.environment(settings: settings)
    _ = await probe.environment(settings: settings)
    #expect(activity.entries.map(\.message) == [Problems.thisMacServerNotRunning(api: .ollama, claudeKeyPresent: false, waiting: true).title, Problems.keychainUnreadable().title])
    #expect(activity.entries.allSatisfy { $0.level == .warning && $0.area == .engines })

    StubProtocol.register(host: host, reply: .status(200))
    _ = await probe.environment(settings: settings)
    #expect(activity.entries.map(\.message).suffix(1) == ["Ollama on This Mac is answering again"])
    #expect(activity.entries.count == 3)
}

@Test func probeRecordsTheNetworkMacOnlyWhenConfigured() async {
    let host = "down.networkmac.test"
    StubProtocol.register(host: host, reply: .failure(.timedOut))
    let activity = StubActivity()
    let probe = probe(activity: activity)
    _ = await probe.environment(settings: settings(api: .ollama, base: ""))
    #expect(!activity.entries.contains { $0.message.contains("Network Mac") })
    _ = await probe.environment(settings: settings(api: .ollama, base: "http://\(host)"))
    #expect(activity.entries.contains { $0.message == "The Network Mac isn't answering" })
}

@Test func keychainErrorBecomesAnUnreadableKey() {
    let problem = ProblemTranslator.problem(for: KeychainError.status(-25308), in: ProblemContext(stage: .writingRecap))
    #expect(problem.title == Problems.keychainUnreadable().title && problem.details.errorCode == -25308)
    #expect(problem.details.errorDomain == "Keychain")
}

@Test func invalidKeychainDataBecomesAnUnreadableKeyWithoutACode() {
    let problem = ProblemTranslator.problem(for: KeychainError.invalidData, in: ProblemContext(stage: .writingRecap))
    #expect(problem.title == Problems.keychainUnreadable().title)
    #expect(problem.details.errorDomain == "Keychain" && problem.details.errorCode == nil)
}

@Test func aKeychainErrorWhileSavingSettingsIsUnwritable() {
    let problem = ProblemTranslator.problem(for: KeychainError.status(-25308), in: ProblemContext(stage: .savingSettings))
    #expect(problem.title == Problems.keychainUnwritable().title)
    #expect(problem.details.errorDomain == "Keychain" && problem.details.errorCode == -25308)
}

@Test func aKeychainErrorWhileUsingAnAccountOffersSigningInAgain() {
    let problem = ProblemTranslator.problem(for: KeychainError.status(-25308), in: ProblemContext(stage: .readingCalendar, accountName: "Work"))
    #expect(problem.title == Problems.signInUnreadable(account: "Work").title)
    #expect(problem.actions == [.signInAgain])
    #expect(problem.details.account == "Work")
    #expect(problem.details.errorDomain == "Keychain" && problem.details.errorCode == -25308)
}

@Test func aKeychainErrorWhileUsingAnAccountWithoutANameFallsBack() {
    let problem = ProblemTranslator.problem(for: KeychainError.invalidData, in: ProblemContext(stage: .signingIn))
    #expect(problem.title == Problems.signInUnreadable(account: "your Microsoft account").title)
}

@Test func aKeychainErrorElsewhereKeepsTheEngineSettingsAction() {
    let problem = ProblemTranslator.problem(for: KeychainError.status(-25308), in: ProblemContext(stage: .writingRecap))
    #expect(problem.actions == [.engineSettings])
}

@Test func engineClientsBuildEndpointClientsFromSettings() throws {
    var settings = Settings.defaults
    settings.studio = EngineEndpoint(api: .openAICompatible, baseURL: "http://studio.local:1234", model: "m", keepAlive: "0")
    #expect(try EngineClients.endpointClient(settings.macbook, engine: .macbook) is OllamaClient)
    #expect(try EngineClients.endpointClient(settings.studio, engine: .studio) is OpenAICompatibleClient)
}

@Test func engineClientsCapTheContextPerEngine() throws {
    var settings = Settings.defaults
    settings.studio = EngineEndpoint(api: .ollama, baseURL: "http://studio.local:11434", model: "m", keepAlive: "10m")
    let macbook = try #require(try EngineClients.endpointClient(settings.macbook, engine: .macbook) as? OllamaClient)
    let studio = try #require(try EngineClients.endpointClient(settings.studio, engine: .studio) as? OllamaClient)
    #expect(macbook.contextTokens == 32768)
    #expect(studio.contextTokens == 65536)
}

@Test func engineClientsRejectInvalidBaseURL() {
    let blank = Settings.defaults.studio
    #expect(throws: EngineClientError.invalidBaseURL(.studio)) {
        try EngineClients.endpointClient(blank, engine: .studio)
    }
}

@Test(arguments: [
    (kVK_ANSI_R, "R"),
    (kVK_ANSI_7, "7"),
    (kVK_F5, "F5"),
])
func hotkeyParserNamesTheKeyForItsCode(code: Int, name: String) {
    #expect(HotkeyParser.key(forKeyCode: code) == name)
    #expect(HotkeyParser.carbon(Hotkey(key: name, modifiers: ["command"]))?.keyCode == UInt32(code))
}

@Test func hotkeyParserHasNoNameForKeysItDoesNotRegister() {
    #expect(HotkeyParser.key(forKeyCode: kVK_Return) == nil)
}

@MainActor
private func keyboardLayout(_ id: String) -> TISInputSource? {
    let list = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
    return list.first { source in
        guard let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return false }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String == id
    }
}

@MainActor @Test func hotkeyLabelFollowsTheFrenchLayoutForLetters() throws {
    let french = try #require(keyboardLayout("com.apple.keylayout.French"))
    #expect(HotkeyLabel.key(Hotkey(key: "Q", modifiers: ["command"]), layout: french) == "A")
}

@MainActor @Test func hotkeyLabelKeepsDigitAndFunctionKeyNamesOnTheFrenchLayout() throws {
    let french = try #require(keyboardLayout("com.apple.keylayout.French"))
    #expect(HotkeyLabel.key(Hotkey(key: "F5", modifiers: ["command"]), layout: french) == "F5")
    #expect(HotkeyLabel.key(Hotkey(key: "7", modifiers: ["command"]), layout: french) == "7")
}

@MainActor @Test func hotkeyLabelOnTheUSLayoutIsTheStoredLetter() throws {
    let us = try #require(keyboardLayout("com.apple.keylayout.US"))
    #expect(HotkeyLabel.key(Hotkey(key: "Q", modifiers: ["command"]), layout: us) == "Q")
}

@MainActor @Test func aRecorderTakesALetterOnAPunctuationPositionOfTheLayout() throws {
    let french = try #require(keyboardLayout("com.apple.keylayout.French"))
    #expect(HotkeyLabel.recordableKey(forKeyCode: kVK_ANSI_Semicolon, layout: french) == "Semicolon")
    #expect(HotkeyLabel.key(Hotkey(key: "Semicolon", modifiers: ["command"]), layout: french) == "M")
}

@MainActor @Test func aRecorderRefusesPunctuationOnTheUSLayout() throws {
    let us = try #require(keyboardLayout("com.apple.keylayout.US"))
    #expect(HotkeyLabel.recordableKey(forKeyCode: kVK_ANSI_Semicolon, layout: us) == nil)
}

@MainActor @Test(arguments: ["com.apple.keylayout.US", "com.apple.keylayout.French"])
func aRecorderTakesLettersAndFunctionKeysOnEveryLayout(id: String) throws {
    let layout = try #require(keyboardLayout(id))
    #expect(HotkeyLabel.recordableKey(forKeyCode: kVK_ANSI_R, layout: layout) == "R")
    #expect(HotkeyLabel.recordableKey(forKeyCode: kVK_F5, layout: layout) == "F5")
    #expect(HotkeyLabel.recordableKey(forKeyCode: kVK_Return, layout: layout) == nil)
}

@MainActor @Test func aRecorderRefusesALetterPositionThatTypesPunctuationOnTheLayout() throws {
    let french = try #require(keyboardLayout("com.apple.keylayout.French"))
    #expect(HotkeyLabel.recordableKey(forKeyCode: kVK_ANSI_M, layout: french) == nil)
    #expect(HotkeyLabel.recordableKey(forKeyCode: kVK_ANSI_Q, layout: french) == "Q")
}

@MainActor @Test func aRecorderTakesTheMLetterPositionOnTheUSLayout() throws {
    let us = try #require(keyboardLayout("com.apple.keylayout.US"))
    #expect(HotkeyLabel.recordableKey(forKeyCode: kVK_ANSI_M, layout: us) == "M")
}

@MainActor @Test func hotkeyLabelFollowsQWERTYWhenCommandIsHeldOnDvorakQwertyCommand() throws {
    let layout = try #require(keyboardLayout("com.apple.keylayout.DVORAK-QWERTYCMD"))
    #expect(HotkeyLabel.key(Hotkey(key: "R", modifiers: ["control", "option", "command"]), layout: layout) == "R")
    #expect(HotkeyLabel.key(Hotkey(key: "R", modifiers: ["control", "option", "shift"]), layout: layout) == "P")
}

@MainActor @Test func aRecorderJudgesAKeyByWhatItTypesWithTheModifiersHeld() throws {
    let layout = try #require(keyboardLayout("com.apple.keylayout.DVORAK-QWERTYCMD"))
    #expect(HotkeyLabel.recordableKey(forKeyCode: kVK_ANSI_Semicolon, modifiers: ["control", "option"], layout: layout) == "Semicolon")
    #expect(HotkeyLabel.recordableKey(forKeyCode: kVK_ANSI_Semicolon, modifiers: ["control", "command"], layout: layout) == nil)
}

@Test func hotkeyParserRegistersAPunctuationPositionByItsStoredName() {
    #expect(HotkeyParser.carbon(Hotkey(key: "Semicolon", modifiers: ["command"]))?.keyCode == UInt32(kVK_ANSI_Semicolon))
    #expect(HotkeyParser.key(forKeyCode: kVK_ANSI_Semicolon) == "Semicolon")
}
