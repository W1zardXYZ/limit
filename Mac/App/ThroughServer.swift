import Foundation

/// On the Mac the server answers, the same one as for the browsers. It also keeps the record of what was said.
extension AppStore {
    private func client() throws -> Client {
        guard let sync, let key = sync.key else { throw Client.Problem.unreachable }
        return Client(address: sync.address, key: key)
    }

    func answer(_ messages: [ChatMessage], about app: GuardedApp, reason: BlockReason?) async throws -> Verdict {
        let answer = try await client().ask(app.id, messages.map { .init(role: $0.role.rawValue, text: $0.text) })
        if answer.decision == .hold { try await syncNow() }
        return Verdict(reply: answer.reply, decision: answer.decision, minutes: answer.minutes, remember: answer.remember)
    }

    func chat(_ messages: [ChatMessage]) async throws -> String { try await client().chat(messages.map { .init(role: $0.role.rawValue, text: $0.text) }) }

    var modelService: ModelService {
        let isHere = sync?.address == LocalServer.address
        return ModelService(home: isHere ? "This Mac" : "The server", load: { @MainActor in try await self.client().model() }, save: { @MainActor in try await self.client().saveModel($0) },
                            find: { @MainActor in try await self.client().findModels($0) }, test: { @MainActor in try await self.client().testModel() })
    }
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
