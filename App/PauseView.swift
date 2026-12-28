import SwiftUI

/// The pause on the iPhone and iPad.
struct PauseView: View {
    var app: GuardedApp
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var asksGatekeeper = false

    var body: some View {
        PauseFlow(name: app.name, pauseSeconds: store.state.pauseSeconds, minutesLeft: minutesLeft, ended: store.state.justEnded(app.id, at: .now)?.minutes,
                  suggestions: store.state.ideas ?? [], isInFront: scenePhase == .active, open: { minutes, reason in
            store.update { $0.visit(app.id, minutes: minutes, reason: reason, at: .now) }
            dismiss()
            if let scheme = app.urlScheme, let url = URL(string: scheme) { openURL(url) }
        }, leave: { dismiss() }, askGatekeeper: store.state.extraTimeNeedsGatekeeper == true ? { asksGatekeeper = true } : nil)
        .fullScreenCover(isPresented: $asksGatekeeper, onDismiss: { dismiss() }) { CheckInView(app: app, reason: nil) }
    }

    private var minutesLeft: Int? {
        #if SCREEN_TIME
        nil // Screen Time keeps the count and closes the app when it's used up.
        #else
        store.state.timeLeft(for: app.id, at: .now).map { Int($0 / 60) }
        #endif
    }
}
