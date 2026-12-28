#if DEBUG
import Foundation

extension AppState {
    /// Launch with `-sampleData` to look around. Nothing is saved.
    static var sample: AppState {
        let now = Date.now, calendar = Calendar.current
        func app(_ id: String) -> GuardedApp { AppCatalog.app(id)! }
        var state = AppState()
        state.firstUse = calendar.date(byAdding: .day, value: -13, to: now)!
        state.rules = [
            Rule(name: "", kind: .limit(minutes: 30, shared: false), apps: [app("tiktok")]),
            Rule(name: "Social", kind: .limit(minutes: 60, shared: true), apps: [app("instagram"), app("snapchat")]),
            Rule(name: "Wind down", kind: .schedule(start: 22 * 60, end: 7 * 60), apps: [app("youtube"), app("reddit"), app("x")]),
        ]
        for (offset, minutes) in [71, 96, 84, 112, 60, 75, 38, 90, 120, 66, 81, 101, 59].enumerated() {
            let day = calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: now))!
            state.usage.append(UsageSpan(appID: "instagram", start: day + 60, end: min(now, day + 60 + Double(minutes) * 30)))
            state.usage.append(UsageSpan(appID: "tiktok", start: day + 7200, end: min(now, day + 7200 + Double(minutes) * 30)))
        }
        state.usage.removeAll { $0.end! <= $0.start }
        state.checkIns = [
            CheckIn(date: now - 86400, appName: "Instagram", reason: "Find tonight's address", outcome: .pass(minutes: 10)),
            CheckIn(date: now - 90000, appName: "TikTok", reason: "Bored", outcome: .hold),
        ]
        let plan = SessionPlan(name: "Deep work", focusMinutes: 45, appIDs: ["instagram", "tiktok"])
        state.pastSessions = [FocusSession(plan: plan, start: now - 90000, endedAt: now - 87300, completed: true)]
        state.presets = [plan]
        return state
    }
}
#endif
