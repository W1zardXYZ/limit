import Foundation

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
    static func send(_ changes: [Change], to address: String, key: String, timeout: TimeInterval = 10) async throws -> SyncReply {
        guard var url = try? ServerModel.baseURL(from: address) else { throw SyncError.badAddress }
        if url.lastPathComponent == "v1" { url.deleteLastPathComponent() }
        var request = URLRequest(url: url.appending(path: "api/sync"), timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(SyncRequest(changes: changes))
        let (data, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200?: return try JSONDecoder().decode(SyncReply.self, from: data)
        case 401?: throw SyncError.unknownKey
        case let code: throw SyncError.failed(code ?? 0)
        }
    }

    enum SyncError: LocalizedError {
        case badAddress, unknownKey, failed(Int)
        var errorDescription: String? {
            switch self {
            case .badAddress: "That server address isn't valid."
            case .unknownKey: "The server doesn't know this device key."
            case .failed(let code): "The server answered with error \(code)."
            }
        }
    }
}
