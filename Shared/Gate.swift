import Foundation

enum BlockReason: Equatable, Sendable {
    case session
    case schedule(Rule)
    case limit(Rule)

    /// Told to the Gatekeeper.
    var boundary: String {
        switch self {
        case .session: "a focus session is running"
        case .schedule(let rule): "it is inside the schedule \(rule.name.isEmpty ? "" : "\"\(rule.name)\" ")they set"
        case .limit(let rule): if case .limit(let minutes, _) = rule.kind { "today's limit of \(minutes) minutes is used up" } else { "" }
        }
    }
}

/// What happens when the user opens an app or site.
enum Access: Equatable, Sendable {
    /// `until` is when it closes, if that is known.
    case open(until: Date?)
    /// Take a breath, then choose how long.
    case pause
    /// Only the Gatekeeper can open it.
    case closed(BlockReason)
}

/// All decisions about whether an app is open or closed. Pure, so the app, the Shortcuts
/// actions and the Screen Time extensions always agree.
extension AppState {
    var guardedApps: [GuardedApp] {
        var seen = Set<String>()
        return rules.flatMap(\.apps).filter { seen.insert($0.id).inserted }
    }

    func app(_ id: String) -> GuardedApp? { guardedApps.first { $0.id == id } }

    /// - Parameter reached: limits Screen Time reported as used up today, see `limitKey`.
    func blockReason(for appID: String, at now: Date, reached: Set<String> = [], calendar: Calendar = .current) -> BlockReason? {
        if activePass(for: appID, at: now) != nil { return nil }
        if let session, session.blocks(appID, at: now) { return .session }
        let covering = rules.filter { rule in rule.apps.contains { $0.id == appID } }
        if let rule = covering.first(where: { $0.scheduleIsActive(at: now, calendar: calendar) }) { return .schedule(rule) }
        if let rule = covering.first(where: { limitIsReached($0, appID: appID, at: now, reached: reached, calendar: calendar) }) {
            return .limit(rule)
        }
        return nil
    }

    func access(for appID: String, at now: Date, reached: Set<String> = [], calendar: Calendar = .current) -> Access {
        if let reason = blockReason(for: appID, at: now, reached: reached, calendar: calendar) { return .closed(reason) }
        if let pass = activePass(for: appID, at: now) { return .open(until: pass.end) }
        let covering = rules.filter { rule in rule.apps.contains { $0.id == appID } }
        guard !covering.isEmpty else { return .open(until: nil) }
        let limitEnd = timeLeft(for: appID, at: now, calendar: calendar).map { now + $0 }
        if let visit = activeVisit(for: appID, at: now) { return .open(until: min(visit.end, limitEnd ?? visit.end)) }
        let pauses = pauseSeconds > 0 && covering.contains { $0.kind != .pause || $0.appliesToday(now, calendar: calendar) }
        return pauses ? .pause : .open(until: limitEnd)
    }

    /// A rule that is closing something right now can't be changed, or every rule would end with a tap.
    func isLocked(_ rule: Rule, at now: Date, reached: Set<String> = [], calendar: Calendar = .current) -> Bool {
        rule.apps.contains { app in
            // Without a rule an app isn't guarded, so deleting one would also end the session for it.
            session?.blocks(app.id, at: now) == true || rule.scheduleIsActive(at: now, calendar: calendar) || limitIsReached(rule, appID: app.id, at: now, reached: reached, calendar: calendar)
        }
    }

    func activeVisit(for appID: String, at now: Date) -> Visit? {
        visits.filter { $0.appID == appID && $0.start <= now && now < $0.end }.max { $0.end < $1.end }
    }

    /// Time that ran out moments ago, unless the user stopped early. Wanting more right after it takes a reason, not another breath.
    func justEnded(_ appID: String, at now: Date) -> (minutes: Int, end: Date)? {
        guard activeVisit(for: appID, at: now) == nil, activePass(for: appID, at: now) == nil else { return nil }
        let spans = visits.filter { $0.appID == appID }.map { ($0.start, $0.end, $0.minutes) } + passes.filter { $0.appID == appID }.map { ($0.start, $0.end, $0.minutes) }
        guard case let (start, end, minutes?)? = spans.filter({ $0.1 <= now }).max(by: { $0.1 < $1.1 }),
              now < end + Self.extraTimeWindow, end >= start + Double(minutes) * 60 - 1 else { return nil }
        return (minutes, end)
    }

    static let extraTimeWindow: TimeInterval = 15 * 60
    static let longestExtraTime = 15

    /// What today's limits still allow. `nil` without a limit.
    func timeLeft(for appID: String, at now: Date, calendar: Calendar = .current) -> TimeInterval? {
        rules.compactMap { rule -> TimeInterval? in
            guard case .limit(let minutes, _) = rule.kind, rule.appliesToday(now, calendar: calendar), rule.apps.contains(where: { $0.id == appID }) else { return nil }
            return max(0, Double(minutes) * 60 - limitUsage(rule, appID: appID, at: now, calendar: calendar))
        }.min()
    }

    func activePass(for appID: String, at now: Date) -> Pass? {
        passes.filter { ($0.appID == nil || $0.appID == appID) && $0.start <= now && now < $0.end }.max { $0.end < $1.end }
    }

    func activeHold(for appID: String, at now: Date) -> Hold? {
        holds.last { $0.appID == appID && now < $0.end }
    }

    private func limitIsReached(_ rule: Rule, appID: String, at now: Date, reached: Set<String>, calendar: Calendar) -> Bool {
        guard case .limit(let minutes, _) = rule.kind, rule.appliesToday(now, calendar: calendar) else { return false }
        return reached.contains(rule.limitKey(appID: appID))
            || limitUsage(rule, appID: appID, at: now, calendar: calendar) >= Double(minutes) * 60
    }

    /// Time counted against a limit today: the whole group when it is shared, otherwise the one app.
    func limitUsage(_ rule: Rule, appID: String, at now: Date, calendar: Calendar = .current) -> TimeInterval {
        guard case .limit(_, let shared) = rule.kind, let today = calendar.dateInterval(of: .day, for: now) else { return 0 }
        return usage(of: shared ? Set(rule.apps.map(\.id)) : [appID], in: today, now: now)
    }

    func usage(of appIDs: Set<String>? = nil, in interval: DateInterval, now: Date) -> TimeInterval {
        usage.reduce(0) { total, span in
            guard appIDs?.contains(span.appID) ?? true else { return total }
            let end = span.end ?? min(now, span.start + UsageSpan.openEndedCap)
            guard end > span.start else { return total }
            return total + (DateInterval(start: span.start, end: end).intersection(with: interval)?.duration ?? 0)
        }
    }

    /// Share of today's limits already used, 0...1. `nil` without a limit today.
    func limitProgress(at now: Date, calendar: Calendar = .current) -> Double? {
        var used = 0.0, allowed = 0.0
        for rule in rules where rule.appliesToday(now, calendar: calendar) {
            guard case .limit(let minutes, let shared) = rule.kind, !rule.apps.isEmpty else { continue }
            let budget = Double(minutes) * 60
            for app in shared ? Array(rule.apps.prefix(1)) : rule.apps {
                allowed += budget
                used += min(budget, limitUsage(rule, appID: app.id, at: now, calendar: calendar))
            }
        }
        return allowed > 0 ? used / allowed : nil
    }

    /// The next moment a pass, visit or session phase ends and blocking has to be looked at again.
    func nextTransition(after now: Date) -> Date? {
        var dates = passes.map(\.end) + visits.map(\.end)
        if let session, session.pausedAt == nil, let phase = session.phase(at: now) { dates.append(now + phase.remaining) }
        return dates.filter { $0 > now }.min()
    }

    /// Days in a row without an Emergency Pass or an abandoned session.
    func streak(at now: Date, calendar: Calendar = .current) -> Int {
        var day = calendar.startOfDay(for: now), count = 0
        let first = calendar.startOfDay(for: firstUse)
        while day >= first, keptBoundaries(on: day, calendar: calendar) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    func keptBoundaries(on day: Date, calendar: Calendar = .current) -> Bool {
        !passes.contains { $0.isEmergency && calendar.isDate($0.start, inSameDayAs: day) }
            && !pastSessions.contains { !$0.completed && calendar.isDate($0.endedAt ?? $0.start, inSameDayAs: day) }
    }

    // MARK: Changes

    mutating func appOpened(_ appID: String, at now: Date) {
        closeOpenSpans(at: now)
        usage.append(UsageSpan(appID: appID, start: now))
    }

    mutating func appClosed(_ appID: String, at now: Date) {
        guard let index = usage.lastIndex(where: { $0.appID == appID && $0.end == nil }) else { return }
        usage[index].end = max(now, usage[index].start)
    }

    /// Opening another app means the previous one closed, but not when.
    private mutating func closeOpenSpans(at now: Date) {
        for index in usage.indices where usage[index].end == nil {
            usage[index].end = min(now, usage[index].start + UsageSpan.openEndedCap)
        }
    }

    /// Counts time reported in short steps, as the browser does.
    mutating func used(_ appID: String, for seconds: TimeInterval, until now: Date) {
        let start = now - seconds
        if let index = usage.lastIndex(where: { $0.appID == appID }), let end = usage[index].end, abs(start.timeIntervalSince(end)) < 90, end <= now {
            usage[index].end = now
        } else {
            usage.append(UsageSpan(appID: appID, start: start, end: now))
        }
    }

    mutating func visit(_ appID: String, minutes: Int, reason: String? = nil, at now: Date) {
        visits.removeAll { $0.end <= now - 86400 }
        visits.append(Visit(appID: appID, start: now, end: now + Double(minutes) * 60, minutes: minutes, reason: reason.map { String($0.prefix(140)) }))
    }

    mutating func grantPass(_ app: GuardedApp, minutes: Int, reason: String, at now: Date) {
        passes.append(Pass(appID: app.id, start: now, end: now + Double(minutes) * 60, minutes: minutes))
        checkIns.append(CheckIn(date: now, appName: app.name, reason: String(reason.prefix(140)), outcome: .pass(minutes: minutes)))
    }

    mutating func hold(_ app: GuardedApp, reason: String, at now: Date) {
        holds = [Hold(appID: app.id, end: now + 5 * 60)] + holds.filter { $0.end > now && $0.appID != app.id }
        checkIns.append(CheckIn(date: now, appName: app.name, reason: String(reason.prefix(140)), outcome: .hold))
    }

    /// Files a session that ran to its end.
    mutating func settle(at now: Date) {
        guard var done = session, done.phase(at: now) == nil else { return }
        done.completed = true
        done.endedAt = min(now, done.start + done.pausedTotal + done.plan.totalLength)
        pastSessions.append(done)
        session = nil
    }
}

extension UsageSpan {
    /// Counted when the "app closed" automation never fired, so one missing signal cannot use up a day.
    static let openEndedCap: TimeInterval = 10 * 60
}

extension Rule {
    func appliesToday(_ now: Date, calendar: Calendar = .current) -> Bool {
        days.contains(calendar.component(.weekday, from: now))
    }

    func scheduleIsActive(at now: Date, calendar: Calendar = .current) -> Bool {
        guard case .schedule(let start, let end) = kind else { return false }
        let time = calendar.dateComponents([.hour, .minute, .weekday], from: now)
        let minute = time.hour! * 60 + time.minute!, today = time.weekday!
        if start <= end { return days.contains(today) && start <= minute && minute < end }
        let yesterday = today == 1 ? 7 : today - 1
        return (minute >= start && days.contains(today)) || (minute < end && days.contains(yesterday))
    }

    /// Names a used-up limit in messages from the Screen Time monitor.
    func limitKey(appID: String) -> String {
        if case .limit(_, shared: true) = kind { id.uuidString } else { "\(id.uuidString)|\(appID)" }
    }
}
