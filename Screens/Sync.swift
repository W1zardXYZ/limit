import Foundation

/// Keeps this device and the Limit server on the same state. Changes wait here until the server has them.
struct SyncSettings: Codable, Equatable {
    var address: String
    var waiting: [Change] = []
    var lastSync: Date?
    /// This device's own model answers, although there is a server.
    var answersHere: Bool?

    private static var fileURL: URL { .applicationSupportDirectory.appending(path: "sync.json") }

    static func load() -> SyncSettings? {
        (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode(SyncSettings.self, from: $0) }
    }

    static func save(_ settings: SyncSettings?) throws {
        guard let settings else { return try FileManager.default.removeItem(at: fileURL) }
        try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(settings).write(to: fileURL, options: Storage.options)
    }
}

enum SyncClient {
    struct Invite: Codable, Equatable { var code: String; var seconds: Int }

    /// Completes what people type. A name on the internet gets https, so the key is never sent in the open.
    /// A numeric address, a port or a name from the own network gets http, because there is no certificate. Same in `shared.js`.
    static func address(from typed: String) throws -> String {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") {
            let host = text.prefix { $0 != "/" }
            let isNear = host.contains(":") || !host.contains(".") || host.hasSuffix(".local") || host.allSatisfy { $0.isNumber || $0 == "." }
            text = (isNear ? "http://" : "https://") + text
        }
        guard let typed = URLComponents(string: text), ["http", "https"].contains(typed.scheme?.lowercased()), typed.host?.isEmpty == false else { throw SyncError.badAddress }
        var origin = URLComponents()
        (origin.scheme, origin.host, origin.port) = (typed.scheme, typed.host, typed.port)
        guard let address = origin.string else { throw SyncError.badAddress }
        return address
    }

    static func send(_ changes: [Change], to address: String, key: String, timeout: TimeInterval = 10) async throws -> SyncReply {
        try await post(SyncRequest(changes: changes), to: "api/sync", at: address, key: key, timeout: timeout)
    }

    static func pair(code: String, at address: String) async throws -> String {
        let name = await Device.name
        do {
            let reply: [String: String] = try await post(["code": code, "name": name], to: "pair", at: address)
            return reply["key"] ?? ""
        } catch SyncError.unknownKey { throw SyncError.wrongCode }
    }

    static func invite(at address: String, key: String) async throws -> Invite {
        try await post([String: String](), to: "api/invite", at: address, key: key)
    }

    static func log(at address: String, key: String) async throws -> [LogEntry] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try await send(nil, to: "api/log", at: address, key: key, timeout: 10, decoder: decoder)
    }

    private static func post<Reply: Decodable>(_ body: some Encodable, to path: String, at address: String, key: String? = nil, timeout: TimeInterval = 10) async throws -> Reply {
        try await send(JSONEncoder().encode(body), to: path, at: address, key: key, timeout: timeout)
    }

    private static func send<Reply: Decodable>(_ body: Data?, to path: String, at address: String, key: String?, timeout: TimeInterval, decoder: JSONDecoder = .init()) async throws -> Reply {
        guard let url = URL(string: address) else { throw SyncError.badAddress }
        var request = URLRequest(url: url.appending(path: path), timeoutInterval: timeout)
        if let body { (request.httpMethod, request.httpBody) = ("POST", body) }
        if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200?: return try decoder.decode(Reply.self, from: data)
        case 401?: throw SyncError.unknownKey
        case let code: throw SyncError.failed(code ?? 0)
        }
    }

    enum SyncError: LocalizedError {
        case badAddress, unknownKey, wrongCode, failed(Int)
        var errorDescription: String? {
            switch self {
            case .badAddress: "That server address isn't valid."
            case .unknownKey: "The server doesn't know this device key."
            case .wrongCode: "That code isn't right, or it has expired."
            case .failed(let code): "The server answered with error \(code)."
            }
        }
    }
}
