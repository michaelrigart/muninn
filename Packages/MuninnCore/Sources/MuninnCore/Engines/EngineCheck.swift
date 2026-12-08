import Foundation

public enum ClaudeKeyState: Equatable, Sendable {
    case saved, missing, unreadable
}

public enum EngineStatus: Equatable, Sendable {
    case checking
    case connected(model: String)
    case noAddress
    case noModel
    case key(ClaudeKeyState)
    case reachable
    case problem(Problem)

    public enum Tone: Sendable {
        case neutral, success, attention, problem
    }

    public var line: String {
        switch self {
        case .checking: "Checking…"
        case .connected(let model): "Connected · \(model)"
        case .noAddress: "No address set"
        case .noModel: "No model set"
        case .key(.saved): "Key saved"
        case .key(.missing): "No key saved"
        case .key(.unreadable): Problems.keychainUnreadable().title
        case .reachable: "Key saved · reachable"
        case .problem(let problem): problem.title
        }
    }

    public var tone: Tone {
        switch self {
        case .checking: .neutral
        case .connected, .reachable, .key(.saved): .success
        case .noAddress, .noModel, .key(.missing): .attention
        case .problem, .key(.unreadable): .problem
        }
    }
}

public enum EngineCheck {
    public static let timeout: TimeInterval = 5

    public static func modelListURL(_ endpoint: EngineEndpoint) -> URL? {
        guard let base = EndpointURL.parseBase(endpoint.baseURL) else { return nil }
        let path = endpoint.api == .ollama ? "api/tags" : "v1/models"
        return EndpointURL.make(base: base, path: path)
    }

    public static func modelNames(in data: Data, api: EndpointAPI) -> [String]? {
        switch api {
        case .ollama:
            struct Tags: Decodable {
                struct Model: Decodable { var name: String }
                var models: [Model]
            }
            return (try? JSONDecoder().decode(Tags.self, from: data))?.models.map(\.name)
        case .openAICompatible:
            struct List: Decodable {
                struct Model: Decodable { var id: String }
                var data: [Model]
            }
            return (try? JSONDecoder().decode(List.self, from: data))?.data.map(\.id)
        }
    }

    public static func lists(_ model: String, in names: [String]) -> Bool {
        names.contains(model) || (!model.contains(":") && names.contains(model + ":latest"))
    }

    public static func check(_ endpoint: EngineEndpoint, engine: EngineKind, session: URLSession) async -> EngineStatus {
        guard let url = modelListURL(endpoint) else {
            return engine == .macbook ? .problem(Problems.thisMacAddressInvalid()) : .noAddress
        }
        let model = endpoint.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { return .noModel }
        let context = ProblemContext(stage: .checkingEngine, engine: engine, endpointAPI: endpoint.api, model: endpoint.model)
        do {
            let data = try await LLMTransport.get(
                url, headers: [:], provider: .endpoint(endpoint.api), timeout: timeout, session: session
            )
            guard let names = modelNames(in: data, api: endpoint.api) else { throw LLMError.decoding }
            if lists(endpoint.model, in: names) { return .connected(model: endpoint.model) }
            return .problem(Problems.modelNotInstalled(model: endpoint.model, engine: engine, api: endpoint.api))
        } catch {
            return status(for: error, in: context)
        }
    }

    public static func checkClaude(apiKey: String, session: URLSession) async -> EngineStatus {
        do {
            _ = try await LLMTransport.get(
                ClaudeClient.modelsEndpoint,
                headers: ["x-api-key": apiKey, "anthropic-version": ClaudeClient.apiVersion],
                provider: .anthropic, timeout: timeout, session: session
            )
            return .reachable
        } catch {
            return status(for: error, in: ProblemContext(stage: .checkingEngine, engine: .claude))
        }
    }

    /// A cancellation counts as "still checking" only when this task was cancelled; one the system raised is a problem.
    /// A model list answering "not found" says the address is wrong, not that the chosen model is missing.
    private static func status(for error: Error, in context: ProblemContext) -> EngineStatus {
        if LLMTransport.isCancellation(error) {
            return Task.isCancelled ? .checking : .problem(Problems.somethingWentWrong(stage: context.stage))
        }
        var error = error
        if case LLMError.http(let status, .modelNotFound, let request) = error {
            error = LLMError.http(status: status, category: .unknown, request: request)
        }
        return .problem(ProblemTranslator.problem(for: error, in: context))
    }
}
