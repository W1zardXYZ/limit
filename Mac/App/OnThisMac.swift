import Foundation

/// On the Mac the server always answers, the same one as for the browsers.
extension AppStore {
    func answer(_ messages: [ChatMessage], about app: GuardedApp, reason: BlockReason?) async throws -> Verdict { try await askServer(messages, about: app) }
    func chat(_ messages: [ChatMessage]) async throws -> String { try await chatWithServer(messages) }
    var modelService: ModelService { serverModel(home: sync?.address == LocalServer.address ? "This Mac" : "The server") }
}

extension SyncSettings {
    var key: String? { Keychain.read(.deviceKey, for: address) }
}

@MainActor
enum Device {
    static var name: String { Host.current().localizedName ?? "Mac" }
    static let kind = "Mac"
    /// Sites and apps are open already, behind Limit's cover.
    static func url(for app: GuardedApp) -> URL? { nil }
}
