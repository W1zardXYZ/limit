import Foundation
import Hummingbird

struct DeviceContext: RequestContext {
    var coreContext: CoreRequestContextStorage
    var device = ""
    init(source: Source) { coreContext = .init(source: source) }
}

private struct RequireKey: RouterMiddleware {
    var devices: Devices

    func handle(_ request: Request, context: DeviceContext, next: (Request, DeviceContext) async throws -> Response) async throws -> Response {
        guard let header = request.headers[.authorization], header.hasPrefix("Bearer "), let device = try devices.name(for: String(header.dropFirst(7))) else {
            throw HTTPError(.unauthorized, message: "Unknown device key.")
        }
        var context = context
        context.device = device
        return try await next(request, context)
    }
}

// MARK: What the browser extension sends and gets

struct Status: Codable, Sendable {
    struct Service: Codable, Sendable {
        enum Access: String, Codable, Sendable { case open, pause, closed }
        var id: String
        var name: String
        var sites: [String]
        var access: Access
        /// Milliseconds since 1970, as JavaScript counts.
        var until: Double?
        var reason: String?
        var holdUntil: Double?
        /// Minutes left in today's limit.
        var minutesLeft: Int?
        var minutesToday = 0
        /// Set for a while after time ran out: how many minutes it was.
        var ended: Int?
    }

    var services: [Service]
    var video: VideoSettings
    var pauseSeconds: Int
    var gatekeeper: String
    var longestPass: Int
    var ideas: [String]
    var extraTimeNeedsGatekeeper: Bool
}

private struct KnownApp: Codable { var id: String; var name: String; var urlScheme: String?; var sites: [String]; var macApps: [String] }
private struct VisitRequest: Codable { var service: String; var minutes: Int; var reason: String? }
private struct PairRequest: Codable { var code: String; var name: String }
private struct PairReply: Codable { var key: String }
private struct ServiceRequest: Codable { var service: String }
private struct UsageRequest: Codable { var service: String; var seconds: Double }
private struct EmergencyRequest: Codable { var minutes: Int }
private struct Message: Codable {
    var role: ChatMessage.Role
    var text: String

    static func chat(_ messages: [Message]) throws -> [ChatMessage] {
        let recent = messages.suffix(20).map { ChatMessage(role: $0.role, text: String($0.text.prefix(1000))) }
        guard recent.last?.role == .user else { throw HTTPError(.badRequest, message: "Nothing to answer.") }
        return recent
    }
}
private struct CheckInRequest: Codable { var service: String; var messages: [Message] }
private struct ChatRequest: Codable { var messages: [Message] }
private struct NoteRequest: Codable { var note: String }
private struct CheckInReply: Codable { var reply: String; var decision: Verdict.Decision; var minutes: Int; var remember: String; var status: Status }

struct API: Sendable {
    var hub: Hub
    var devices: Devices
    var pairing: Pairing
    var model: ModelStore

    func router() -> Router<DeviceContext> {
        let router = Router(context: DeviceContext.self)
        router.get("health") { _, _ in "ok" }
        router.post("pair") { request, _ in
            let pair: PairRequest = try await body(request, limit: 1024)
            guard let key = try await pairing.redeem(pair.code, for: pair.name) else { throw HTTPError(.unauthorized, message: "That code isn't right, or it has expired.") }
            return try json(PairReply(key: key))
        }
        let api = router.group("api").add(middleware: RequireKey(devices: devices))

        api.get("status") { _, _ in try await json(status()) }
        api.get("state") { _, context in try await json(hub.sync(SyncRequest(changes: []), by: context.device)) }
        api.post("invite") { _, _ in try json(await pairing.invite()) }
        api.get("catalog") { _, _ in try json(AppCatalog.entries.map { KnownApp(id: $0.app.id, name: $0.app.name, urlScheme: $0.app.urlScheme, sites: $0.sites, macApps: $0.macApps) }) }
        api.get("log") { request, _ in
            let count = request.uri.queryParameters.get("last", as: Int.self) ?? 100
            return try json(await hub.log(last: min(max(count, 1), 1000)), dates: .iso8601)
        }
        api.post("sync") { request, context in try await json(hub.sync(body(request), by: context.device)) }

        api.post("visit") { request, context in
            let visit: VisitRequest = try await body(request)
            let app = try await guarded(visit.service)
            guard case .pause = await hub.state.access(for: app.id, at: .now) else { throw HTTPError(.conflict, message: "\(app.name) can't be opened that way right now.") }
            var longest = 240, reason: String?
            if await hub.state.justEnded(app.id, at: .now) != nil {
                if await hub.state.extraTimeNeedsGatekeeper == true { throw HTTPError(.conflict, message: "Ask \(await hub.state.gatekeeper.name) for more time.") }
                reason = visit.reason?.trimmingCharacters(in: .whitespacesAndNewlines)
                guard reason?.isEmpty == false else { throw HTTPError(.badRequest, message: "Say what you need more time for.") }
                longest = AppState.longestExtraTime
            }
            try await hub.update(by: context.device) { [longest, reason] in $0.visit(app.id, minutes: min(max(visit.minutes, 1), longest), reason: reason, at: .now) }
            return try await json(status())
        }

        api.post("leave") { request, context in
            let app = try await guarded((body(request) as ServiceRequest).service)
            try await hub.update(by: context.device) { state in
                let now = Date.now
                for index in state.visits.indices where state.visits[index].appID == app.id && state.visits[index].end > now { state.visits[index].end = now }
                for index in state.passes.indices where state.passes[index].appID == app.id && state.passes[index].end > now { state.passes[index].end = now }
            }
            return try await json(status())
        }

        api.post("checkin") { request, context in
            let checkIn: CheckInRequest = try await body(request)
            let app = try await guarded(checkIn.service), state = await hub.state, now = Date.now
            guard state.activeHold(for: app.id, at: now) == nil else { throw HTTPError(.conflict, message: "\(app.name) is on hold.") }
            let messages = try Message.chat(checkIn.messages), gatekeeper = await model.gatekeeper(state.gatekeeper)
            let verdict = try await answering { try await gatekeeper.checkIn(app, reason: state.blockReason(for: app.id, at: now), messages: messages, state: state, now: now) }
            let reason = messages.reasonGiven
            switch verdict.decision {
            case .ask: break
            case .pass: await hub.offer(app.id, minutes: verdict.minutes, reason: reason, to: context.device)
            case .hold: try await hub.update(by: context.device) { $0.hold(app, reason: reason, at: .now) }
            }
            return try await json(CheckInReply(reply: verdict.reply, decision: verdict.decision, minutes: verdict.minutes, remember: verdict.remember, status: status()))
        }

        api.post("chat") { request, _ in
            let messages = try Message.chat((await body(request) as ChatRequest).messages), gatekeeper = await model.gatekeeper(await hub.state.gatekeeper)
            return try json(["reply": try await answering { try await gatekeeper.chat(messages: messages) }])
        }

        // Something the Gatekeeper noticed and the user agreed to keep.
        api.post("remember") { request, context in
            let note = String((try await body(request) as NoteRequest).note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
            guard !note.isEmpty else { throw HTTPError(.badRequest, message: "Nothing to remember.") }
            try await hub.update(by: context.device) { if !$0.gatekeeper.memory.contains(note) { $0.gatekeeper.memory.append(note) } }
            return try await json(status())
        }

        api.get("prompt") { _, _ in try json(Prompt.Parts()) }
        api.get("model") { _, _ in try json(await model.info) }
        api.post("model") { request, _ in
            try await model.save(body(request, limit: 16 * 1024))
            return try json(await model.info)
        }
        api.post("model/find") { request, _ in
            let edit: ModelEdit = try await body(request, limit: 16 * 1024)
            return try json(["models": try await answering { try await model.models(edit) }])
        }
        api.post("model/test") { _, _ in
            let gatekeeper = await model.gatekeeper(await hub.state.gatekeeper)
            return try json(try await answering { try await gatekeeper.test() })
        }

        api.post("pass") { request, context in
            let app = try await guarded((body(request) as ServiceRequest).service)
            guard try await hub.takeOffer(app, by: context.device) else { throw HTTPError(.conflict, message: "That pass has expired. Ask again.") }
            return try await json(status())
        }

        api.post("emergency") { request, context in
            let minutes = (try await body(request) as EmergencyRequest).minutes
            guard [30, 60, 1440].contains(minutes) else { throw HTTPError(.badRequest, message: "30, 60 or 1440 minutes.") }
            try await hub.update(by: context.device) { $0.passes.append(Pass(appID: nil, start: .now, end: .now + Double(minutes) * 60)) }
            return try await json(status())
        }

        api.post("usage") { request, context in
            let usage: UsageRequest = try await body(request)
            let app = try await guarded(usage.service)
            try await hub.update(by: context.device) { $0.used(app.id, for: min(max(usage.seconds, 0), 120), until: .now) }
            return try await json(status())
        }
        return router
    }

    /// The model's troubles are explained to the user, not logged as ours.
    private func answering<Value: Sendable>(_ work: () async throws -> Value) async throws -> Value {
        do { return try await work() } catch let error as GatekeeperError { throw HTTPError(.badGateway, message: error.localizedDescription) }
    }

    private func guarded(_ id: String) async throws -> GuardedApp {
        guard let app = await hub.state.app(id) else { throw HTTPError(.notFound, message: "No rule covers that.") }
        return app
    }

    private func status() async -> Status {
        let state = await hub.state, now = Date.now
        func milliseconds(_ date: Date) -> Double { (date.timeIntervalSince1970 * 1000).rounded() }
        let services = state.guardedApps.compactMap { app -> Status.Service? in
            let entry = state.entry(app)
            // Something only an iPhone has.
            guard !entry.sites.isEmpty || !entry.macApps.isEmpty else { return nil }
            var service = Status.Service(id: app.id, name: app.name, sites: entry.sites, access: .open)
            switch state.access(for: app.id, at: now) {
            case .open(let until): service.until = until.map(milliseconds)
            case .pause: service.access = .pause
            case .closed(let reason): (service.access, service.reason) = (.closed, reason.boundary)
            }
            service.holdUntil = state.activeHold(for: app.id, at: now).map { milliseconds($0.end) }
            service.ended = state.justEnded(app.id, at: now)?.minutes
            if let today = Calendar.current.dateInterval(of: .day, for: now) { service.minutesToday = Int(state.usage(of: [app.id], in: today, now: now) / 60) }
            service.minutesLeft = state.timeLeft(for: app.id, at: now).map { Int($0 / 60) }
            return service
        }
        return Status(services: services, video: state.video, pauseSeconds: state.pauseSeconds, gatekeeper: state.gatekeeper.name, longestPass: state.gatekeeper.longestPass,
                      ideas: state.ideas ?? [], extraTimeNeedsGatekeeper: state.extraTimeNeedsGatekeeper ?? false)
    }
}

private func body<Value: Decodable>(_ request: Request, limit: Int = 8 * 1024 * 1024) async throws -> Value {
    let buffer = try await request.body.collect(upTo: limit)
    do { return try JSONDecoder().decode(Value.self, from: Data(buffer.readableBytesView)) } catch { throw HTTPError(.badRequest, message: "That request couldn't be read.") }
}

private func json(_ value: some Encodable, dates: JSONEncoder.DateEncodingStrategy = .deferredToDate) throws -> Response {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = dates
    return Response(status: .ok, headers: [.contentType: "application/json", .cacheControl: "no-store"], body: .init(byteBuffer: ByteBuffer(bytes: try encoder.encode(value))))
}
