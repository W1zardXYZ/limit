import SwiftUI

@main
struct LimitMacApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate

    var body: some Scene {
        MenuBarExtra("Limit", systemImage: "sun.horizon.fill") {
            MenuView().environment(delegate.limit).environment(delegate.limit.store).preferredColorScheme(.dark).tint(.sage)
        }
        .menuBarExtraStyle(.window)
        Window("Limit", id: "main") {
            MainView().environment(delegate.limit).environment(delegate.limit.store).preferredColorScheme(.dark).tint(.sage)
        }
        .defaultSize(width: 940, height: 760)
        // Only by itself the first time. Later it opens from the menu bar.
        .defaultLaunchBehavior(UserDefaults.standard.bool(forKey: "wasOpened") ? .suppressed : .presented)
    }

    @MainActor final class Delegate: NSObject, NSApplicationDelegate {
        let limit = Limit()
        func applicationDidFinishLaunching(_: Notification) { limit.start() }
        func applicationWillTerminate(_: Notification) { limit.quit() }
        func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { false }
    }
}

/// How things stand, as a landscape.
private struct Banner: View {
    @Environment(Limit.self) private var limit

    var body: some View {
        let services = limit.status?.services ?? [], isClosed = services.contains { $0.access == .closed }, isTimed = services.contains { $0.end != nil && $0.isOpen() }
        Scenery(time: isClosed ? .night : isTimed ? .day : .dawn, rise: isTimed ? 1 : 0.5, framing: .banner)
            .overlay(alignment: .topLeading) {
                Text("Limit").font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundStyle(isClosed ? Color.cream : .hex(0x143B38)).padding(.horizontal, 24).padding(.top, 12)
            }
    }
}

/// Everything guarded, and how long it is open.
private struct Services: View {
    @Environment(Limit.self) private var limit

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(spacing: 8) {
                ForEach(limit.status?.services ?? []) { service in
                    HStack {
                        Text(service.name)
                        Spacer()
                        if service.isOpen(at: context.date), let end = service.end {
                            Text(Format.timer(end.timeIntervalSince(context.date))).monospacedDigit().foregroundStyle(.sage)
                            Button("Close now") { Task { await limit.send { try await $0.leave(service.id) } } }.controlSize(.small)
                        } else {
                            Text(service.access == .closed ? "Closed" : service.isOpen(at: context.date) ? "Open" : "Pause first").foregroundStyle(service.access == .closed ? .coral : .secondary)
                        }
                    }
                }
            }
        }
    }
}

struct MenuView: View {
    @Environment(Limit.self) private var limit
    @Environment(AppStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @State private var minutes = 45

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Banner().frame(height: 110).clipped()
            VStack(alignment: .leading, spacing: 14) {
                if let problem = limit.problem { Text(problem).foregroundStyle(.coral).fixedSize(horizontal: false, vertical: true) }
                if limit.status?.services.isEmpty == true { Text("Nothing is guarded yet. Open Limit and add a rule.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                Services()
                if let session = store.state.session {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        LabeledContent("\(session.plan.name) is running", value: Format.timer(session.plannedEnd(at: context.date).timeIntervalSince(context.date))).monospacedDigit()
                    }
                } else if limit.status?.services.isEmpty == false {
                    HStack {
                        Stepper("Focus for \(minutes) min", value: $minutes, in: 5...180, step: 5)
                        Spacer()
                        Button("Start") { store.startSession(SessionPlan(name: "Focus", focusMinutes: minutes, appIDs: Set(store.state.guardedApps.map(\.id)))) }
                    }
                }
                Divider()
                HStack {
                    Button("Open Limit") { openWindow(id: "main"); NSApp.activate() }
                    Spacer()
                    Button("Quit") { NSApp.terminate(nil) }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 14)
        }
        .frame(width: 320)
        .background(Color.ink)
        .task { await limit.refresh() }
    }
}

/// The same areas as on the iPhone, and what only this Mac needs.
struct MainView: View {
    @Environment(Limit.self) private var limit
    @Environment(AppStore.self) private var store
    @State private var screen = Screen(rawValue: UserDefaults.standard.string(forKey: "screen") ?? "") ?? .today

    var body: some View {
        @Bindable var store = store
        TabView(selection: $screen) {
            Tab("Today", systemImage: "sun.horizon.fill", value: .today) { connected { TodayView(screen: $screen) } }
            Tab("Limits", systemImage: "square.grid.3x3.fill", value: .limits) { connected { LimitsView() } }
            Tab("Insights", systemImage: "chart.bar.xaxis", value: .insights) { connected { InsightsView() } }
            Tab("Gatekeeper", systemImage: "shield.fill", value: .gatekeeper) { connected { GatekeeperView() } }
            Tab("Session", systemImage: "timer", value: .session) { connected { SessionView() } }
            Tab("This Mac", systemImage: "laptopcomputer", value: .thisMac) { NavigationStack { ThisMacView() } }
        }
        .tabViewStyle(.sidebarAdaptable)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .frame(minWidth: 720, minHeight: 560)
        .containerBackground(Color.ink, for: .window)
        .sheet(item: $store.checkingIn) { CheckInView(app: $0, reason: store.blockReason(for: $0.id)).sheetSize(height: 620) }
        .alert("Something went wrong", isPresented: .init(get: { store.problem != nil }, set: { if !$0 { store.problem = nil } })) {
            Button("OK") {}
        } message: { Text(store.problem ?? "") }
        .onAppear { UserDefaults.standard.set(true, forKey: "wasOpened") }
    }

    /// Nothing can be changed before the server has said what there is.
    @ViewBuilder
    private func connected(@ViewBuilder content: () -> some View) -> some View {
        if store.sync?.lastSync != nil { content() } else {
            VStack(spacing: 14) {
                if let problem = limit.problem {
                    Text(problem).multilineTextAlignment(.center)
                    Button("Open This Mac") { screen = .thisMac }
                } else { ProgressView("Connecting") }
            }
            .frame(maxWidth: 420).screenBackground()
        }
    }
}

private struct ThisMacView: View {
    @Environment(Limit.self) private var limit
    @State private var windowsAllowed = Accessibility.isAllowed
    @State private var permissions: [Browser: Browser.Permission] = [:]
    @State private var code: String?
    @State private var usesOther = false
    @State private var address = ""
    @State private var otherCode = ""
    @State private var problem: String?

    var body: some View {
        @Bindable var limit = limit
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                section("Server") {
                    row(limit.runsServer ? "On this Mac" : limit.client?.address ?? "Not connected", detail: limit.problem ?? (limit.status == nil ? "Starting…" : "Running")) {
                        if limit.runsServer { Button("Use another…") { usesOther = true } } else if LocalServer.isIncluded { Button("Use this Mac") { Task { await limit.useThisMac() } } }
                    }
                    if limit.status != nil {
                        row(code.map { "\($0.prefix(3)) \($0.suffix(3))" } ?? "Add a browser or device", detail: code == nil ? "Shows a code to enter there." : "Valid for 10 minutes, with the address \(limit.client?.address ?? "").") {
                            Button(code == nil ? "Get a code" : "New code") { Task { do { code = try await limit.client?.invite().code } catch { problem = error.localizedDescription } } }
                        }
                    }
                }
                if limit.status != nil { section("Log") { row("What happened", detail: "Passes, sessions and changes on all your devices.") { NavigationLink("Open") { LogView() } } } }
                section("Browsers") {
                    ForEach(Browser.installed) { browser in
                        row(browser.name, detail: detail(permissions[browser])) {
                            switch permissions[browser] {
                            case .allowed?: Image(systemName: "checkmark.circle.fill").foregroundStyle(.sage).accessibilityLabel("Allowed")
                            case .denied?: Button("Open Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!) }
                            case .notRunning?: Button("Open") { open(browser) }
                            default: Button("Allow") { Task { permissions[browser] = await browser.permission(asking: true) } }
                            }
                        }
                    }
                    Text("Limit looks at the address of the front tab and covers guarded sites where the extension is missing or switched off. Addresses never leave this Mac.").font(.callout).foregroundStyle(.secondary)
                }
                section("Apps") {
                    row("Fit covers and close windows", detail: windowsAllowed ? "Allowed" : "Covers then fit a browser's page exactly, and their buttons can close and minimize windows. Without it the buttons hide the app.") {
                        if windowsAllowed { Image(systemName: "checkmark.circle.fill").foregroundStyle(.sage).accessibilityLabel("Allowed") } else { Button("Allow") { Accessibility.askPermission() } }
                    }
                }
                section("Start") { Toggle(isOn: $limit.opensAtLogin) { Text("Open Limit at login").frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch) }
                if let problem { Text(problem).foregroundStyle(.coral) }
                #if FILTER
                FilterSection()
                #endif
            }
            .padding(24).frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .screenBackground()
        .navigationTitle("This Mac")
        .task {
            // Answers given in System Settings and browsers opened meanwhile show up by themselves.
            while !Task.isCancelled {
                windowsAllowed = Accessibility.isAllowed
                for browser in Browser.installed { permissions[browser] = await browser.permission(asking: false) }
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .sheet(isPresented: $usesOther) { otherServer }
    }

    private var otherServer: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Use another server").font(.system(.title2, design: .rounded, weight: .bold))
            Text("If it has no rules yet, yours and your history are copied there. Your browsers and other devices have to be connected to it once, too.").foregroundStyle(.secondary)
            TextField("Address", text: $address, prompt: Text(verbatim: "https://limit.example.com"))
            TextField("Code", text: $otherCode, prompt: Text("Six digits, from its log or “Add a device”"))
            if let problem { Text(problem).foregroundStyle(.coral) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { usesOther = false; problem = nil }.keyboardShortcut(.cancelAction)
                Button("Connect") {
                    Task { do { try await limit.connect(to: address, code: otherCode); usesOther = false; problem = nil } catch { problem = error.localizedDescription } }
                }
                .keyboardShortcut(.defaultAction).disabled(address.isEmpty || otherCode.isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder).padding(24).frame(width: 400)
    }

    private func detail(_ permission: Browser.Permission?) -> String {
        switch permission {
        case .allowed?: "Covered"
        case .denied?: "Not allowed. Switch it on for Limit under Automation."
        case .notRunning?: "Open it once to allow this."
        default: "macOS asks once whether Limit may do this."
        }
    }

    private func open(_ browser: Browser) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: title)
            VStack(alignment: .leading, spacing: 14, content: content).card()
        }
    }

    private func row(_ title: String, detail: String, @ViewBuilder button: () -> some View) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(.headline, design: .rounded)).textSelection(.enabled)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            button()
        }
    }
}

#if FILTER
private struct FilterSection: View {
    @Environment(Limit.self) private var limit
    @State private var filter = Filter()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Traffic filter")
            HStack {
                Text(filter.message ?? (filter.isOn ? "Closes guarded sites in every browser and app." : "Off"))
                Spacer()
                Button(filter.isOn ? "Update" : "Turn on") { Task { if let client = limit.client { await filter.turnOn(server: client.address, key: client.key) } } }.disabled(filter.isBusy || limit.client == nil)
            }
            .card()
        }
        .task { _ = await filter.load() }
    }
}
#endif
