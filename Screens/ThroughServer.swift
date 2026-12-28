import Foundation

/// The Limit server answers, with one model for all devices. It also keeps the record of what was said.
extension AppStore {
    private func client() throws -> Client {
        guard let sync, let key = sync.key else { throw Client.Problem.unreachable }
        return Client(address: sync.address, key: key)
    }

    func askServer(_ messages: [ChatMessage], about app: GuardedApp) async throws -> Verdict {
        // It has to know the rule first.
        if sync?.waiting.isEmpty == false { try await syncNow() }
        let answer = try await client().ask(app.id, messages.map { .init(role: $0.role.rawValue, text: $0.text) })
        if answer.decision == .hold { try await syncNow() }
        return Verdict(reply: answer.reply, decision: answer.decision, minutes: answer.minutes, remember: answer.remember)
    }

    func chatWithServer(_ messages: [ChatMessage]) async throws -> String { try await client().chat(messages.map { .init(role: $0.role.rawValue, text: $0.text) }) }

    func serverModel(home: String) -> ModelService {
        ModelService(home: home, load: { @MainActor in try await self.client().model() }, save: { @MainActor in try await self.client().saveModel($0) },
                     find: { @MainActor in try await self.client().findModels($0) }, test: { @MainActor in try await self.client().testModel() })
    }
}
