import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Any server with an OpenAI-style API: Ollama, LM Studio, llama.cpp, vLLM, or a hosted one.
struct ServerModel: Sendable {
    var base: URL
    var apiKey: String?
    var session = URLSession.shared

    init(address: String, apiKey: String?, session: URLSession = .shared) throws {
        base = try Self.baseURL(from: address)
        self.apiKey = apiKey?.isEmpty == false ? apiKey : nil
        self.session = session
    }

    /// Accepts what people type: `my-mac.local:11434` becomes `http://my-mac.local:11434/v1`.
    static func baseURL(from address: String) throws -> URL {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw GatekeeperError.noServer }
        if !text.contains("://") { text = "http://" + text }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), let scheme = url.scheme, ["http", "https"].contains(scheme), url.host()?.isEmpty == false else {
            throw GatekeeperError.badAddress
        }
        return url.path().isEmpty ? url.appending(path: "v1") : url
    }

    private var isOpenRouter: Bool { base.host()?.lowercased() == "openrouter.ai" }
    /// Offered first.
    static let picks = ["nvidia/nemotron-3.5-lightning:free", "deepseek/deepseek-v4.1-flash-1214"]

    func models() async throws -> [String] {
        struct List: Decodable {
            struct Item: Decodable {
                struct Kind: Decodable { var output_modalities: [String]? }
                var id: String
                var architecture: Kind?
                var supported_parameters: [String]?
                /// Some models only make music, or only call tools.
                var talks: Bool { architecture?.output_modalities == ["text"] && supported_parameters?.contains("temperature") == true }
            }
            var data: [Item]
        }
        let data = try await send(request("models", timeout: 10))
        guard let list = try? JSONDecoder().decode(List.self, from: data) else { throw GatekeeperError.unreadableAnswer }
        guard isOpenRouter else { return list.data.map(\.id).sorted() }
        // It has hundreds. The free ones are enough to choose from, any other can be typed.
        let picks = Self.picks.filter { pick in list.data.contains { $0.id == pick } }
        return picks + list.data.filter { $0.id.hasSuffix(":free") && !$0.id.hasPrefix("~") && $0.talks && !picks.contains($0.id) }.map(\.id).sorted()
    }

    func verdict(model: String, instructions: String, messages: [ChatMessage]) async throws -> Verdict {
        let schema: [String: Any] = ["type": "json_schema", "json_schema": ["name": "verdict", "strict": true, "schema": Verdict.jsonSchema]]
        let shape = "\n\nAnswer only with JSON: {\"about\": \"usingTheApp\" | \"theirTime\" | \"somethingElse\", \"reply\": string, \"decision\": \"ask\" | \"pass\" | \"hold\", \"minutes\": integer, \"remember\": string}. \"about\": \(Topic.guide) \"remember\" is a lasting goal or preference the user just stated, otherwise empty."
        // The instructions alone usually get the right shape too.
        return try Verdict(serverText: await complete(model: model, instructions: instructions + shape, messages: messages, trying: [["response_format": schema].merging(Self.quick) { $1 }, Self.quick, [:]]))
    }

    func reply(model: String, instructions: String, messages: [ChatMessage]) async throws -> ChatReply {
        let schema: [String: Any] = ["type": "json_schema", "json_schema": ["name": "reply", "strict": true, "schema": ChatReply.jsonSchema]]
        let shape = "\n\nAnswer only with JSON: {\"about\": \"usingTheApp\" | \"theirTime\" | \"somethingElse\", \"reply\": string}. \"about\": \(Topic.guide)"
        return ChatReply(serverText: try await complete(model: model, instructions: instructions + shape, messages: messages, trying: [["response_format": schema].merging(Self.quick) { $1 }, Self.quick, [:]]))
    }

    func chat(model: String, instructions: String, messages: [ChatMessage]) async throws -> String {
        try await complete(model: model, instructions: instructions, messages: messages, trying: [Self.quick, [:]]).strippingReasoning
    }

    /// Thinking first takes a small model minutes, for two sentences.
    private static var quick: [String: Any] { ["reasoning_effort": "none"] }

    /// Servers differ in what they know, so the next options are tried when some are refused.
    private func complete(model: String, instructions: String, messages: [ChatMessage], trying attempts: [[String: Any]]) async throws -> String {
        for options in attempts.dropLast() {
            do { return try await complete(model: model, instructions: instructions, messages: messages, options: options) } catch GatekeeperError.server(let code, _) where [400, 422, 501].contains(code) {}
        }
        return try await complete(model: model, instructions: instructions, messages: messages, options: attempts.last ?? [:])
    }

    private func complete(model: String, instructions: String, messages: [ChatMessage], options: [String: Any]) async throws -> String {
        guard !model.isEmpty else { throw GatekeeperError.noModel }
        var body: [String: Any] = [
            "model": model, "stream": false,
            "messages": [["role": "system", "content": instructions]] + messages.suffix(20).map { ["role": $0.role.rawValue, "content": $0.text] },
        ]
        body.merge(options) { $1 }
        var request = request("chat/completions", timeout: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        struct Completion: Decodable {
            struct Choice: Decodable { struct Message: Decodable { var content: String? }; var message: Message }
            var choices: [Choice]
        }
        let data = try await send(request)
        // OpenRouter reports some of a model's troubles with a 200.
        if let failure = Failure(data) { throw problem(failure.code ?? 502, failure.message) }
        guard let text = (try? JSONDecoder().decode(Completion.self, from: data))?.choices.first?.message.content, !text.isEmpty else {
            throw GatekeeperError.unreadableAnswer
        }
        return text
    }

    private func request(_ path: String, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: base.appending(path: path), timeoutInterval: timeout)
        if let apiKey { request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: request) } catch let error as URLError where error.code != .cancelled {
            throw GatekeeperError.unreachable(error.localizedDescription)
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw problem(code, Failure(data)?.message ?? String(decoding: data.prefix(160), as: UTF8.self))
        }
        return data
    }

    private struct Failure {
        var code: Int?
        var message: String

        init?(_ data: Data) {
            struct Body: Decodable { struct Detail: Decodable { var message: String; var code: Int? }; var error: Detail }
            guard let error = (try? JSONDecoder().decode(Body.self, from: data))?.error else { return nil }
            (code, message) = (error.code, String(error.message.prefix(160)))
        }
    }

    private func problem(_ code: Int, _ message: String) -> GatekeeperError {
        switch code {
        case 401 where isOpenRouter: .refused(apiKey == nil ? "OpenRouter needs an API key." : "OpenRouter doesn't accept this API key.")
        case 402 where isOpenRouter: .refused("This model costs money, and there isn't enough credit on your OpenRouter account. Models ending in “:free” cost nothing.")
        case 429 where isOpenRouter: .refused("OpenRouter allows no more messages to this model right now. Try again later, or choose another one.")
        default: .server(code, message)
        }
    }
}
