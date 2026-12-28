import Foundation

/// Which model answers, as shown in the settings. The key itself is never shown again.
struct ModelInfo: Codable, Equatable, Sendable {
    var settings: ModelSettings
    var hasKey: Bool
    /// Why Apple's model can't be used there, `nil` when it can.
    var builtInProblem: String?
}

/// `key` stays as it is when `nil`, and is removed when empty.
struct ModelEdit: Codable, Sendable {
    var settings: ModelSettings
    var key: String?

    /// A saved key only ever goes to the server it was entered for.
    func resolvedKey(saved: String?, for old: ModelSettings) -> String? {
        if let key { return key.isEmpty ? nil : key }
        return settings.source == .onDevice || settings.resolvedAddress.isEmpty || (try? ServerModel.baseURL(from: settings.resolvedAddress)) == (try? ServerModel.baseURL(from: old.resolvedAddress)) ? saved : nil
    }
}

/// Where the model is chosen: on the iPhone itself, or on the Limit server the Mac and the browsers use.
struct ModelService: Sendable {
    /// "This iPhone" or "The server".
    var home: String
    var load: @Sendable () async throws -> ModelInfo
    var save: @Sendable (ModelEdit) async throws -> ModelInfo
    var find: @Sendable (ModelEdit) async throws -> [String]
    var test: @Sendable () async throws -> Verdict
}

extension Gatekeeper {
    func test() async throws -> Verdict {
        let messages = [ChatMessage(role: .user, text: "I need 5 minutes to look up the address for tonight's dinner.")]
        return try await verdict(
            instructions: Prompt.checkIn(profile: profile, appName: "Instagram", boundary: "today's limit of 30 minutes is used up", passesToday: 0, holdsToday: 0, messages: messages, now: .now),
            messages: messages)
    }
}
