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

    func models() async throws -> [String] {
        struct List: Decodable { struct Item: Decodable { var id: String }; var data: [Item] }
        let data = try await send(request("models", timeout: 10))
        guard let list = try? JSONDecoder().decode(List.self, from: data) else { throw GatekeeperError.unreadableAnswer }
        return list.data.map(\.id).sorted()
    }

    func verdict(model: String, instructions: String, messages: [ChatMessage]) async throws -> Verdict {
        let schema: [String: Any] = ["type": "json_schema", "json_schema": ["name": "verdict", "strict": true, "schema": Verdict.jsonSchema]]
        let shape = "\n\nAnswer only with JSON: {\"reply\": string, \"decision\": \"ask\" | \"pass\" | \"hold\", \"minutes\": integer, \"remember\": string}. \"remember\" is a lasting goal or preference the user just stated, otherwise empty."
        // Servers differ in what they know. The instructions alone usually get the right shape too.
        let attempts: [[String: Any]] = [["response_format": schema, "reasoning_effort": "none"], ["reasoning_effort": "none"]]
        for options in attempts {
            do {
                return try Verdict(serverText: await complete(model: model, instructions: instructions + shape, messages: messages, options: options))
            } catch GatekeeperError.server(let code, _) where [400, 422, 501].contains(code) {}
        }
        return try Verdict(serverText: await complete(model: model, instructions: instructions + shape, messages: messages))
    }

    func chat(model: String, instructions: String, messages: [ChatMessage]) async throws -> String {
        try await complete(model: model, instructions: instructions, messages: messages).strippingReasoning
    }

    private func complete(model: String, instructions: String, messages: [ChatMessage], options: [String: Any] = [:]) async throws -> String {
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
            throw GatekeeperError.server(code, String(decoding: data.prefix(160), as: UTF8.self))
        }
        return data
    }
}
