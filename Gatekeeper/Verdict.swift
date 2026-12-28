import Foundation

/// What a check-in reply must contain. Both the on-device model and servers fill in this shape.
struct Verdict: Codable, Equatable, Sendable {
    enum Decision: String, Codable, Sendable { case ask, pass, hold }

    var reply: String
    var decision: Decision
    var minutes: Int
    var remember: String
}

extension Verdict {
    /// The boundary the model cannot talk its way past.
    func bounded(by profile: GatekeeperProfile) -> Verdict {
        var verdict = self
        verdict.reply = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        verdict.remember = profile.alreadyKnows(remember) ? "" : remember.trimmingCharacters(in: .whitespacesAndNewlines)
        verdict.minutes = decision == .pass ? min(max(minutes, 1), profile.longestPass) : 0
        return verdict
    }

    /// Reads a server's answer, tolerating reasoning blocks and Markdown fences around the JSON.
    init(serverText: String) throws {
        let text = serverText.strippingReasoning
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else {
            throw GatekeeperError.unreadableAnswer
        }
        struct Loose: Decodable { var reply: String; var decision: Decision; var minutes: Double?; var remember: String? }
        guard let loose = try? JSONDecoder().decode(Loose.self, from: Data(text[start...end].utf8)) else { throw GatekeeperError.unreadableAnswer }
        let minutes = loose.minutes.map { Int(max(0, min($0, 1440))) } ?? 0
        self.init(reply: loose.reply, decision: loose.decision, minutes: minutes, remember: loose.remember ?? "")
    }

    static var jsonSchema: [String: Any] {
        [
            "type": "object",
            "properties": [
                "reply": ["type": "string", "description": "What you say to the user. At most two short sentences."],
                "decision": ["type": "string", "enum": ["ask", "pass", "hold"]],
                "minutes": ["type": "integer", "description": "Length of the pass. 0 unless the decision is pass."],
                "remember": ["type": "string", "description": "A lasting goal or preference the user just stated. Empty if there is none."],
            ],
            "required": ["reply", "decision", "minutes", "remember"],
            "additionalProperties": false,
        ]
    }
}

extension GatekeeperProfile {
    /// Models like to hand back what they were told. A note counts as known when most of its words are.
    func alreadyKnows(_ note: String) -> Bool {
        func words(_ text: String) -> Set<String> { Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)) }
        let new = words(note)
        return new.isEmpty || ([instructions] + memory).contains { Double(new.intersection(words($0)).count) >= Double(new.count) * 0.7 }
    }
}

extension String {
    var strippingReasoning: String {
        replacing(/(?s)<think>.*?<\/think>/, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct ChatMessage: Identifiable, Equatable, Sendable {
    enum Role: String, Codable, Sendable { case user, assistant }
    let id = UUID()
    var role: Role
    var text: String
}

extension [ChatMessage] {
    /// What the user said, for the record.
    var reasonGiven: String { filter { $0.role == .user }.map(\.text).joined(separator: " / ") }
}

enum GatekeeperError: LocalizedError, Equatable {
    case onDeviceUnavailable(String), noServer, noModel, badAddress, unreadableAnswer, server(Int, String), refused(String), unreachable(String)

    var errorDescription: String? {
        switch self {
        case .onDeviceUnavailable(let why): why
        case .noServer: "No server is set up yet. Add one under Gatekeeper, AI model."
        case .noModel: "Choose a model under Gatekeeper, AI model."
        case .badAddress: "That server address isn't valid."
        case .unreadableAnswer: "The model's answer couldn't be read. Try again, or choose a larger model."
        case .server(let code, let message): "The server answered with error \(code). \(message)"
        case .refused(let why): why
        case .unreachable(let why): "Couldn't reach your server. \(why)"
        }
    }
}
