import Foundation

/// What one edit did to the state. Devices send these to the server instead of whole files,
/// so two devices can change different things at the same time. Applying one twice does no harm.
struct Change: Codable, Equatable, Sendable {
    struct Edit<Item: Codable & Equatable & Identifiable & Sendable>: Codable, Equatable, Sendable where Item.ID: Codable & Sendable {
        var saved: [Item]?
        var removed: [Item.ID]?

        init?(from old: [Item], to new: [Item]) {
            let before = Dictionary(old.map { ($0.id, $0) }) { $1 }, after = Set(new.map(\.id))
            let saved = new.filter { before[$0.id] != $0 }, removed = old.map(\.id).filter { !after.contains($0) }
            if saved.isEmpty, removed.isEmpty { return nil }
            self.saved = saved.isEmpty ? nil : saved
            self.removed = removed.isEmpty ? nil : removed
        }

        func apply(to items: inout [Item]) {
            if let removed { items.removeAll { removed.contains($0.id) } }
            for item in saved ?? [] {
                if let index = items.firstIndex(where: { $0.id == item.id }) { items[index] = item } else { items.append(item) }
            }
        }
    }

    enum SessionEdit: Codable, Equatable, Sendable { case running(FocusSession), none }

    var rules: Edit<Rule>?
    var passes: Edit<Pass>?
    var visits: Edit<Visit>?
    var holds: Edit<Hold>?
    var checkIns: Edit<CheckIn>?
    var usage: Edit<UsageSpan>?
    var pastSessions: Edit<FocusSession>?
    var presets: Edit<SessionPlan>?
    var session: SessionEdit?
    var gatekeeper: GatekeeperProfile?
    var pauseSeconds: Int?
    var video: VideoSettings?
    var ideas: [String]?
    var extraTimeNeedsGatekeeper: Bool?
    var additions: Edit<Addition>?
    /// The earliest of all devices, so streaks and comparisons are the same everywhere.
    var firstUse: Date?

    /// `nil` when nothing changed that other devices need. The model choice stays on each device.
    init?(from old: AppState, to new: AppState) {
        rules = .init(from: old.rules, to: new.rules)
        passes = .init(from: old.passes, to: new.passes)
        visits = .init(from: old.visits, to: new.visits)
        holds = .init(from: old.holds, to: new.holds)
        checkIns = .init(from: old.checkIns, to: new.checkIns)
        usage = .init(from: old.usage, to: new.usage)
        pastSessions = .init(from: old.pastSessions, to: new.pastSessions)
        presets = .init(from: old.presets, to: new.presets)
        if old.session != new.session { session = new.session.map(SessionEdit.running) ?? SessionEdit.none }
        if old.gatekeeper != new.gatekeeper { gatekeeper = new.gatekeeper }
        if old.pauseSeconds != new.pauseSeconds { pauseSeconds = new.pauseSeconds }
        if old.video != new.video { video = new.video }
        if old.ideas != new.ideas { ideas = new.ideas ?? [] }
        if old.extraTimeNeedsGatekeeper != new.extraTimeNeedsGatekeeper { extraTimeNeedsGatekeeper = new.extraTimeNeedsGatekeeper ?? false }
        additions = .init(from: old.additions ?? [], to: new.additions ?? [])
        if new.firstUse < old.firstUse { firstUse = new.firstUse }
        if self == Change() { return nil }
    }

    private init() {}

    /// Leaves rules alone that are closing something right now. What they close can get more addresses, but not lose any.
    func respectingLocks(of state: AppState, at now: Date) -> Change {
        let locked = Set(state.rules.filter { state.isLocked($0, at: now) }.map(\.id))
        guard !locked.isEmpty else { return self }
        var copy = self
        copy.rules?.saved?.removeAll { locked.contains($0.id) }
        copy.rules?.removed?.removeAll { locked.contains($0) }
        let closed = Set(state.rules.filter { locked.contains($0.id) }.flatMap(\.apps).map(\.id))
        copy.additions?.removed?.removeAll { closed.contains($0) }
        let saved = copy.additions?.saved?.map { new in
            guard closed.contains(new.id), let old = state.additions?.first(where: { $0.id == new.id }) else { return new }
            return Addition(id: new.id, name: new.name, sites: old.sites + new.sites, macApps: old.macApps + new.macApps)
        }
        copy.additions?.saved = saved
        return copy
    }

    /// Only what can be merged without replacing another device's settings.
    var listsOnly: Change {
        var copy = self
        (copy.session, copy.gatekeeper, copy.pauseSeconds, copy.video) = (nil, nil, nil, nil)
        (copy.ideas, copy.extraTimeNeedsGatekeeper) = (nil, nil)
        return copy
    }
}

extension AppState {
    mutating func apply(_ change: Change) {
        change.rules?.apply(to: &rules)
        change.passes?.apply(to: &passes)
        change.visits?.apply(to: &visits)
        change.holds?.apply(to: &holds)
        change.checkIns?.apply(to: &checkIns)
        change.usage?.apply(to: &usage)
        change.pastSessions?.apply(to: &pastSessions)
        change.presets?.apply(to: &presets)
        if let earlier = change.firstUse { firstUse = min(firstUse, earlier) }
        switch change.session {
        case .running(let running)?: session = running
        case .some(.none): session = nil
        case nil: break
        }
        if let edited = change.gatekeeper { gatekeeper = edited }
        if let edited = change.pauseSeconds { pauseSeconds = min(120, max(0, edited)) }
        if let edited = change.video { video = edited }
        if let edited = change.ideas {
            ideas = Array(edited.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)) }.filter { !$0.isEmpty }.prefix(12))
        }
        if let edited = change.extraTimeNeedsGatekeeper { extraTimeNeedsGatekeeper = edited }
        if let edit = change.additions {
            var all = additions ?? []
            edit.apply(to: &all)
            // Nothing added to something known is as good as no entry.
            additions = Array(all.map(\.cleaned).filter { !$0.name.isEmpty && (AppCatalog.app($0.id) == nil || !$0.sites.isEmpty || !$0.macApps.isEmpty) }.prefix(100))
        }
    }
}

struct SyncRequest: Codable, Sendable { var changes: [Change] }
struct SyncReply: Codable, Sendable {
    var revision: Int
    var state: AppState
    /// Rules that can't be changed right now.
    var locked: [UUID]
}

/// One line of the server's log.
struct LogEntry: Codable, Equatable, Sendable {
    var date: Date
    var device: String
    var text: String
}
