import AppKit

/// Looks once a second for guarded apps and sites that aren't open, and has their windows covered.
/// In browsers the extension does that itself and better, so this only steps in where it is missing or switched off.
@MainActor
final class Watch {
    private typealias Target = Covers.Target

    /// The extension gets this long to cover a tab itself.
    private static let grace: TimeInterval = 5
    /// It asks the server twice a minute, so it learns that late what was closed on another device.
    private static let news: TimeInterval = 35
    private unowned let limit: Limit
    private let covers: Covers
    private var timer: Timer?
    private var isLooking = false
    /// Guarded pages the extension hasn't covered yet, and since when.
    private var waiting: [Target: Date] = [:]
    /// Pages for which the server was asked once more before stepping in. They may just have been opened in the browser.
    private var asked: Set<Target> = []
    /// What the server said last, and what was closed since, other than by its time running out.
    private var known: [String: Client.Status.Service]?
    private var closedAt: [String: Date] = [:]
    /// Browsers in which this app had to step in. The extension doesn't count time there.
    private var uncovered: Set<pid_t> = []
    private var counted: (service: String, seconds: Double) = ("", 0)

    init(limit: Limit) { (self.limit, covers) = (limit, Covers(limit: limit)) }

    func start() {
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look(isTick: true) }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // An app that just came forward shouldn't be seen first.
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didLaunchApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.covers.follow(); self?.look(isTick: false) }
            }
        }
    }

    private func look(isTick: Bool) {
        guard !isLooking else { return }
        isLooking = true
        Task {
            await cover(isTick: isTick)
            isLooking = false
        }
    }

    private func cover(isTick: Bool) async {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier, targets = await targets(front: front)
        waiting = waiting.filter { targets.contains($0.key) }
        asked.formIntersection(waiting.keys)
        noteChanges()
        var closed: [Target: Client.Status.Service] = [:]
        for target in targets {
            guard let service = limit.status?.services.first(where: { $0.id == target.service }) else { continue }
            if service.isOpen() {
                waiting[target] = nil
                if isTick, target.process == front { await count(target) }
                continue
            }
            // The time just ran out here, but the last answer is older than that.
            if service.access == .open { await limit.refresh(); return }
            if target.browser != nil, !covers.covers(target) {
                let since = waiting[target] ?? .now
                waiting[target] = since
                guard Date.now.timeIntervalSince(since) >= Self.grace, Date.now.timeIntervalSince(closedAt[target.service] ?? .distantPast) >= Self.news else { continue }
                if asked.insert(target).inserted { await limit.refresh(); return }
                uncovered.insert(target.process)
            }
            closed[target] = service
        }
        await covers.show(closed)
    }

    private func noteChanges() {
        guard let status = limit.status else { return }
        let now = Dictionary(status.services.map { ($0.id, $0) }) { $1 }
        for (id, service) in now where !service.isOpen() {
            guard let known else { continue }
            let wasOpen = known[id].map { $0.isOpen() } ?? true
            if wasOpen { closedAt[id] = .now }
        }
        known = now
    }

    /// Guarded apps, also in the background, and the page in front of the browser in use or of one that is covered.
    private func targets(front: pid_t?) async -> [Target] {
        var targets: [Target] = []
        let state = limit.store.state, entries = state.guardedEntries
        for app in NSWorkspace.shared.runningApplications where !app.isHidden && app != .current {
            guard let id = app.bundleIdentifier else { continue }
            let process = app.processIdentifier
            if let entry = entries.first(where: { $0.isApp(app) }) { targets.append(Target(service: entry.app.id, process: process)); continue }
            let covered = covers.covered(in: process)
            guard process == front || covered != nil, let browser = Browser.all.first(where: { $0.id == id }), let window = Covers.frontWindow(of: process) else { continue }
            guard let page = await browser.frontPage(of: process) else {
                // Too busy to answer. The pause would start over if its cover went and came back.
                if let covered { targets.append(covered) }
                continue
            }
            guard !page.title.hasSuffix(" · Limit"), let service = state.service(for: page.url) else { continue }
            targets.append(Target(service: service, process: process, browser: browser, window: window))
        }
        return targets
    }

    private func count(_ target: Target) async {
        guard target.browser == nil || uncovered.contains(target.process) else { return }
        // Nobody is watching after two minutes without a key or the mouse. Same as in the extension.
        guard CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .init(rawValue: ~0)!) < 120 else { return }
        if counted.service != target.service { counted = (target.service, 0) }
        counted.seconds += 1
        guard counted.seconds >= 30 else { return }
        let seconds = counted.seconds
        counted.seconds = 0
        await limit.send { try await $0.used(target.service, seconds: seconds) }
    }
}

private extension AppCatalog.Entry {
    /// By its identifier, the name shown, or the name of its file, which stays English.
    func isApp(_ app: NSRunningApplication) -> Bool {
        guard !macApps.isEmpty, app.activationPolicy == .regular else { return false }
        let names = [app.bundleIdentifier, app.localizedName, app.bundleURL?.deletingPathExtension().lastPathComponent].compactMap { $0?.lowercased() }
        return macApps.contains { names.contains($0.lowercased()) }
    }
}
