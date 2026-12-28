#if !SCREEN_TIME
import AppIntents

/// Without Apple's Family Controls entitlement, a Shortcuts automation ("When Instagram is opened")
/// runs these actions, and Limit steps in front of the app.
struct GuardedAppEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Guarded App"
    static let defaultQuery = GuardedAppQuery()
    var id: String
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct GuardedAppQuery: EntityQuery {
    @MainActor func entities(for identifiers: [String]) async throws -> [GuardedAppEntity] {
        identifiers.compactMap { id in (AppStore.shared.state.app(id) ?? AppCatalog.app(id)).map { GuardedAppEntity(id: $0.id, name: $0.name) } }
    }

    @MainActor func suggestedEntities() async throws -> [GuardedAppEntity] {
        AppStore.shared.state.guardedApps.map { GuardedAppEntity(id: $0.id, name: $0.name) }
    }
}

struct AppOpenedIntent: AppIntent {
    static let title: LocalizedStringResource = "Guard App"
    static let description = IntentDescription("Run this when an app is opened. Limit steps in if the app is closed for now.")
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]

    @Parameter(title: "App") var app: GuardedAppEntity
    static var parameterSummary: some ParameterSummary { Summary("Guard \(\.$app)") }

    @MainActor func perform() async throws -> some IntentResult {
        let store = AppStore.shared
        // Another device may have started a session or used up the time. Without an answer, what is known here decides.
        try? await store.syncNow(timeout: 2)
        if let guarded = store.state.app(app.id), !store.appOpened(guarded) {
            try await continueInForeground(alwaysConfirm: false)
        }
        return .result()
    }
}

struct AppClosedIntent: AppIntent {
    static let title: LocalizedStringResource = "App Was Closed"
    static let description = IntentDescription("Run this when an app is closed, so Limit can count the time.")
    static let supportedModes: IntentModes = .background

    @Parameter(title: "App") var app: GuardedAppEntity
    static var parameterSummary: some ParameterSummary { Summary("\(\.$app) was closed") }

    @MainActor func perform() async throws -> some IntentResult {
        if let guarded = AppStore.shared.state.app(app.id) { AppStore.shared.appClosed(guarded) }
        return .result()
    }
}
#endif
