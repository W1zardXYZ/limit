#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

/// An app the user wants a boundary around.
/// Screen Time builds identify it by an opaque system token; Shortcuts builds by name and URL scheme.
struct GuardedApp: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var urlScheme: String?
    var tokenData: Data?

    init(id: String, name: String, urlScheme: String? = nil) {
        self.id = id
        self.name = name
        self.urlScheme = urlScheme
    }

    init(tokenData: Data, name: String?) {
        id = SHA256.hash(data: tokenData).prefix(8).map { String(format: "%02x", $0) }.joined()
        self.name = name ?? "this app"
        self.tokenData = tokenData
    }
}

/// A daily limit, a protected block of hours, or just a pause before opening.
struct Rule: Codable, Hashable, Identifiable, Sendable {
    enum Kind: Codable, Hashable, Sendable {
        case limit(minutes: Int, shared: Bool)
        /// Minutes after midnight. `end < start` runs past midnight.
        case schedule(start: Int, end: Int)
        /// Never closed, but opening it takes a breath first. Limits and schedules include that pause.
        case pause
    }

    var id = UUID()
    var name = ""
    var kind: Kind
    var apps: [GuardedApp] = []
    /// `Calendar` weekdays, 1 = Sunday.
    var days: Set<Int> = Set(1...7)

    var isLimit: Bool { if case .limit = kind { true } else { false } }
    var isSchedule: Bool { if case .schedule = kind { true } else { false } }
}

struct Pass: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    /// `nil` opens every app: an Emergency Pass.
    var appID: String?
    var start: Date
    var end: Date
    /// What was granted. `end` moves when the user stops early.
    var minutes: Int?
    var isEmergency: Bool { appID == nil }
}

/// Time the user gave themselves after the pause, for an app that isn't closed. It doesn't get past a limit or schedule.
struct Visit: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var appID: String
    var start: Date
    var end: Date
    /// What was chosen. `end` moves when the user stops early.
    var minutes: Int?
    /// Given when the time before it had just run out.
    var reason: String?
}

struct Hold: Codable, Hashable, Identifiable, Sendable {
    var appID: String
    var end: Date
    var id: String { appID }
}

struct CheckIn: Codable, Hashable, Identifiable, Sendable {
    enum Outcome: Codable, Hashable, Sendable { case pass(minutes: Int), hold }
    var id = UUID()
    var date: Date
    var appName: String
    var reason: String
    var outcome: Outcome
}

struct UsageSpan: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var appID: String
    var start: Date
    var end: Date?
}

struct SessionPlan: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name = "Focus"
    var focusMinutes = 25
    /// 0 is a regular session; anything else is Pomodoro.
    var breakMinutes = 0
    var rounds = 1
    var appIDs: Set<String> = []

    var isPomodoro: Bool { breakMinutes > 0 }

    /// Focus and break lengths in order. There is no break after the last round.
    var phases: [(isBreak: Bool, length: TimeInterval)] {
        guard isPomodoro else { return [(false, Double(focusMinutes) * 60)] }
        return (0..<rounds).flatMap { round in
            let focus = (isBreak: false, length: Double(focusMinutes) * 60)
            return round == rounds - 1 ? [focus] : [focus, (isBreak: true, length: Double(breakMinutes) * 60)]
        }
    }

    var totalLength: TimeInterval { phases.reduce(0) { $0 + $1.length } }
}

struct FocusSession: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var plan: SessionPlan
    var start: Date
    var pausedAt: Date?
    var pausedTotal: TimeInterval = 0
    var endedAt: Date?
    var completed = false

    struct Phase: Equatable { var isBreak: Bool; var index: Int; var remaining: TimeInterval; var length: TimeInterval }

    func elapsed(at now: Date) -> TimeInterval {
        max(0, (pausedAt ?? now).timeIntervalSince(start) - pausedTotal)
    }

    func phase(at now: Date) -> Phase? {
        var left = elapsed(at: now)
        for (index, phase) in plan.phases.enumerated() {
            if left < phase.length {
                return Phase(isBreak: phase.isBreak, index: index, remaining: phase.length - left, length: phase.length)
            }
            left -= phase.length
        }
        return nil
    }

    func plannedEnd(at now: Date) -> Date { now + max(0, plan.totalLength - elapsed(at: now)) }

    /// Pausing keeps apps closed, otherwise pause would be a way out. Breaks open them.
    func blocks(_ appID: String, at now: Date) -> Bool {
        guard plan.appIDs.contains(appID), let phase = phase(at: now) else { return false }
        return !phase.isBreak
    }
}

struct GatekeeperProfile: Codable, Hashable, Sendable {
    enum Personality: String, Codable, CaseIterable, Identifiable, Sendable {
        case gentle, blunt, playful, witty, encouraging, reflective, sceptical, concise
        var id: Self { self }
        var title: String { rawValue.capitalized }
    }

    var name = "Gatekeeper"
    var personality = Personality.gentle
    /// 1 (lenient) to 5 (very firm).
    var strictness = 3
    var instructions = ""
    var memory: [String] = []
    /// The user's own version of the starting prompt, `nil` for the one Limit comes with.
    var prompt: String?

    static let strictnessTitles = ["Lenient", "Open to reason", "Balanced", "Firm", "Very firm"]
    var strictnessTitle: String { Self.strictnessTitles[strictness - 1] }
    /// Enforced in code, whatever the model says.
    var longestPass: Int { [60, 45, 30, 15, 10][strictness - 1] }
}

struct ModelSettings: Codable, Hashable, Sendable {
    enum Source: String, Codable, Sendable { case onDevice, server }
    enum ServerKind: String, Codable, CaseIterable, Identifiable, Sendable {
        case openRouter, ollama, lmStudio, custom
        var id: Self { self }
        var title: String { switch self { case .openRouter: "OpenRouter"; case .ollama: "Ollama"; case .lmStudio: "LM Studio"; case .custom: "Other" } }
        var exampleAddress: String {
            switch self {
            case .openRouter: ModelSettings.openRouter
            case .ollama: "http://my-mac.local:11434"
            case .lmStudio: "http://my-mac.local:1234"
            case .custom: "https://ai.example.com/v1"
            }
        }
    }

    var source = Source.onDevice
    var serverKind = ServerKind.ollama
    var address = ""
    var model = ""

    static let openRouter = "https://openrouter.ai/api/v1"
    /// Where the messages go. OpenRouter is always in the same place, whatever was typed for another server.
    var resolvedAddress: String { serverKind == .openRouter ? Self.openRouter : address }
}

/// How YouTube looks in a browser with the extension.
struct VideoSettings: Codable, Hashable, Sendable {
    var hidesShorts = true
    /// Hides videos that would run past the end of the visit.
    var hidesWhatDoesNotFit = true
    /// Longer videos are never shown.
    var longestMinutes: Int?
    /// Shorter videos are never shown. Catches Shorts in landscape.
    var shortestSeconds: Int?
    /// Optional, like everything added later, so files and devices from before still work.
    var onlySubscriptions: Bool?
}

/// What the user added to something Limit knows, or all there is about a site or app of their own.
struct Addition: Codable, Hashable, Identifiable, Sendable {
    /// The same as the `GuardedApp` it belongs to.
    var id: String
    var name: String
    var sites: [String] = []
    /// By name, as the Mac shows it, or by bundle identifier.
    var macApps: [String] = []

    /// What people type or paste, as a domain with an optional path: `https://www.example.com/fun/?a=1` becomes `example.com/fun`.
    /// `nil` if it isn't an address. The browser extension does the same in `sites.js`.
    static func site(from typed: String) -> String? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: text.contains("://") ? text : "https://" + text), ["http", "https"].contains(parts.scheme?.lowercased()), var host = parts.host?.lowercased() else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count > 1, labels.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") } }) else { return nil }
        let path = parts.percentEncodedPath.trimmingCharacters(in: ["/"]), site = path.isEmpty ? host : "\(host)/\(path)"
        return site.count <= 200 ? site : nil
    }

    /// Every device sends its own version, so the limits are kept here.
    var cleaned: Addition {
        func unique(_ all: [String], _ most: Int) -> [String] { var seen = Set<String>(); return Array(all.filter { seen.insert($0.lowercased()).inserted }.prefix(most)) }
        let apps = macApps.map { String($0.filter { !$0.isNewline }.trimmingCharacters(in: .whitespaces).prefix(80)) }.filter { !$0.isEmpty }
        return Addition(id: id, name: String(name.filter { !$0.isNewline }.trimmingCharacters(in: .whitespaces).prefix(40)), sites: unique(sites.compactMap(Self.site), 30), macApps: unique(apps, 20))
    }
}

struct AppState: Codable, Sendable {
    var firstUse = Date()
    var rules: [Rule] = []
    var passes: [Pass] = []
    var visits: [Visit] = []
    var holds: [Hold] = []
    var checkIns: [CheckIn] = []
    var usage: [UsageSpan] = []
    var session: FocusSession?
    var pastSessions: [FocusSession] = []
    var presets: [SessionPlan] = []
    var gatekeeper = GatekeeperProfile()
    var model = ModelSettings()
    /// Length of the breathing pause. 0 turns it off.
    var pauseSeconds = 10
    var video = VideoSettings()
    /// What the user would rather do. Suggested when time is up.
    var ideas: [String]?
    /// Whether more time right after a visit needs the Gatekeeper, or just a reason.
    var extraTimeNeedsGatekeeper: Bool?
    var additions: [Addition]?
}
