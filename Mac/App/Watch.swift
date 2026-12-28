import AppKit

/// Looks once a second for guarded apps and sites that aren't open, and has their windows covered.
/// In browsers the extension does that itself and better, so this only steps in where it is missing or switched off.
@MainActor
final class Watch {
    private typealias Target = Covers.Target

    /// The extension gets this long to cover a tab itself.
    private static let grace: TimeInterval = 5
    private unowned let limit: Limit
    private let covers: Covers
    private var timer: Timer?
    private var isLooking = false
    /// Guarded pages the extension hasn't covered yet, and since when.
    private var waiting: [Target: Date] = [:]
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
                guard Date.now.timeIntervalSince(since) >= Self.grace else { continue }
                uncovered.insert(target.process)
            }
            closed[target] = service
        }
        covers.show(closed)
    }

    /// Guarded apps, also in the background, and the page in front of the browser in use or of one that is covered.
    private func targets(front: pid_t?) async -> [Target] {
        var targets: [Target] = []
        for app in NSWorkspace.shared.runningApplications where !app.isHidden {
            guard let id = app.bundleIdentifier else { continue }
            let process = app.processIdentifier
            if let entry = AppCatalog.entries.first(where: { $0.macApps.contains(id) }) { targets.append(Target(service: entry.app.id, process: process)); continue }
            guard process == front || covers.isCovering(process), let browser = Browser.all.first(where: { $0.id == id }), let window = Covers.frontWindow(of: process),
                  let page = await browser.frontPage(of: process), !page.title.hasSuffix(" · Limit"), let service = AppCatalog.id(for: page.url) else { continue }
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
