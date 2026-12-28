import Foundation

/// The one copy of the state every device agrees on, plus the log.
actor Hub {
    private(set) var state: AppState
    private(set) var revision: Int
    let folder: URL
    /// What the Gatekeeper granted and the user hasn't taken yet, so a browser can't write its own pass.
    private var offers: [String: (minutes: Int, reason: String, expires: Date)] = [:]

    private var stateURL: URL { folder.appending(path: "state.json") }
    private var logURL: URL { folder.appending(path: "log.jsonl") }

    init(folder: URL) throws {
        self.folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Otherwise it would only show when the first device connects, and the server would look healthy until then.
        let probe = folder.appending(path: ".write-test")
        do { try Data().write(to: probe) } catch { throw Unwritable(folder: folder.path) }
        try? FileManager.default.removeItem(at: probe)
        let url = folder.appending(path: "state.json")
        revision = FileManager.default.fileExists(atPath: url.path) ? 1 : 0
        state = Storage.loadOrStartFresh(from: url)
    }

    struct Unwritable: Error, CustomStringConvertible {
        var folder: String
        var description: String { "Can't write to \(folder). It has to belong to the user the server runs as, which is \(getuid()) here." }
    }

    func update(by device: String, at now: Date = .now, _ change: (inout AppState) -> Void) throws {
        var next = state
        change(&next)
        next.settle(at: now)
        guard let difference = Change(from: state, to: next) else { return }
        try Storage.save(next, to: stateURL)
        let entries = difference.entries(before: state, device: device, at: now)
        state = next
        revision += 1
        try write(entries)
    }

    func sync(_ request: SyncRequest, by device: String) throws -> SyncReply {
        for change in request.changes { try update(by: device) { $0.apply(change.respectingLocks(of: $0, at: .now)) } }
        try update(by: device) { _ in }
        return SyncReply(revision: revision, state: state, locked: state.rules.filter { state.isLocked($0, at: .now) }.map(\.id))
    }

    // MARK: Offers

    func offer(_ service: String, minutes: Int, reason: String, to device: String) {
        offers["\(device)|\(service)"] = (minutes, reason, .now + 300)
    }

    /// Returns whether there was an offer to take.
    func takeOffer(_ app: GuardedApp, by device: String) throws -> Bool {
        guard let offer = offers.removeValue(forKey: "\(device)|\(app.id)"), offer.expires > .now else { return false }
        try update(by: device) { $0.grantPass(app, minutes: offer.minutes, reason: offer.reason, at: .now) }
        return true
    }

    // MARK: Log

    private func write(_ entries: [LogEntry]) throws {
        guard !entries.isEmpty else { return }
        if !FileManager.default.fileExists(atPath: logURL.path) { try Data().write(to: logURL) }
        let file = try FileHandle(forWritingTo: logURL)
        defer { try? file.close() }
        try file.seekToEnd()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        for entry in entries { try file.write(contentsOf: encoder.encode(entry) + Data("\n".utf8)) }
    }

    func log(last count: Int) -> [LogEntry] {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return text.split(separator: "\n").suffix(count).reversed().compactMap { try? decoder.decode(LogEntry.self, from: Data($0.utf8)) }
    }
}

extension Change {
    /// What happened, in words. Time spent is left out here, it is in the state.
    func entries(before old: AppState, device: String, at now: Date) -> [LogEntry] {
        func name(_ id: String) -> String { old.app(id)?.name ?? AppCatalog.app(id)?.name ?? id }
        func minutes(_ start: Date, _ end: Date) -> Int { Int((end.timeIntervalSince(start) / 60).rounded()) }
        var lines: [String] = []
        for checkIn in checkIns?.saved ?? [] {
            switch checkIn.outcome {
            case .pass(let minutes): lines.append("Pass for \(checkIn.appName), \(minutes) min: \(checkIn.reason)")
            case .hold: lines.append("Hold on \(checkIn.appName): \(checkIn.reason)")
            }
        }
        for pass in passes?.saved ?? [] {
            if old.passes.contains(where: { $0.id == pass.id }) { lines.append("Pass ended early") }
            else if pass.isEmergency { lines.append("Emergency Pass, \(minutes(pass.start, pass.end)) min") }
        }
        for visit in visits?.saved ?? [] where !old.visits.contains(where: { $0.id == visit.id }) {
            let length = "\(minutes(visit.start, visit.end)) min"
            lines.append(visit.reason.map { "\(length) more of \(name(visit.appID)): \($0)" } ?? "Opened \(name(visit.appID)) for \(length)")
        }
        for rule in rules?.saved ?? [] {
            lines.append("\(old.rules.contains { $0.id == rule.id } ? "Changed" : "Added") \(rule.summary)")
        }
        for id in rules?.removed ?? [] { if let rule = old.rules.first(where: { $0.id == id }) { lines.append("Removed \(rule.summary)") } }
        if case .running(let session)? = session, old.session?.id != session.id { lines.append("Started \(session.plan.name), \(Int(session.plan.totalLength / 60)) min") }
        for session in pastSessions?.saved ?? [] { lines.append("\(session.completed ? "Finished" : "Ended early:") \(session.plan.name)") }
        if let video {
            if video.hidesShorts != old.video.hidesShorts { lines.append("Shorts \(video.hidesShorts ? "off" : "on")") }
            if video.longestMinutes != old.video.longestMinutes { lines.append("Longest video: \(video.longestMinutes.map { "\($0) min" } ?? "any")") }
            if video.shortestSeconds != old.video.shortestSeconds { lines.append("Shortest video: \(video.shortestSeconds.map { $0 % 60 == 0 ? "\($0 / 60) min" : "\($0) s" } ?? "any")") }
            if (video.onlySubscriptions ?? false) != (old.video.onlySubscriptions ?? false) { lines.append("Only subscriptions: \(video.onlySubscriptions == true ? "on" : "off")") }
            if video.hidesWhatDoesNotFit != old.video.hidesWhatDoesNotFit { lines.append("Hiding videos that don't fit: \(video.hidesWhatDoesNotFit ? "on" : "off")") }
        }
        for new in additions?.saved ?? [] {
            let name = AppCatalog.app(new.id)?.name ?? new.name, before = old.additions?.first { $0.id == new.id }, had = (before?.sites ?? []) + (before?.macApps ?? []), has = new.sites + new.macApps
            let more = has.filter { !had.contains($0) }, less = had.filter { !has.contains($0) }
            if !more.isEmpty { lines.append("\(name) now covers \(more.joined(separator: ", "))") }
            if !less.isEmpty { lines.append("\(name) no longer covers \(less.joined(separator: ", "))") }
        }
        for id in additions?.removed ?? [] { if let gone = old.additions?.first(where: { $0.id == id }) { lines.append("\(AppCatalog.app(id)?.name ?? gone.name) no longer covers \((gone.sites + gone.macApps).joined(separator: ", "))") } }
        if let pauseSeconds { lines.append("Pause: \(pauseSeconds) s") }
        if let extraTimeNeedsGatekeeper { lines.append("More time needs the Gatekeeper: \(extraTimeNeedsGatekeeper ? "on" : "off")") }
        return lines.map { LogEntry(date: now, device: device, text: $0) }
    }
}

extension Rule {
    fileprivate var summary: String {
        let apps = apps.map(\.name).joined(separator: ", ")
        return switch kind {
        case .limit(let minutes, let shared): "limit of \(minutes) min\(shared && self.apps.count > 1 ? " shared" : "") for \(apps)"
        case .schedule(let start, let end): "schedule \(clock(start)) to \(clock(end)) for \(apps)"
        case .pause: "pause for \(apps)"
        }
    }

    private func clock(_ minutes: Int) -> String { String(format: "%d:%02d", minutes / 60, minutes % 60) }
}
