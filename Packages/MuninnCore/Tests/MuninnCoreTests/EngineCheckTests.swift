import Foundation
import Testing
@testable import MuninnCore

final class EngineCheckStub: URLProtocol, @unchecked Sendable {
    struct Reply {
        var status = 0
        var body = ""
        var failure: URLError?
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var replies: [Reply] = []
    nonisolated(unsafe) private static var captured: [URLRequest] = []

    static func reset(_ replies: [Reply]) {
        lock.lock()
        defer { lock.unlock() }
        self.replies = replies
        captured = []
    }

    static var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return captured
    }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [EngineCheckStub.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.captured.append(request)
        let reply = Self.replies.isEmpty ? Reply(status: 500, body: "no stubbed reply") : Self.replies.removeFirst()
        Self.lock.unlock()
        if let failure = reply.failure {
            client?.urlProtocol(self, didFailWithError: failure)
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite(.serialized)
struct EngineCheckTests {
    private func endpoint(_ api: EndpointAPI, _ base: String, model: String = "qwen3:8b") -> EngineEndpoint {
        EngineEndpoint(api: api, baseURL: base, model: model, keepAlive: "0")
    }

    private func tags(_ names: String...) -> String {
        #"{"models":["# + names.map { #"{"name":"\#($0)"}"# }.joined(separator: ",") + "]}"
    }

    // MARK: Model list

    @Test func modelListURLFollowsTheAPI() {
        func url(_ api: EndpointAPI, _ base: String) -> String? {
            EngineCheck.modelListURL(endpoint(api, base))?.absoluteString
        }
        #expect(url(.ollama, "http://127.0.0.1:11434") == "http://127.0.0.1:11434/api/tags")
        #expect(url(.ollama, "http://studio:11434/") == "http://studio:11434/api/tags")
        #expect(url(.openAICompatible, "http://h:1234/v1") == "http://h:1234/v1/models")
        #expect(url(.openAICompatible, "http://studio:8080") == "http://studio:8080/v1/models")
        #expect(url(.openAICompatible, "http://studio:8080/v1/") == "http://studio:8080/v1/models")
        #expect(url(.ollama, "") == nil)
        #expect(url(.ollama, "not a url") == nil)
        #expect(url(.ollama, "studio:11434") == nil)
        #expect(url(.ollama, "ftp://studio") == nil)
    }

    @Test func modelNamesReadBothShapes() {
        let ollama = Data(#"{"models":[{"name":"qwen3:8b"},{"name":"llama3:latest"}]}"#.utf8)
        let openAI = Data(#"{"data":[{"id":"gpt-oss-20b"}]}"#.utf8)
        #expect(EngineCheck.modelNames(in: ollama, api: .ollama) == ["qwen3:8b", "llama3:latest"])
        #expect(EngineCheck.modelNames(in: openAI, api: .openAICompatible) == ["gpt-oss-20b"])
        #expect(EngineCheck.modelNames(in: Data("not json".utf8), api: .ollama) == nil)
        #expect(EngineCheck.modelNames(in: Data("not json".utf8), api: .openAICompatible) == nil)
    }

    @Test func listsMatchesExactlyOrByImplicitLatest() {
        #expect(EngineCheck.lists("qwen3:8b", in: ["qwen3:8b"]))
        #expect(EngineCheck.lists("llama3", in: ["llama3:latest"]))
        #expect(!EngineCheck.lists("llama3", in: ["llama3:8b"]))
        #expect(!EngineCheck.lists("qwen3:8b", in: ["qwen3:14b"]))
    }

    // MARK: check

    @Test func thisMacListingTheModelIsConnected() async {
        EngineCheckStub.reset([.init(status: 200, body: tags("qwen3:8b"))])
        let status = await EngineCheck.check(endpoint(.ollama, "http://127.0.0.1:11434"), engine: .macbook, session: EngineCheckStub.session())
        #expect(status == .connected(model: "qwen3:8b"))
        #expect(status.line == "Connected · qwen3:8b")
        #expect(status.tone == .success)
    }

    @Test func networkMacAsksTheOpenAIModelList() async {
        EngineCheckStub.reset([.init(status: 200, body: #"{"data":[{"id":"gpt-oss-20b"}]}"#)])
        let status = await EngineCheck.check(
            endpoint(.openAICompatible, "http://h:1234/v1", model: "gpt-oss-20b"), engine: .studio, session: EngineCheckStub.session()
        )
        #expect(status == .connected(model: "gpt-oss-20b"))
        #expect(EngineCheckStub.requests.count == 1)
        #expect(EngineCheckStub.requests.first?.httpMethod == "GET")
        #expect(EngineCheckStub.requests.first?.url?.path == "/v1/models")
    }

    @Test func aModelThatIsNotListedIsNotInstalled() async {
        EngineCheckStub.reset([.init(status: 200, body: tags("llama3:latest"))])
        let status = await EngineCheck.check(endpoint(.ollama, "http://127.0.0.1:11434"), engine: .macbook, session: EngineCheckStub.session())
        #expect(status.line == Problems.modelNotInstalled(model: "qwen3:8b", engine: .macbook, api: .ollama).title)
        #expect(status.tone == .problem)
    }

    @Test func aNotFoundReplyIsNotReadAsAMissingModel() async {
        EngineCheckStub.reset([.init(status: 404, body: #"{"error":"model 'qwen3:8b' not found"}"#)])
        let status = await EngineCheck.check(endpoint(.ollama, "http://127.0.0.1:11434"), engine: .macbook, session: EngineCheckStub.session())
        #expect(status.line == Problems.somethingWentWrong(stage: .checkingEngine).title)
    }

    @Test func aBodyThatDoesNotParseIsAnIncompleteReply() async {
        EngineCheckStub.reset([.init(status: 200, body: "not json")])
        let status = await EngineCheck.check(endpoint(.ollama, "http://127.0.0.1:11434"), engine: .macbook, session: EngineCheckStub.session())
        #expect(status.line == Problems.somethingWentWrong(stage: .checkingEngine).title)
    }

    @Test func thisMacRefusingTheConnectionIsAServerNotRunning() async {
        EngineCheckStub.reset([.init(failure: URLError(.cannotConnectToHost))])
        let status = await EngineCheck.check(endpoint(.ollama, "http://127.0.0.1:11434"), engine: .macbook, session: EngineCheckStub.session())
        #expect(status.line == Problems.thisMacServerNotRunning(api: .ollama, claudeKeyPresent: false, waiting: false).title)
        #expect(status.tone == .problem)
    }

    @Test func networkMacTimingOutIsUnreachable() async {
        EngineCheckStub.reset([.init(failure: URLError(.timedOut))])
        let status = await EngineCheck.check(endpoint(.ollama, "http://studio:11434"), engine: .studio, session: EngineCheckStub.session())
        #expect(status.line == Problems.networkMacUnreachable().title)
    }

    @Test func aCancellationNobodyAskedForIsAProblem() async {
        EngineCheckStub.reset([.init(failure: URLError(.cancelled))])
        let status = await EngineCheck.check(endpoint(.ollama, "http://studio:11434"), engine: .studio, session: EngineCheckStub.session())
        #expect(status.line == Problems.somethingWentWrong(stage: .checkingEngine).title)
        #expect(status.tone == .problem)
    }

    @Test func aCancelledCheckStaysChecking() async {
        let session = URLSession(configuration: .ephemeral)
        let target = endpoint(.ollama, "http://127.0.0.1:9")
        let task = Task { () -> EngineStatus in
            while !Task.isCancelled { await Task.yield() }
            return await EngineCheck.check(target, engine: .macbook, session: session)
        }
        task.cancel()
        #expect(await task.value == .checking)
    }

    @Test func networkMacWithoutAnAddressSendsNothing() async {
        EngineCheckStub.reset([])
        let status = await EngineCheck.check(endpoint(.ollama, ""), engine: .studio, session: EngineCheckStub.session())
        #expect(status == .noAddress)
        #expect(status.line == "No address set")
        #expect(status.tone == .attention)
        #expect(EngineCheckStub.requests.isEmpty)
    }

    @Test func thisMacWithAnInvalidAddressIsAProblem() async {
        EngineCheckStub.reset([])
        let status = await EngineCheck.check(endpoint(.ollama, "not a url"), engine: .macbook, session: EngineCheckStub.session())
        #expect(status == .problem(Problems.thisMacAddressInvalid()))
        #expect(EngineCheckStub.requests.isEmpty)
    }

    @Test func anEmptyModelSendsNothing() async {
        EngineCheckStub.reset([])
        for model in ["", "  "] {
            let status = await EngineCheck.check(
                endpoint(.ollama, "http://127.0.0.1:11434", model: model), engine: .macbook, session: EngineCheckStub.session()
            )
            #expect(status == .noModel)
            #expect(status.line == "No model set")
            #expect(status.tone == .attention)
        }
        #expect(EngineCheckStub.requests.isEmpty)
    }

    // MARK: checkClaude

    @Test func claudeAnsweringTheModelListIsReachable() async {
        EngineCheckStub.reset([.init(status: 200, body: #"{"data":[]}"#)])
        let status = await EngineCheck.checkClaude(apiKey: "sk-test", session: EngineCheckStub.session())
        #expect(status == .reachable)
        #expect(status.line == "Key saved · reachable")
        #expect(status.tone == .success)
        let request = EngineCheckStub.requests.first
        #expect(EngineCheckStub.requests.count == 1)
        #expect(request?.httpMethod == "GET")
        #expect(request?.url?.absoluteString == "https://api.anthropic.com/v1/models")
        #expect(request?.value(forHTTPHeaderField: "x-api-key") == "sk-test")
        #expect(request?.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
    }

    @Test func claudeRejectingTheKeyIsReported() async {
        EngineCheckStub.reset([.init(status: 401, body: #"{"type":"error","error":{"type":"authentication_error","message":"x"}}"#)])
        let status = await EngineCheck.checkClaude(apiKey: "sk-test", session: EngineCheckStub.session())
        #expect(status.line == Problems.claudeKeyRejected().title)
        #expect(status.tone == .problem)
    }

    @Test func claudeCancellationNobodyAskedForIsAProblem() async {
        EngineCheckStub.reset([.init(failure: URLError(.cancelled))])
        let status = await EngineCheck.checkClaude(apiKey: "sk-test", session: EngineCheckStub.session())
        #expect(status.line == Problems.somethingWentWrong(stage: .checkingEngine).title)
    }

    @Test func claudeNotFoundIsNotReadAsAMissingModel() async {
        EngineCheckStub.reset([.init(status: 404, body: #"{"type":"error","error":{"type":"not_found_error","message":"x"}}"#)])
        let status = await EngineCheck.checkClaude(apiKey: "sk-test", session: EngineCheckStub.session())
        #expect(status.line == Problems.somethingWentWrong(stage: .checkingEngine).title)
    }

    // MARK: Status copy

    @Test func statusLinesAndTones() {
        #expect(EngineStatus.key(.saved).line == "Key saved")
        #expect(EngineStatus.key(.saved).tone == .success)
        #expect(EngineStatus.key(.missing).line == "No key saved")
        #expect(EngineStatus.key(.missing).tone == .attention)
        #expect(EngineStatus.key(.unreadable).line == Problems.keychainUnreadable().title)
        #expect(EngineStatus.key(.unreadable).tone == .problem)
        #expect(EngineStatus.checking.line == "Checking…")
        #expect(EngineStatus.checking.tone == .neutral)
    }
}
