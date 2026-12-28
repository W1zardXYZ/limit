import SwiftUI

@main
struct LimitApp: App {
    @State private var store = AppStore.shared

    init() {
        let rounded = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .largeTitle).withDesign(.rounded)!.withSymbolicTraits(.traitBold)!
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: UIFont(descriptor: rounded, size: 0)]
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(.sage)
        }
    }
}

struct RootView: View {
    enum Screen: Hashable { case today, limits, insights, gatekeeper, session }

    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var screen = Screen.today

    var body: some View {
        @Bindable var store = store
        TabView(selection: $screen) {
            Tab("Today", systemImage: "sun.horizon.fill", value: .today) { TodayView(screen: $screen) }
            Tab("Limits", systemImage: "square.grid.3x3.fill", value: .limits) { LimitsView() }
            Tab("Insights", systemImage: "chart.bar.xaxis", value: .insights) { InsightsView() }
            Tab("Gatekeeper", systemImage: "shield.fill", value: .gatekeeper) { GatekeeperView() }
            // The search role is what sets a tab apart from the others at the trailing edge.
            Tab("Session", systemImage: "timer", value: .session, role: .search) { SessionView() }
        }
        .fullScreenCover(item: $store.checkingIn) { StepInView(app: $0) }
        .alert("Something went wrong", isPresented: .init(get: { store.problem != nil }, set: { if !$0 { store.problem = nil } })) {
            Button("OK") {}
        } message: { Text(store.problem ?? "") }
        .onChange(of: scenePhase, initial: true) { if scenePhase == .active { store.refresh() } }
        .task(id: scenePhase) {
            while scenePhase == .active, !Task.isCancelled {
                try? await store.syncNow()
                try? await Task.sleep(for: .seconds(20))
            }
        }
        #if DEBUG
        .onAppear(perform: openRequestedScreen)
        #endif
    }

    #if DEBUG
    /// `-screen limits` opens a tab, `-checkIn instagram` a check-in.
    private func openRequestedScreen() {
        let names: [String: Screen] = ["today": .today, "limits": .limits, "insights": .insights, "gatekeeper": .gatekeeper, "session": .session]
        if let name = UserDefaults.standard.string(forKey: "screen"), let target = names[name] { screen = target }
        if let id = UserDefaults.standard.string(forKey: "checkIn") { store.checkingIn = store.state.app(id) }
    }
    #endif
}

/// Limit in front of an app: a breath if it is open, the Gatekeeper if it is closed.
private struct StepInView: View {
    var app: GuardedApp
    @Environment(AppStore.self) private var store
    /// Decided once, so granting time doesn't swap the screen while it closes.
    @State private var access: Access?

    var body: some View {
        Group {
            switch access {
            case .pause?: PauseView(app: app)
            case .closed(let reason)?: CheckInView(app: app, reason: reason)
            case .open?: CheckInView(app: app, reason: nil)
            case nil: Color.ink.ignoresSafeArea()
            }
        }
        .onAppear { if access == nil { access = store.access(for: app.id) } }
    }
}
