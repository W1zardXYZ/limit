import UIKit

/// Keeps this device and the Limit server on the same state. Changes wait here until the server has them.
struct SyncSettings: Codable, Equatable {
    var address: String
    var waiting: [Change] = []
    var lastSync: Date?

    private static var fileURL: URL { .applicationSupportDirectory.appending(path: "sync.json") }

    static func load() -> SyncSettings? {
        (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode(SyncSettings.self, from: $0) }
    }

    static func save(_ settings: SyncSettings?) throws {
        guard let settings else { return try FileManager.default.removeItem(at: fileURL) }
        try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(settings).write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

enum SyncClient {
    struct Invite: Codable, Equatable { var code: String; var seconds: Int }

    static func send(_ changes: [Change], to address: String, key: String, timeout: TimeInterval = 10) async throws -> SyncReply {
        try await post(SyncRequest(changes: changes), to: "api/sync", at: address, key: key, timeout: timeout)
    }

    static func pair(code: String, at address: String) async throws -> String {
        let name = await UIDevice.current.name
        do {
            let reply: [String: String] = try await post(["code": code, "name": name], to: "pair", at: address)
            return reply["key"] ?? ""
        } catch SyncError.unknownKey { throw SyncError.wrongCode }
    }

    static func invite(at address: String, key: String) async throws -> Invite {
        try await post([String: String](), to: "api/invite", at: address, key: key)
    }

    private static func post<Reply: Decodable>(_ body: some Encodable, to path: String, at address: String, key: String? = nil, timeout: TimeInterval = 10) async throws -> Reply {
        guard var url = try? ServerModel.baseURL(from: address) else { throw SyncError.badAddress }
        if url.lastPathComponent == "v1" { url.deleteLastPathComponent() }
        var request = URLRequest(url: url.appending(path: path), timeoutInterval: timeout)
        request.httpMethod = "POST"
        if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200?: return try JSONDecoder().decode(Reply.self, from: data)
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
