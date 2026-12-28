import Foundation

/// Routes a conversation to the model the user picked. It never switches on its own,
/// so messages only go where the user sent them.
struct Gatekeeper: Sendable {
    var settings: ModelSettings
    var profile: GatekeeperProfile
    var apiKey: String?

    /// One turn of a check-in: what the model says, within the user's strictness.
    func checkIn(_ app: GuardedApp, reason: BlockReason?, messages: [ChatMessage], state: AppState, now: Date) async throws -> Verdict {
        let today = state.checkIns.filter { Calendar.current.isDate($0.date, inSameDayAs: now) }
        let holds = today.count { $0.outcome == .hold }
        let pause = state.justEnded(app.id, at: now).map { "the \($0.minutes) minutes they gave themselves are over, and they want more" } ?? "they asked for a pause before it"
        return try await verdict(
            instructions: Prompt.checkIn(profile: profile, appName: app.name, boundary: reason?.boundary ?? pause,
                                         passesToday: today.count - holds, holdsToday: holds, messages: messages, now: now),
            messages: messages)
    }

    func verdict(instructions: String, messages: [ChatMessage]) async throws -> Verdict {
        let verdict = switch settings.source {
        case .onDevice: try await OnDeviceModel.verdict(instructions: instructions, messages: messages)
        case .server: try await server().verdict(model: settings.model, instructions: instructions, messages: messages)
        }
        return verdict.bounded(by: profile)
    }

    func chat(messages: [ChatMessage]) async throws -> String {
        let instructions = Prompt.chat(profile: profile, messages: messages, now: .now)
        return switch settings.source {
        case .onDevice: try await OnDeviceModel.chat(instructions: instructions, messages: messages)
        case .server: try await server().chat(model: settings.model, instructions: instructions, messages: messages)
        }
    }

    private func server() throws -> ServerModel { try ServerModel(address: settings.resolvedAddress, apiKey: apiKey) }
}
