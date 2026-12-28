import Foundation
import Testing
@testable import Limit

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return calendar
}()

/// Monday 4 January 2027 plus `day` days.
private func at(_ hour: Int, _ minute: Int = 0, day: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2027, month: 1, day: 4 + day, hour: hour, minute: minute))!
}

private let instagram = GuardedApp(id: "instagram", name: "Instagram")
private let tiktok = GuardedApp(id: "tiktok", name: "TikTok")

struct GateTests {
    private func state(_ kind: Rule.Kind, days: Set<Int> = Set(1...7)) -> AppState {
        var state = AppState()
        state.firstUse = at(0)
        state.rules = [Rule(kind: kind, apps: [instagram, tiktok], days: days)]
        return state
    }

    private func isBlocked(_ state: AppState, _ app: GuardedApp, _ now: Date) -> Bool {
        state.blockReason(for: app.id, at: now, calendar: calendar) != nil
    }

    @Test func perAppLimitCountsEachAppAlone() {
        var state = state(.limit(minutes: 30, shared: false))
        state.usage = [UsageSpan(appID: "instagram", start: at(9), end: at(9, 30))]
        #expect(isBlocked(state, instagram, at(10)))
        #expect(!isBlocked(state, tiktok, at(10)))
        #expect(!isBlocked(state, instagram, at(0, 1, day: 1)), "a new day starts over")
    }

    @Test func sharedLimitCountsTheGroup() {
        var state = state(.limit(minutes: 30, shared: true))
        state.usage = [UsageSpan(appID: "instagram", start: at(9), end: at(9, 20)), UsageSpan(appID: "tiktok", start: at(9, 20), end: at(9, 30))]
        #expect(isBlocked(state, instagram, at(10)) && isBlocked(state, tiktok, at(10)))
    }

    @Test func limitOnlyAppliesOnItsDays() {
        var state = state(.limit(minutes: 5, shared: false), days: [1, 7])
        state.usage = [UsageSpan(appID: "instagram", start: at(9), end: at(10))]
        #expect(!isBlocked(state, instagram, at(11)))
    }

    @Test func overnightScheduleBelongsToTheDayItStarted() {
        let state = state(.schedule(start: 22 * 60, end: 7 * 60), days: [2])
        #expect(!isBlocked(state, instagram, at(6)))
        #expect(isBlocked(state, instagram, at(22)))
        #expect(isBlocked(state, instagram, at(6, 59, day: 1)))
        #expect(!isBlocked(state, instagram, at(7, day: 1)))
        #expect(!isBlocked(state, instagram, at(23, day: 1)))
    }

    @Test func passOpensOneAppUntilItEnds() {
        var state = state(.schedule(start: 0, end: 23 * 60))
        state.passes = [Pass(appID: "instagram", start: at(9), end: at(9, 10))]
        #expect(!isBlocked(state, instagram, at(9, 5)))
        #expect(isBlocked(state, tiktok, at(9, 5)))
        #expect(isBlocked(state, instagram, at(9, 10)))
        #expect(state.nextTransition(after: at(9, 5)) == at(9, 10))
    }

    @Test func emergencyPassOpensEverythingAndEndsTheStreak() {
        var state = state(.schedule(start: 0, end: 23 * 60))
        #expect(state.streak(at: at(9, day: 2), calendar: calendar) == 3)
        state.passes = [Pass(appID: nil, start: at(9, day: 1), end: at(10, day: 1))]
        #expect(!isBlocked(state, instagram, at(9, 30, day: 1)) && !isBlocked(state, tiktok, at(9, 30, day: 1)))
        #expect(state.streak(at: at(11, day: 1), calendar: calendar) == 0)
        #expect(state.streak(at: at(9, day: 2), calendar: calendar) == 1)
    }

    @Test func openAppsPauseFirstAndVisitsEndWithTheLimit() {
        var state = state(.limit(minutes: 30, shared: false))
        #expect(state.access(for: "instagram", at: at(9), calendar: calendar) == .pause)
        #expect(state.access(for: "unguarded", at: at(9), calendar: calendar) == .open(until: nil))
        state.usage = [UsageSpan(appID: "instagram", start: at(8), end: at(8, 20))]
        state.visit("instagram", minutes: 60, at: at(9))
        #expect(state.access(for: "instagram", at: at(9), calendar: calendar) == .open(until: at(9, 10)), "a visit can't outlast the limit")
        #expect(state.access(for: "tiktok", at: at(9), calendar: calendar) == .pause)
        state.usage.append(UsageSpan(appID: "instagram", start: at(9), end: at(9, 10)))
        #expect(state.access(for: "instagram", at: at(9, 10), calendar: calendar) == .closed(.limit(state.rules[0])))
        state.pauseSeconds = 0
        #expect(state.access(for: "tiktok", at: at(9), calendar: calendar) == .open(until: at(9, 30)))
    }

    @Test func sessionsCloseAppsThatOnlyPause() {
        var state = state(.pause)
        state.visit("instagram", minutes: 30, at: at(9))
        #expect(state.access(for: "instagram", at: at(9, 5), calendar: calendar) == .open(until: at(9, 30)))
        state.session = FocusSession(plan: SessionPlan(focusMinutes: 25, appIDs: ["instagram"]), start: at(9, 5))
        #expect(state.access(for: "instagram", at: at(9, 6), calendar: calendar) == .closed(.session))
        #expect(state.isLocked(state.rules[0], at: at(9, 6), calendar: calendar), "deleting the rule would open the app")
    }

    @Test func activeRulesCannotBeLoosened() throws {
        let state = state(.schedule(start: 9 * 60, end: 17 * 60))
        var loosened = state
        loosened.rules = []
        let change = try #require(Change(from: state, to: loosened))
        var during = state, after = state
        during.apply(change.respectingLocks(of: state, at: at(10)))
        after.apply(change.respectingLocks(of: state, at: at(18)))
        #expect(during.rules.count == 1 && after.rules.isEmpty)
    }

    @Test func changesFromTwoDevicesMerge() throws {
        let start = state(.limit(minutes: 30, shared: false))
        var phone = start, browser = start, server = start
        phone.visit("instagram", minutes: 10, at: at(9))
        phone.gatekeeper.name = "Ada"
        browser.used("tiktok", for: 60, until: at(9))
        browser.used("tiktok", for: 60, until: at(9, 1))
        #expect(browser.usage.count == 1, "steps in a row are one span")
        for change in try [#require(Change(from: start, to: phone)), #require(Change(from: start, to: browser))] {
            let sent = try JSONDecoder().decode(Change.self, from: JSONEncoder().encode(change))
            server.apply(sent)
            server.apply(sent)
        }
        #expect(server.visits == phone.visits && server.usage == browser.usage && server.gatekeeper.name == "Ada")
        #expect(Change(from: start, to: start) == nil)
        phone.session = FocusSession(plan: SessionPlan(), start: at(9))
        server.apply(try #require(Change(from: start, to: phone)))
        #expect(server.session != nil)
        server.apply(try #require(Change(from: phone, to: start)))
        #expect(server.session == nil)
    }

    @Test func missingCloseSignalIsCapped() {
        var state = state(.limit(minutes: 30, shared: false))
        state.appOpened("instagram", at: at(9))
        #expect(!isBlocked(state, instagram, at(15)))
        state.appClosed("instagram", at: at(9, 45))
        #expect(isBlocked(state, instagram, at(15)), "a real close signal counts in full")
    }

    @Test func pomodoroOpensAppsOnlyInBreaks() {
        var state = state(.limit(minutes: 60, shared: false))
        let plan = SessionPlan(focusMinutes: 25, breakMinutes: 5, rounds: 2, appIDs: ["instagram"])
        state.session = FocusSession(plan: plan, start: at(9))
        #expect(isBlocked(state, instagram, at(9, 24)))
        #expect(!isBlocked(state, instagram, at(9, 27)))
        #expect(isBlocked(state, instagram, at(9, 31)))
        #expect(!isBlocked(state, tiktok, at(9, 24)))
        state.settle(at: at(12))
        #expect(state.session == nil && state.pastSessions.first?.completed == true)
        #expect(state.pastSessions.first?.endedAt == at(9, 55))
    }

    @Test func pausingKeepsAppsClosedAndMovesTheEnd() {
        var session = FocusSession(plan: SessionPlan(focusMinutes: 25, appIDs: ["instagram"]), start: at(9))
        session.pausedAt = at(9, 10)
        #expect(session.blocks("instagram", at: at(11)))
        session.pausedTotal = 3600
        session.pausedAt = nil
        #expect(session.plannedEnd(at: at(10, 10)) == at(10, 25))
    }

    @Test func savedStateSurvivesAndDamagedStateIsKeptAside() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let url = folder.appending(path: "limit.json")
        try Storage.save(state(.limit(minutes: 30, shared: true)), to: url)
        #expect(Storage.load(from: url)?.rules.first?.apps.count == 2)
        try Data("damaged".utf8).write(to: url)
        #expect(Storage.loadOrStartFresh(from: url).rules.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.contains("unreadable") })
    }

    @Test func timeThatRanOutIsRemembered() {
        var state = state(.pause)
        state.visit("instagram", minutes: 10, at: at(9))
        #expect(state.justEnded("instagram", at: at(9, 5)) == nil, "still running")
        #expect(state.justEnded("instagram", at: at(9, 12))?.minutes == 10)
        #expect(state.justEnded("tiktok", at: at(9, 12)) == nil)
        #expect(state.justEnded("instagram", at: at(9, 25)) == nil, "a while later it's an ordinary pause again")
        state.visits[0].end = at(9, 4)
        #expect(state.justEnded("instagram", at: at(9, 5)) == nil, "stopped early by choice")
    }

    @Test func aPassThatRanOutCounts() {
        var state = state(.pause)
        state.grantPass(instagram, minutes: 5, reason: "", at: at(9))
        #expect(state.justEnded("instagram", at: at(9, 6))?.minutes == 5)
    }

    @Test func filesFromBeforeStillOpen() throws {
        var state = state(.pause)
        state.visits = [Visit(appID: "instagram", start: at(9), end: at(9, 10))]
        let old = try JSONEncoder().encode(state), text = String(decoding: old, as: UTF8.self)
        for key in ["ideas", "extraTimeNeedsGatekeeper", "shortestSeconds", "onlySubscriptions", "minutes\":null"] { #expect(!text.contains(key)) }
        #expect(try JSONDecoder().decode(AppState.self, from: old).video == VideoSettings())
    }

    @Test func ideasAreTidied() {
        var state = AppState(), next = AppState()
        next.ideas = ["  Walk ", "", String(repeating: "x", count: 90)]
        state.apply(Change(from: state, to: next)!)
        #expect(state.ideas == ["Walk", String(repeating: "x", count: 40)])
    }
}
