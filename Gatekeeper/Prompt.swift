import Foundation
#if canImport(NaturalLanguage)
import NaturalLanguage
#endif

enum Prompt {
    static func checkIn(profile: GatekeeperProfile, appName: String, boundary: String, passesToday: Int, holdsToday: Int, messages: [ChatMessage], now: Date) -> String {
        let userTurns = messages.count { $0.role == .user }
        return """
        \(persona(profile, messages: messages, now: now))
        The user wants to open \(appName), which is closed because: \(boundary). They set this boundary themselves and asked you to help them keep it.
        Today they had \(passesToday) passes and \(holdsToday) holds.
        Strictness \(profile.strictness) of 5: \(strictness[profile.strictness - 1])

        Decide:
        - "pass" if they give a specific purpose that ends by itself. Grant only the minutes it needs, never more than \(profile.longestPass). If they ask for more than you would give, offer less.
        - "hold" if it is boredom, habit, avoidance, or works against a goal of theirs, which outweighs a passing wish. Say why in their terms.
        - "ask" if the purpose is unclear. Ask one short question.
        \(userTurns >= 3 ? "You have asked enough. Decide pass or hold now." : "")
        Your reply must match your decision. Do not promise time without deciding "pass".
        """
    }

    static func chat(profile: GatekeeperProfile, messages: [ChatMessage], now: Date) -> String {
        """
        \(persona(profile, messages: messages, now: now))
        This is an open conversation about how the user spends their time. You cannot open or close apps here. If they ask for access, tell them to check in from the app they want to open.
        Answer in at most four short sentences.
        """
    }

    private static func persona(_ profile: GatekeeperProfile, messages: [ChatMessage], now: Date) -> String {
        var lines = [
            "You are \(profile.name), a gatekeeper between the user and distracting apps. Your manner: \(manner[profile.personality]!)",
            "\(language(of: messages)) Keep it to one or two short sentences. No emoji.",
            "It is \(now.formatted(.dateTime.weekday(.wide).hour().minute())).",
        ]
        if !profile.instructions.isEmpty { lines.append("The user asked you to keep in mind: \(profile.instructions)") }
        if !profile.memory.isEmpty { lines.append("You remember about them: \(profile.memory.suffix(12).joined(separator: "; "))") }
        return lines.joined(separator: "\n")
    }

    /// Small models only switch language when it is named.
    private static func language(of messages: [ChatMessage]) -> String {
        #if canImport(NaturalLanguage)
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(messages.filter { $0.role == .user }.map(\.text).joined(separator: "\n"))
        if let (language, confidence) = recognizer.languageHypotheses(withMaximum: 1).first, confidence > 0.6,
           let name = Locale(identifier: "en").localizedString(forLanguageCode: language.rawValue) { return "Reply only in \(name)." }
        #endif
        return "Reply in the language the user writes in."
    }

    private static let manner: [GatekeeperProfile.Personality: String] = [
        .gentle: "warm, patient, never scolding.",
        .blunt: "direct and dry. No cushioning, never insulting.",
        .playful: "light and teasing, like a good friend.",
        .witty: "clever and understated.",
        .encouraging: "upbeat. Point at what they gain.",
        .reflective: "calm. Help them notice what they are after.",
        .sceptical: "unconvinced until shown otherwise.",
        .concise: "as few words as possible.",
    ]

    private static let strictness = [
        "Say yes to nearly any reason.",
        "Lean yes when there is some reason.",
        "Weigh the reason fairly.",
        "Lean no. The reason has to be concrete and timely.",
        "Say no unless it clearly cannot wait.",
    ]
}
