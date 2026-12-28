import Foundation
import Observation
import UserNotifications
#if SCREEN_TIME
import DeviceActivity
import FamilyControls
import SwiftUI // brings in the usage segments of DeviceActivityData
#endif

@MainActor @Observable
final class AppStore {
    static let shared = AppStore()

    private(set) var state: AppState
    /// The app whose check-in is on screen.
    var checkingIn: GuardedApp?
    var problem: String?
    /// `nil` until this device is connected to a server.
    private(set) var sync = SyncSettings.load()
    private var isSyncing = false
    /// Called when the server has taken a change.
    @ObservationIgnored var hasSent: (() -> Void)?
    #if SCREEN_TIME
    /// Daily totals read from Screen Time, when the user allowed that.
    private(set) var screenTime: [Date: TimeInterval] = [:]
    #endif

    private let fileURL: URL?

    init(state: AppState? = nil) {
        #if DEBUG
        let sample = state ?? (ProcessInfo.processInfo.arguments.contains("-sampleData") ? .sample : nil)
        #else
        let sample = state
        #endif
        fileURL = sample == nil ? Storage.fileURL : nil
        if sample != nil { sync = nil }
        self.state = sample ?? Storage.loadOrStartFresh()
        if fileURL != nil, !FileManager.default.fileExists(atPath: Storage.fileURL.path) {
            self.state.model.source = OnDeviceModel.problem == nil ? .onDevice : .server
            save()
        }
    }

    func update(_ change: (inout AppState) -> Void) {
        let old = state
        change(&state)
        if sync != nil, let change = Change(from: old, to: state) {
            sync?.waiting.append(change)
            Task { try? await syncNow() }
        }
        stateChanged(from: old)
    }

    private func stateChanged(from old: AppState) {
        save()
        #if SCREEN_TIME
        if old.rules != state.rules {
            do { try Enforcer.monitor(state.rules) } catch { problem = "Screen Time couldn't watch this rule. \(error.localizedDescription)" }
        }
        Enforcer.apply(state)
        #endif
    }

    private func save() {
        guard let fileURL else { return }
        do { try Storage.save(state, to: fileURL) } catch { problem = "Your changes couldn't be saved. \(error.localizedDescription)" }
    }

    // MARK: Other devices

    /// Merges what is on this device into the server. Settings that can't be merged come from the server, unless it is new.
    /// A six-digit code is exchanged for a key first.
    func connect(to address: String, key: String) async throws {
        let address = try SyncClient.address(from: address), digits = key.filter { !$0.isWhitespace }
        let key = digits.count == 6 && digits.allSatisfy(\.isNumber) ? try await SyncClient.pair(code: digits, at: address) : key
        let reply = try await SyncClient.send([], to: address, key: key)
        guard Keychain.store(key, as: .deviceKey) else { throw CocoaError(.fileWriteUnknown) }
        let mine = Change(from: AppState(), to: state).map { reply.revision == 0 ? $0 : $0.listsOnly }
        sync = SyncSettings(address: address, waiting: mine.map { [$0] } ?? [])
        try await syncNow()
    }

    /// A code that connects one more device.
    func invite() async throws -> SyncClient.Invite {
        guard let sync, let key = sync.key else { throw SyncClient.SyncError.unknownKey }
        return try await SyncClient.invite(at: sync.address, key: key)
    }

    func log() async throws -> [LogEntry] {
        guard let sync, let key = sync.key else { throw SyncClient.SyncError.unknownKey }
        return try await SyncClient.log(at: sync.address, key: key)
    }

    /// Shows what a server has, without anything of its own to add: the Mac, next to its server.
    func follow(_ address: String) {
        guard sync?.address != address else { return }
        (sync, state) = (SyncSettings(address: address), AppState())
    }

    func disconnect() {
        sync = nil
        guard fileURL != nil else { return }
        Keychain.store("", as: .deviceKey)
        try? SyncSettings.save(nil)
    }

    func syncNow(timeout: TimeInterval = 10) async throws {
        guard let current = sync, let key = current.key, !isSyncing else { return }
        isSyncing = true
        var isDone = false
        defer {
            isSyncing = false
            // Changed again while this one was on its way.
            if isDone, sync?.waiting.isEmpty == false { Task { try? await syncNow() } }
        }
        remember(sync)
        let reply = try await SyncClient.send(current.waiting, to: current.address, key: key, timeout: timeout)
        guard sync?.address == current.address else { return }
        isDone = true
        sync?.waiting.removeFirst(current.waiting.count)
        sync?.lastSync = .now
        remember(sync)
        let old = state
        var next = reply.state
        (next.model, next.firstUse) = (old.model, min(old.firstUse, next.firstUse))
        for change in sync?.waiting ?? [] { next.apply(change) }
        state = next
        stateChanged(from: old)
        if !current.waiting.isEmpty { hasSent?() }
    }

    /// Whether the Gatekeeper answers on this device. Not on the Mac, where the server always does.
    var answersHere: Bool {
        get { sync.map { $0.answersHere ?? false } ?? true }
        set { sync?.answersHere = newValue; remember(sync) }
    }

    /// Only where the state is kept in a file as well.
    private func remember(_ sync: SyncSettings?) {
        if fileURL != nil { try? SyncSettings.save(sync) }
    }

    func access(for appID: String, at now: Date = .now) -> Access {
        #if SCREEN_TIME
        state.access(for: appID, at: now, reached: Signals.reached(on: now))
        #else
        state.access(for: appID, at: now)
        #endif
    }

    func isLocked(_ rule: Rule) -> Bool {
        #if SCREEN_TIME
        state.isLocked(rule, at: .now, reached: Signals.reached())
        #else
        state.isLocked(rule, at: .now)
        #endif
    }

    func blockReason(for appID: String, at now: Date = .now) -> BlockReason? {
        #if SCREEN_TIME
        state.blockReason(for: appID, at: now, reached: Signals.reached(on: now))
        #else
        state.blockReason(for: appID, at: now)
        #endif
    }

    /// Called whenever the app comes to the front.
    func refresh() {
        let now = Date.now
        if let session = state.session, session.phase(at: now) == nil { update { $0.settle(at: now) } }
        #if SCREEN_TIME
        Enforcer.apply(state)
        if let id = Signals.pendingCheckIn, let app = state.app(id) { checkingIn = app }
        Signals.pendingCheckIn = nil
        Task { await loadScreenTime() }
        #endif
    }

    // MARK: Passes

    func startPass(for app: GuardedApp, minutes: Int, reason: String) -> Pass {
        let now = Date.now
        update { $0.grantPass(app, minutes: minutes, reason: reason, at: now) }
        let pass = state.passes.last!
        Reminders.schedule(.passEnd, at: pass.end, title: "Your Pass is up", body: "Time to close \(app.name).")
        return pass
    }

    func hold(_ app: GuardedApp, reason: String) {
        update { $0.hold(app, reason: reason, at: .now) }
    }

    func startEmergencyPass(hours: Double) {
        update { $0.passes.append(Pass(appID: nil, start: .now, end: .now + hours * 3600)) }
    }

    func endVisit(_ visit: Visit) {
        update { state in
            if let index = state.visits.firstIndex(where: { $0.id == visit.id }) { state.visits[index].end = .now }
        }
        Reminders.cancel(.limitReached)
    }

    func endPass(_ pass: Pass) {
        update { state in
            if let index = state.passes.firstIndex(where: { $0.id == pass.id }) { state.passes[index].end = .now }
        }
        Reminders.cancel(.passEnd)
    }

    // MARK: Sessions

    func startSession(_ plan: SessionPlan) {
        update { $0.session = FocusSession(plan: plan, start: .now) }
        scheduleSessionEnd()
    }

    func togglePause() {
        update { state in
            guard var session = state.session else { return }
            if let pausedAt = session.pausedAt {
                session.pausedTotal += Date.now.timeIntervalSince(pausedAt)
                session.pausedAt = nil
            } else {
                session.pausedAt = .now
            }
            state.session = session
        }
        scheduleSessionEnd()
    }

    func endSessionEarly() {
        update { state in
            guard var session = state.session else { return }
            session.endedAt = .now
            state.pastSessions.append(session)
            state.session = nil
        }
        Reminders.cancel(.sessionEnd)
    }

    private func scheduleSessionEnd() {
        guard let session = state.session, session.pausedAt == nil else { return Reminders.cancel(.sessionEnd) }
        Reminders.schedule(.sessionEnd, at: session.plannedEnd(at: .now), title: "Session complete", body: "\(session.plan.focusMinutes * session.plan.rounds) minutes, all yours.")
    }

    // MARK: Shortcuts automations

    /// Returns whether the app may stay open.
    func appOpened(_ app: GuardedApp) -> Bool {
        let now = Date.now
        guard case .open(let until) = access(for: app.id, at: now) else {
            checkingIn = app
            return false
        }
        update { $0.appOpened(app.id, at: now) }
        if state.activePass(for: app.id, at: now) == nil, let until {
            let visit = state.activeVisit(for: app.id, at: now)
            Reminders.schedule(.limitReached, at: until, title: visit?.minutes.map { "That's your \($0) minutes" } ?? "Time's up",
                               body: state.ideas?.randomElement().map { "How about this instead: \($0)" } ?? "This is where you wanted to stop \(app.name).")
        }
        return true
    }

    func appClosed(_ app: GuardedApp) {
        update { $0.appClosed(app.id, at: .now) }
        Reminders.cancel(.limitReached)
    }

    // MARK: Usage

    func usage(on day: DateInterval) -> TimeInterval {
        #if SCREEN_TIME
        screenTime.reduce(0) { day.start <= $1.key && $1.key < day.end ? $0 + $1.value : $0 }
        #else
        state.usage(in: day, now: .now)
        #endif
    }

    #if SCREEN_TIME
    private func loadScreenTime() async {
        guard AuthorizationCenter.shared.authorizationStatus == .approvedWithDataAccess else { return }
        let range = DateInterval(start: Calendar.current.date(byAdding: .year, value: -1, to: .now)!, end: .now)
        let filter = DeviceActivityFilter(segment: .daily(during: range), applications: Set(state.guardedApps.compactMap(\.token)))
        var totals: [Date: TimeInterval] = [:]
        do {
            for try await data in DeviceActivityData.activityData(filteredBy: filter) {
                for await segment in data.activitySegments { totals[segment.dateInterval.start, default: 0] += segment.totalActivityDuration }
                break
            }
            screenTime = totals
        } catch {}
    }
    #endif
}

enum Reminders: String {
    case passEnd, sessionEnd, limitReached

    static func askPermission() {
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    static func schedule(_ kind: Reminders, at date: Date, title: String, body: String) {
        guard date.timeIntervalSinceNow > 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: date.timeIntervalSinceNow, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: kind.rawValue, content: content, trigger: trigger))
    }

    static func cancel(_ kind: Reminders) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [kind.rawValue])
    }
}
