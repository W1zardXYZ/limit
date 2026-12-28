import Foundation

/// The model that answers for browsers and the Mac. Starts with what the environment says, until a device chooses another.
actor ModelStore {
    private struct Saved: Codable { var settings: ModelSettings; var key: String? }

    private var saved: Saved
    private let url: URL

    init(folder: URL, settings: ModelSettings, key: String?) {
        url = folder.appending(path: "model.json")
        let file = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        saved = file ?? Saved(settings: settings, key: key?.isEmpty == false ? key : nil)
    }

    var info: ModelInfo { ModelInfo(settings: saved.settings, hasKey: saved.key != nil, builtInProblem: OnDeviceModel.problem) }

    func gatekeeper(_ profile: GatekeeperProfile) -> Gatekeeper { Gatekeeper(settings: saved.settings, profile: profile, apiKey: saved.key) }

    func save(_ edit: ModelEdit) throws {
        let next = Saved(settings: edit.settings, key: edit.resolvedKey(saved: saved.key, for: saved.settings))
        // It may hold a key, so only this user can read it. Created like that, not changed afterwards.
        let temporary = url.appendingPathExtension("new")
        try? FileManager.default.removeItem(at: temporary)
        guard FileManager.default.createFile(atPath: temporary.path, contents: try JSONEncoder().encode(next), attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        guard rename(temporary.path, url.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        saved = next
    }

    func models(_ edit: ModelEdit) async throws -> [String] {
        try await ServerModel(address: edit.settings.resolvedAddress, apiKey: edit.resolvedKey(saved: saved.key, for: saved.settings)).models()
    }
}
