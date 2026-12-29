#if canImport(FoundationModels)
import FoundationModels

@Generable
private enum About {
    case usingTheApp, theirTime, somethingElse
    var topic: Topic { switch self { case .usingTheApp: .usingTheApp; case .theirTime: .theirTime; case .somethingElse: .somethingElse } }
}

/// `Verdict` as Apple's model fills it in.
@Generable
private struct Answer {
    @Generable
    enum Decision { case ask, pass, hold }

    @Guide(description: "\(Topic.guide)")
    var about: About
    @Guide(description: "What you say to the user. At most two short sentences.")
    var reply: String
    @Guide(description: "ask: you need to know more. pass: grant temporary access. hold: keep the app closed.")
    var decision: Decision
    @Guide(description: "Length of the pass in minutes. 0 unless the decision is pass.")
    var minutes: Int
    @Guide(description: "A lasting goal or preference the user just stated, as one short note. Empty if there is none.")
    var remember: String

    var verdict: Verdict {
        let decision: Verdict.Decision = switch decision { case .ask: .ask; case .pass: .pass; case .hold: .hold }
        return Verdict(reply: reply, decision: decision, minutes: minutes, remember: remember, about: about.topic)
    }
}

@Generable
private struct Talk {
    @Guide(description: "\(Topic.guide)")
    var about: About
    @Guide(description: "What you say to the user.")
    var reply: String
}

enum OnDeviceModel {
    /// `nil` when Apple's model can be used right now.
    static var problem: String? {
        switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(.deviceNotEligible): "This device doesn't support Apple Intelligence. Connect your own server instead."
        case .unavailable(.appleIntelligenceNotEnabled): "Turn on Apple Intelligence in Settings to use the on-device model."
        case .unavailable(.modelNotReady): "Apple's model is still downloading. Try again in a little while."
        case .unavailable: "Apple's on-device model isn't available right now."
        }
    }

    static func verdict(instructions: String, messages: [ChatMessage]) async throws -> Verdict {
        try await explainingFailure { try await session(instructions).respond(to: transcript(messages), generating: Answer.self).content.verdict }
    }

    static func reply(instructions: String, messages: [ChatMessage]) async throws -> ChatReply {
        try await explainingFailure {
            let talk = try await session(instructions).respond(to: transcript(messages), generating: Talk.self).content
            return ChatReply(about: talk.about.topic, reply: talk.reply)
        }
    }

    static func chat(instructions: String, messages: [ChatMessage]) async throws -> String {
        try await explainingFailure { try await session(instructions).respond(to: transcript(messages)).content }
    }

    /// Apple's own error texts are for developers.
    private static func explainingFailure<Value>(_ work: () async throws -> Value) async throws -> Value {
        do { return try await work() } catch let error where !(error is GatekeeperError || error is CancellationError) {
            throw GatekeeperError.onDeviceUnavailable("Apple's on-device model couldn't answer that. Try again, or put it differently.")
        }
    }

    private static func session(_ instructions: String) throws -> LanguageModelSession {
        if let problem { throw GatekeeperError.onDeviceUnavailable(problem) }
        return LanguageModelSession(instructions: instructions)
    }

    /// The model's context is small, so each turn sends only the recent exchange.
    private static func transcript(_ messages: [ChatMessage]) -> String {
        messages.suffix(8).map { ($0.role == .user ? "User: " : "You: ") + $0.text }.joined(separator: "\n") + "\n\nReact to the user's last message as the gatekeeper you are."
    }
}
#else
/// Apple's model exists only on Apple's systems.
enum OnDeviceModel {
    static let problem: String? = "This server has no built-in model. Connect one under Gatekeeper, AI model."
    static func verdict(instructions: String, messages: [ChatMessage]) async throws -> Verdict { throw GatekeeperError.onDeviceUnavailable(problem!) }
    static func reply(instructions: String, messages: [ChatMessage]) async throws -> ChatReply { throw GatekeeperError.onDeviceUnavailable(problem!) }
    static func chat(instructions: String, messages: [ChatMessage]) async throws -> String { throw GatekeeperError.onDeviceUnavailable(problem!) }
}
#endif
