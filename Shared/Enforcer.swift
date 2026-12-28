#if SCREEN_TIME
import DeviceActivity
import Foundation
import ManagedSettings

/// What the Screen Time extensions report back to the app.
enum Signals {
    private static var defaults: UserDefaults { UserDefaults(suiteName: Storage.appGroup) ?? .standard }

    static func reached(on date: Date = .now) -> Set<String> {
        let all = defaults.dictionary(forKey: "reached") as? [String: String] ?? [:]
        return Set(all.filter { $0.value == localDay(date) }.keys)
    }

    static func markReached(_ key: String, on date: Date = .now) {
        var all = (defaults.dictionary(forKey: "reached") as? [String: String] ?? [:]).filter { $0.value == localDay(date) }
        all[key] = localDay(date)
        defaults.set(all, forKey: "reached")
    }

    static var pendingCheckIn: String? {
        get { defaults.string(forKey: "pendingCheckIn") }
        set { defaults.set(newValue, forKey: "pendingCheckIn") }
    }

    private static func localDay(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year!)-\(parts.month!)-\(parts.day!)"
    }
}

/// Turns `AppState` into Screen Time shields and wake-ups.
enum Enforcer {
    private static var wake: DeviceActivityName { .init("wake") }
    /// DeviceActivity refuses intervals shorter than this.
    private static let shortestInterval: TimeInterval = 15 * 60

    static func apply(_ state: AppState, now: Date = .now) {
        let reached = Signals.reached(on: now)
        let blocked = state.guardedApps.filter { app in
            if case .open = state.access(for: app.id, at: now, reached: reached) { false } else { true }
        }.compactMap(\.token)
        ManagedSettingsStore().shield.applications = blocked.isEmpty ? nil : Set(blocked)
        scheduleWake(state, now: now)
    }

    /// Call when rules change.
    static func monitor(_ rules: [Rule]) throws {
        let center = DeviceActivityCenter()
        center.stopMonitoring(center.activities.filter { $0 != wake })
        for rule in rules where !rule.apps.isEmpty {
            switch rule.kind {
            case .pause: break // The shield is always up, nothing to wait for.
            case .schedule(let start, let end):
                try center.startMonitoring(.init(rule.id.uuidString), during: .init(intervalStart: clock(start), intervalEnd: clock(end), repeats: true))
            case .limit(let minutes, let shared):
                var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
                for group in shared ? [rule.apps] : rule.apps.map({ [$0] }) {
                    events[.init(rule.limitKey(appID: group[0].id))] = DeviceActivityEvent(
                        applications: Set(group.compactMap(\.token)), threshold: DateComponents(minute: minutes), includesPastActivity: true)
                }
                try center.startMonitoring(.init(rule.id.uuidString), during: .init(
                    intervalStart: DateComponents(hour: 0, minute: 0), intervalEnd: DateComponents(hour: 23, minute: 59, second: 59), repeats: true), events: events)
            }
        }
    }

    /// A pass can be shorter than the shortest interval, so the interval's end warning marks the real moment.
    private static func scheduleWake(_ state: AppState, now: Date) {
        let center = DeviceActivityCenter()
        guard let next = state.nextTransition(after: now) else { return center.stopMonitoring([wake]) }
        let end = max(next, now + shortestInterval + 5)
        let full: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
        let calendar = Calendar.current
        let early = Int(end.timeIntervalSince(next))
        try? center.startMonitoring(wake, during: .init(
            intervalStart: calendar.dateComponents(full, from: now), intervalEnd: calendar.dateComponents(full, from: end), repeats: false,
            warningTime: early > 0 ? DateComponents(minute: early / 60, second: early % 60) : nil))
    }

    private static func clock(_ minutes: Int) -> DateComponents { DateComponents(hour: minutes / 60, minute: minutes % 60) }
}

extension GuardedApp {
    var token: ApplicationToken? { tokenData.flatMap { try? JSONDecoder().decode(ApplicationToken.self, from: $0) } }

    init?(_ token: ApplicationToken, name: String? = nil) {
        guard let data = try? JSONEncoder().encode(token) else { return nil }
        self.init(tokenData: data, name: name)
    }
}
#endif
