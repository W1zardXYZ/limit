import Foundation

/// Talks to a Limit server, on this Mac or elsewhere.
struct Client: Codable, Equatable, Sendable {
    var address: String
    var key: String

    /// What `GET /api/status` answers.
    struct Status: Decodable, Equatable, Sendable {
        struct Service: Decodable, Equatable, Identifiable, Sendable {
            enum Access: String, Decodable, Sendable { case open, pause, closed }
            var id: String
            var name: String
            var access: Access
            /// Milliseconds since 1970.
            var until: Double?
            var reason: String?
            var holdUntil: Double?
            var minutesLeft: Int?
            var ended: Int?

            var end: Date? { until.map { Date(timeIntervalSince1970: $0 / 1000) } }
            var hold: Date? { holdUntil.map { Date(timeIntervalSince1970: $0 / 1000) } }
            func isOpen(at now: Date = .now) -> Bool { access == .open && end.map { $0 > now } ?? true }
        }

        var services: [Service]
        var pauseSeconds: Int
        var gatekeeper: String
        /// Missing from servers older than this app.
        var ideas: [String]
        var extraTimeNeedsGatekeeper: Bool
    }

    struct Answer: Decodable { var reply: String; var decision: Verdict.Decision; var minutes: Int; var remember: String; var status: Status }
    struct Message: Codable, Equatable { var role: String; var text: String }
    struct Invite: Decodable { var code: String }
    private struct Failure: Decodable { struct Detail: Decodable { var message: String }; var error: Detail }

    enum Problem: LocalizedError, Equatable {
        case badAddress, unknownKey, wrongCode, oldServer, unreachable, server(String)
        var errorDescription: String? {
            switch self {
            case .badAddress: "That server address isn't valid."
            case .unknownKey: "The server doesn't know this device. Connect it again."
            case .wrongCode: "That code isn't right, or it has expired."
            #if os(iOS)
            case .oldServer: "Your Limit server is older than this app. Update it."
            #else
            case .oldServer: "An older Limit server is running, probably in a terminal. Stop it there with Ctrl-C and Limit starts its own."
            #endif
            case .unreachable: "Can't reach the Limit server."
            case .server(let message): message
            }
        }
    }

    func status() async throws -> Status { try await get("api/status") }
    func open(_ service: String, minutes: Int, reason: String?) async throws -> Status {
        struct Visit: Encodable { var service: String; var minutes: Int; var reason: String? }
        return try await post("api/visit", Visit(service: service, minutes: minutes, reason: reason))
    }
    func leave(_ service: String) async throws -> Status { try await post("api/leave", ["service": service]) }
    func takePass(_ service: String) async throws -> Status { try await post("api/pass", ["service": service]) }
    func emergency(minutes: Int) async throws -> Status { try await post("api/emergency", ["minutes": minutes]) }
    func invite() async throws -> Invite { try await post("api/invite", [String: String]()) }
    func used(_ service: String, seconds: Double) async throws -> Status {
        struct Usage: Encodable { var service: String; var seconds: Double }
        return try await post("api/usage", Usage(service: service, seconds: seconds))
    }
    func ask(_ service: String, _ messages: [Message]) async throws -> Answer {
        struct CheckIn: Encodable { var service: String; var messages: [Message] }
        return try await post("api/checkin", CheckIn(service: service, messages: messages), timeout: 90)
    }

    func chat(_ messages: [Message]) async throws -> String {
        let answer: [String: String] = try await post("api/chat", ["messages": messages], timeout: 90)
        return answer["reply"] ?? ""
    }
    func remember(_ note: String) async throws -> Status { try await post("api/remember", ["note": note]) }

    func model() async throws -> ModelInfo { try await get("api/model") }
    func saveModel(_ edit: ModelEdit) async throws -> ModelInfo { try await post("api/model", edit) }
    func findModels(_ edit: ModelEdit) async throws -> [String] {
        let answer: [String: [String]] = try await post("api/model/find", edit, timeout: 15)
        return answer["models"] ?? []
    }
    func testModel() async throws -> Verdict { try await post("api/model/test", [String: String](), timeout: 90) }

    static func pair(code: String, at address: String) async throws -> Client {
        do {
            let reply: [String: String] = try await Client(address: address, key: "").post("pair", ["code": code, "name": await Device.name])
            return Client(address: address, key: reply["key"] ?? "")
        } catch Problem.unknownKey { throw Problem.wrongCode }
    }

    static func answers(at address: String) async -> Bool {
        guard let url = URL(string: address)?.appending(path: "health") else { return false }
        return ((try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 2)))?.1 as? HTTPURLResponse)?.statusCode == 200
    }

    private func get<Reply: Decodable>(_ path: String) async throws -> Reply { try await send(path, nil, timeout: 8) }
    private func post<Reply: Decodable>(_ path: String, _ body: some Encodable, timeout: TimeInterval = 8) async throws -> Reply {
        try await send(path, JSONEncoder().encode(body), timeout: timeout)
    }

    private func send<Reply: Decodable>(_ path: String, _ body: Data?, timeout: TimeInterval) async throws -> Reply {
        guard let url = URL(string: address), url.host() != nil, url.scheme == "http" || url.scheme == "https" else { throw Problem.badAddress }
        var request = URLRequest(url: url.appending(path: path), timeoutInterval: timeout)
        if let body { request.httpMethod = "POST"; request.httpBody = body }
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) } catch is CancellationError { throw CancellationError() } catch { throw Problem.unreachable }
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200?:
            do { return try JSONDecoder().decode(Reply.self, from: data) } catch { throw Problem.oldServer }
        case 401?: throw Problem.unknownKey
        case let code:
            throw Problem.server((try? JSONDecoder().decode(Failure.self, from: data))?.error.message ?? "The server answered with error \(code ?? 0).")
        }
    }
}
