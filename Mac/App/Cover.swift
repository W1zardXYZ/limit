import AppKit
import SwiftUI

/// Lays Limit's screen over the windows of guarded apps, and only over those. Each cover sits directly on its window:
/// behind whatever is in front of it, gone when it is minimized or closed. In the background it keeps quiet.
@MainActor
final class Covers {
    struct Target: Hashable {
        var service: String
        var process: pid_t
        var browser: Browser?
        /// The browser window with the guarded page. Apps are covered in all their windows.
        var window: CGWindowID?
    }

    private struct Window { var id: CGWindowID; var process: pid_t; var frame: CGRect }

    private unowned let limit: Limit
    private var wanted: [Target: Client.Status.Service] = [:]
    private var shown: [CGWindowID: Cover] = [:]
    private var following: Task<Void, Never>?
    private var monitors: [Any?] = []

    init(limit: Limit) { self.limit = limit }

    func covers(_ target: Target) -> Bool { wanted[target] != nil }
    func covered(in process: pid_t) -> Target? { wanted.keys.first { $0.process == process } }

    func show(_ targets: [Target: Client.Status.Service]) {
        wanted = targets
        follow()
        guard !wanted.isEmpty, following == nil else { return }
        // The pointer reaches a browser's tabs the moment it is over them.
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in MainActor.assumeIsolated { self?.shown.values.forEach { $0.letPointerThrough() } } },
            NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in MainActor.assumeIsolated { self?.shown.values.forEach { $0.letPointerThrough() } }; return event },
        ]
        // Nothing tells about other apps' windows being moved, so they are looked at: often while one moves, else now and then.
        following = Task { [weak self] in
            while let self, !self.wanted.isEmpty || !self.shown.isEmpty, !Task.isCancelled {
                let hasMoved = self.follow()
                try? await Task.sleep(for: .milliseconds(hasMoved ? 12 : 60))
            }
            self?.monitors.forEach { if let monitor = $0 { NSEvent.removeMonitor(monitor) } }
            self?.monitors = []
            self?.following = nil
        }
    }

    /// Puts every cover where its window is now. Returns whether one moved.
    @discardableResult
    func follow() -> Bool {
        let windows = Self.windows(), front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var needed: Set<CGWindowID> = [], active: Set<pid_t> = [], hasMoved = false
        for (index, window) in windows.enumerated() {
            guard let (target, service) = wanted.first(where: { $0.key.process == window.process && ($0.key.window ?? window.id) == window.id }) else { continue }
            needed.insert(window.id)
            // Only the front one of the app in use breathes and takes the keyboard.
            let isInFront = window.process == front && active.insert(window.process).inserted
            if let old = shown[window.id], old.access != service.access { old.remove(); shown[window.id] = nil }
            let cover = shown[window.id] ?? Cover(service, over: target, limit: limit) { [weak self] in self?.wanted[target] = nil; self?.follow() }
            shown[window.id] = cover
            let isAbove = index > 0 && windows[index - 1].id == cover.id
            if cover.place(on: window.frame, above: window.id, isAbove: isAbove, isInFront: isInFront) { hasMoved = true }
        }
        for (id, cover) in shown where !needed.contains(id) {
            // Minimized or on another desktop, it comes back with its window. Otherwise it is over.
            if wanted.keys.contains(cover.target) { cover.rest() } else { shown[id] = nil; cover.remove() }
        }
        if wanted.isEmpty { shown.values.forEach { $0.remove() }; shown = [:] }
        return hasMoved
    }

    /// The windows on screen, front to back, measured from the top of the main screen.
    private static func windows() -> [Window] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return list.compactMap { entry in
            guard entry[kCGWindowLayer] as? Int == 0, entry[kCGWindowAlpha] as? Double ?? 0 > 0, let id = entry[kCGWindowNumber] as? CGWindowID, let process = entry[kCGWindowOwnerPID] as? pid_t,
                  let bounds = entry[kCGWindowBounds] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds), frame.width >= 200, frame.height >= 150 else { return nil }
            return Window(id: id, process: process, frame: frame)
        }
    }

    /// The browser's window in front. An extension's pop-up is a window of its own in some browsers: small, and over a bigger one.
    static func frontWindow(of process: pid_t) -> CGWindowID? {
        let windows = windows().filter { $0.process == process }
        return windows.enumerated().first { index, window in
            let isSmall = window.frame.width <= 840 && window.frame.height <= 680
            return !isSmall || !windows[(index + 1)...].contains { $0.frame.width > window.frame.width && $0.frame.intersects(window.frame) }
        }?.element.id
    }
}

/// The cover of one window.
@MainActor
private final class Cover {
    @Observable final class Place {
        var isInFront = false
        var isFullScreen = false
    }

    private final class Panel: NSPanel {
        var process: pid_t = 0
        override var canBecomeKey: Bool { true }

        /// A click on a cover in the background brings the app forward, as a click on its window would.
        override func sendEvent(_ event: NSEvent) {
            if event.type == .leftMouseDown, let app = NSRunningApplication(processIdentifier: process), !app.isActive, let url = app.bundleURL {
                // macOS ignores `activate()` from an app that isn't in front itself.
                NSWorkspace.shared.openApplication(at: url, configuration: .init())
            }
            super.sendEvent(event)
        }
    }

    let target: Covers.Target
    private let place = Place()
    private let panel: Panel
    private let isEvening: Bool
    let access: Client.Status.Service.Access
    var id: CGWindowID { CGWindowID(panel.windowNumber) }

    init(_ service: Client.Status.Service, over target: Covers.Target, limit: Limit, done: @escaping () -> Void) {
        (self.target, access) = (target, service.access)
        isEvening = service.ended != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.process = target.process
        panel.level = .normal
        panel.isFloatingPanel = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.hasShadow = false
        panel.backgroundColor = .clear
        panel.animationBehavior = .none
        panel.acceptsMouseMovedEvents = true
        let view = CoverView(service: service, browser: target.browser, place: place, leave: { Task { await Self.leave(target, limit.store); done() } }, done: done) { [weak self] action in
            if let self { action.perform(on: target.process, frame: self.window) }
        }
        let host = NSHostingView(rootView: view.environment(limit).preferredColorScheme(.dark))
        host.sizingOptions = []
        panel.contentView = host
    }

    func place(on window: CGRect, above id: CGWindowID, isAbove: Bool, isInFront: Bool) -> Bool {
        // Windows are measured from the top, screens from the bottom.
        let top = NSScreen.screens.first?.frame.maxY ?? 0, frame = CGRect(x: window.minX, y: top - window.maxY, width: window.width, height: window.height)
        self.window = window
        let hasMoved = panel.frame != frame, isFullScreen = NSScreen.screens.contains { $0.frame == frame }
        if hasMoved { panel.setFrame(frame, display: true) }
        if place.isFullScreen != isFullScreen { place.isFullScreen = isFullScreen }
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.order(.above, relativeTo: Int(id))
            NSAnimationContext.runAnimationGroup {
                // The evening falls slowly when time ran out in the middle of something.
                $0.duration = isEvening && !hasRested ? 3.5 : 0.35
                panel.animator().alphaValue = 1
            }
        } else if !isAbove { panel.order(.above, relativeTo: Int(id)) }
        // Not again and again, or it would take the keyboard from Spotlight.
        if isInFront, !place.isInFront || !isAbove { panel.makeKey() }
        if place.isInFront != isInFront { place.isInFront = isInFront }
        letPointerThrough()
        return hasMoved
    }

    /// Transparent parts of a window still catch clicks, so it steps aside as a whole while the pointer is over a browser's tabs.
    func letPointerThrough() {
        let isOver = target.browser != nil && !place.isFullScreen
            && CGRect(x: panel.frame.minX, y: panel.frame.maxY - CoverShape.tabs, width: panel.frame.width, height: CoverShape.tabs).contains(NSEvent.mouseLocation)
        if panel.ignoresMouseEvents != isOver { panel.ignoresMouseEvents = isOver }
    }

    private var hasRested = false
    /// Where the window is, measured from the top of the main screen.
    private var window = CGRect.zero

    func rest() {
        guard panel.isVisible else { return }
        hasRested = true
        place.isInFront = false
        panel.orderOut(nil)
    }

    func remove() {
        guard panel.isVisible else { return }
        panel.ignoresMouseEvents = true
        place.isInFront = false
        NSAnimationContext.runAnimationGroup { $0.duration = 0.5; panel.animator().alphaValue = 0 } completionHandler: { [panel] in
            MainActor.assumeIsolated { panel.orderOut(nil) }
        }
    }

    private static func leave(_ target: Covers.Target, _ store: AppStore) async {
        // Only the tab with the guarded page, not whatever came to the front since.
        if let browser = target.browser, let page = await browser.frontPage(of: target.process), store.state.service(for: page.url) == target.service,
           await browser.closeFrontTab(of: target.process) { return }
        NSRunningApplication(processIdentifier: target.process)?.hide()
    }
}

/// As round as the window. A browser's tabs stay free, since only one of them is meant.
private struct CoverShape: Shape {
    static let tabs: CGFloat = 44
    var isBrowser: Bool
    var isFullScreen: Bool

    func path(in rect: CGRect) -> Path {
        if isFullScreen { return Path(rect) }
        if isBrowser { return UnevenRoundedRectangle(bottomLeadingRadius: 16, bottomTrailingRadius: 16).path(in: rect.divided(atDistance: Self.tabs, from: .minYEdge).remainder) }
        return RoundedRectangle(cornerRadius: 16, style: .continuous).path(in: rect)
    }
}

private struct CoverView: View {
    var service: Client.Status.Service
    var browser: Browser?
    var place: Cover.Place
    var leave: () -> Void
    var done: () -> Void
    var control: (WindowAction) -> Void
    @Environment(Limit.self) private var limit
    @State private var asksGatekeeper = false

    private var isBrowser: Bool { browser != nil }

    var body: some View {
        ZStack(alignment: .top) {
            if service.access == .closed || asksGatekeeper {
                Talk(service: service, leaving: isBrowser ? "Close the tab" : "Hide \(service.name)", leave: leave, done: done)
            } else {
                PauseFlow(name: service.name, pauseSeconds: limit.status?.pauseSeconds ?? 10, minutesLeft: service.minutesLeft, ended: service.ended,
                          suggestions: limit.status?.ideas ?? [], isInFront: place.isInFront, leaving: isBrowser ? "Close the tab" : "I'm done", open: { minutes, reason in
                    Task { if await limit.send({ try await $0.open(service.id, minutes: minutes, reason: reason) }) { done() } }
                }, leave: leave, askGatekeeper: limit.status?.extraTimeNeedsGatekeeper == true ? { asksGatekeeper = true } : nil)
            }
            if let problem = limit.problem {
                Text(problem).font(.headline).padding(.horizontal, 18).padding(.vertical, 10).background(.black.opacity(0.7), in: .capsule).padding(.top, 40)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            // Next to the tabs a browser still has its own buttons.
            if browser == nil || place.isFullScreen { WindowControls(name: browser?.name ?? service.name, isFullScreen: place.isFullScreen, perform: control) }
        }
        .buttonStyle(.plain)
        .mask(CoverShape(isBrowser: isBrowser, isFullScreen: place.isFullScreen))
    }
}

/// The talk with the Gatekeeper about something that is closed.
private struct Talk: View {
    var service: Client.Status.Service
    var leaving: String
    var leave: () -> Void
    var done: () -> Void
    @Environment(Limit.self) private var limit
    @State private var messages = [Client.Message(role: "assistant", text: "What do you need?")]
    @State private var draft = ""
    @State private var isThinking = false
    @State private var pass: Int?
    @State private var hold: Date?
    @State private var problem: String?
    /// Something about the user the Gatekeeper would like to keep in mind.
    @State private var note: String?
    @FocusState private var isWriting: Bool

    var body: some View {
        ZStack {
            Scenery(time: .night, rise: 1, framing: .talk)
            VStack(alignment: .leading, spacing: 14) {
                Text(service.access == .closed ? "\(service.name) is closed" : "More \(service.name)?").font(.coverTitle).accessibilityAddTraits(.isHeader)
                Text(why).font(.cover).padding(.bottom, 4)
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(Array(messages.enumerated()), id: \.offset) { bubble($0.element) }
                        if isThinking { ProgressView().controlSize(.small).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 16).accessibilityLabel("Thinking") }
                        if let problem { Text(problem).foregroundStyle(.coral).frame(maxWidth: .infinity, alignment: .leading) }
                    }
                }
                .defaultScrollAnchor(.bottom, for: .sizeChanges).scrollBounceBehavior(.basedOnSize).frame(maxHeight: 320).fixedSize(horizontal: false, vertical: true)
                if let pass {
                    Button("Open \(service.name) for \(pass) min") {
                        Task { if await limit.send({ try await $0.takePass(service.id) }) { done() } }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                } else if let hold, hold > .now {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        HStack {
                            Text("Hold: not right now")
                            Spacer()
                            Text(Format.timer(hold.timeIntervalSince(context.date))).monospacedDigit()
                        }
                        .font(.system(.title3, design: .rounded, weight: .bold)).foregroundStyle(Color.ticketInk).padding(18).background(.cream, in: .rect(cornerRadius: 16))
                        .onChange(of: context.date) { if context.date >= hold { self.hold = nil } }
                    }
                } else {
                    HStack {
                        TextField("Reply to \(limit.status?.gatekeeper ?? "Gatekeeper")", text: $draft).textFieldStyle(.plain).font(.cover).focused($isWriting)
                            .padding(.horizontal, 18).frame(minHeight: 46).background(.black.opacity(0.35), in: .capsule).onSubmit(send)
                        Button("Send", action: send).buttonStyle(PrimaryButtonStyle()).frame(width: 90)
                            .disabled(isThinking || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                if let note {
                    HStack(spacing: 12) {
                        Text("Remember this? \(note)").frame(maxWidth: .infinity, alignment: .leading)
                        Button("Remember") { Task { if await limit.send({ try await $0.remember(note) }) { self.note = nil } } }.bold()
                        Button("No") { self.note = nil }
                    }
                    .padding(14).background(.white.opacity(0.12), in: .rect(cornerRadius: 14))
                }
                HStack(spacing: 14) {
                    ChoiceButton(leaving, action: leave).frame(width: 190)
                    Menu("Emergency Pass") {
                        Section("Opens everything on all your devices and ends your streak") {
                            ForEach([(30, "30 minutes"), (60, "1 hour"), (1440, "24 hours")], id: \.0) { minutes, label in
                                Button(label) { Task { if await limit.send({ try await $0.emergency(minutes: minutes) }) { done() } } }
                            }
                        }
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                }
                .padding(.top, 6)
            }
            .foregroundStyle(.cream).frame(maxWidth: 560).padding(40)
        }
        .onAppear { hold = service.hold; isWriting = true }
    }

    private var why: String {
        let name = limit.status?.gatekeeper ?? "Gatekeeper"
        guard let reason = service.reason, !reason.isEmpty else { return "Your \(service.ended.map { "\($0) minutes are" } ?? "time is") over. Tell \(name) what you need more for." }
        // The server's reasons are written for the Gatekeeper.
        if reason.contains("focus session") { return "A focus session is running. Tell \(name) if you need it anyway." }
        if reason.contains("limit") { return "Today's limit is used up. Tell \(name) if you need more." }
        return "Your schedule keeps it closed at this hour. Tell \(name) if you need it anyway."
    }

    private func bubble(_ message: Client.Message) -> some View {
        let isUser = message.role == "user"
        return Text(message.text).font(.cover).textSelection(.enabled).foregroundStyle(isUser ? Color.hex(0x2C2208) : .cream).padding(.horizontal, 16).padding(.vertical, 10)
            .background(isUser ? Color.gold : .white.opacity(0.16), in: .rect(cornerRadius: 18))
            .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading).padding(isUser ? .leading : .trailing, 60)
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isThinking, let client = limit.client else { return }
        messages.append(.init(role: "user", text: text))
        (draft, isThinking, problem) = ("", true, nil)
        Task {
            defer { isThinking = false }
            do {
                let answer = try await client.ask(service.id, messages)
                messages.append(.init(role: "assistant", text: answer.reply))
                note = answer.remember.isEmpty ? nil : answer.remember
                if answer.decision == .pass { pass = answer.minutes }
                if answer.decision == .hold { hold = answer.status.services.first { $0.id == service.id }?.hold }
            } catch {
                // Asked again with the same words.
                draft = messages.removeLast().text
                problem = error.localizedDescription
            }
        }
    }
}
