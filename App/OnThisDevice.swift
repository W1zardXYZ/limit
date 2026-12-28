import SwiftUI
import UIKit

/// On the iPhone and iPad the Limit server answers once there is one, or the device itself with a model chosen there.
extension AppStore {
    private var gatekeeper: Gatekeeper { Gatekeeper(settings: state.model, profile: state.gatekeeper, apiKey: Keychain.read(.modelKey)) }

    func answer(_ messages: [ChatMessage], about app: GuardedApp, reason: BlockReason?) async throws -> Verdict {
        if !answersHere { return try await askServer(messages, about: app) }
        let verdict = try await gatekeeper.checkIn(app, reason: reason, messages: messages, state: state, now: .now)
        if verdict.decision == .hold { hold(app, reason: messages.reasonGiven) }
        return verdict
    }

    func chat(_ messages: [ChatMessage]) async throws -> String {
        answersHere ? try await gatekeeper.chat(messages: messages) : try await chatWithServer(messages)
    }

    var modelService: ModelService {
        if !answersHere { return serverModel(home: "The server") }
        let info = { @MainActor @Sendable in ModelInfo(settings: self.state.model, hasKey: Keychain.read(.modelKey) != nil, builtInProblem: OnDeviceModel.problem) }
        return ModelService(home: "This \(Device.kind)", load: info, save: { @MainActor edit in
            let key = edit.resolvedKey(saved: Keychain.read(.modelKey), for: self.state.model) ?? ""
            guard Keychain.store(key, as: .modelKey) else { throw CocoaError(.fileWriteUnknown) }
            self.update { $0.model = edit.settings }
            return info()
        }, find: { @MainActor edit in
            try await ServerModel(address: edit.settings.resolvedAddress, apiKey: edit.resolvedKey(saved: Keychain.read(.modelKey), for: self.state.model)).models()
        }, test: { @MainActor in try await self.gatekeeper.test() })
    }
}

extension SyncSettings {
    var key: String? { Keychain.read(.deviceKey) }
}

@MainActor
enum Device {
    static var name: String { UIDevice.current.name }
    static var kind: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

    /// Goes to the app itself, if it is installed.
    static func url(for app: GuardedApp) -> URL? { app.urlScheme.flatMap(URL.init) }
}
