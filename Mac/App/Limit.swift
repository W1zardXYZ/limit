import AppKit
import ServiceManagement

/// Keeps the connection and the server's last answer.
@MainActor @Observable
final class Limit {
    private(set) var status: Client.Status?
    /// Everything the server knows, for the same screens as on the iPhone.
    let store = AppStore(state: AppState())
    private(set) var problem: String?
    private(set) var client: Client?
    private(set) var runsServer: Bool
    @ObservationIgnored private let server = LocalServer()
    @ObservationIgnored private lazy var watch = Watch(limit: self)
    @ObservationIgnored private var loop: Task<Void, Never>?

    init() {
        runsServer = LocalServer.isIncluded && UserDefaults.standard.string(forKey: "server") == nil
    }

    func start() {
        guard loop == nil else { return }
        // A new rule or session counts at once, not at the next look.
        store.hasSent = { [weak self] in Task { await self?.refresh() } }
        loop = Task {
            await connect()
            watch.start()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                await refresh()
            }
        }
    }

    func quit() { server.stop() }

    // MARK: Connection

    /// Uses the server on this Mac unless another one was chosen.
    private func connect() async {
        let address = UserDefaults.standard.string(forKey: "server") ?? LocalServer.address
        if let key = Keychain.read(.deviceKey, for: address) { use(Client(address: address, key: key)) }
        await refresh()
    }

    func refresh() async {
        do {
            if runsServer { try await server.start() }
            if client == nil, runsServer { try await addThisMac() }
            guard let client else { return }
            do { status = try await client.status() } catch Client.Problem.unknownKey where runsServer {
                try await addThisMac()
                status = try await self.client?.status()
            }
            try await store.syncNow()
            problem = nil
        } catch is CancellationError {} catch { problem = error.localizedDescription }
    }

    private func addThisMac() async throws { use(Client(address: LocalServer.address, key: try await server.key())) }

    private func use(_ new: Client) {
        if Keychain.read(.deviceKey, for: new.address) != new.key { Keychain.store(new.key, as: .deviceKey, for: new.address) }
        client = new
        store.follow(new.address)
    }

    func connect(to address: String, code: String) async throws {
        let address = try SyncClient.address(from: address), new = try await Client.pair(code: code.filter(\.isNumber), at: address)
        // A server that is still empty gets what this Mac has. One in use already has its own rules.
        if store.sync?.lastSync != nil, let mine = Change(from: AppState(), to: store.state), try await SyncClient.send([], to: address, key: new.key).state.rules.isEmpty {
            _ = try await SyncClient.send([mine], to: address, key: new.key, timeout: 30)
        }
        UserDefaults.standard.set(address, forKey: "server")
        runsServer = false
        server.stop()
        use(new)
        await refresh()
    }

    func useThisMac() async {
        UserDefaults.standard.removeObject(forKey: "server")
        (runsServer, client, status) = (true, nil, nil)
        await connect()
    }

    // MARK: Actions

    /// Runs a request that answers with the new status. Returns whether it worked.
    @discardableResult
    func send(_ request: (Client) async throws -> Client.Status) async -> Bool {
        guard let client else { return false }
        do {
            status = try await request(client)
            problem = nil
            Task { try? await store.syncNow() }
            return true
        } catch { problem = error.localizedDescription; return false }
    }

    // MARK: Login

    var opensAtLogin: Bool {
        get { access(keyPath: \.opensAtLogin); return SMAppService.mainApp.status == .enabled }
        set {
            withMutation(keyPath: \.opensAtLogin) {
                do { try newValue ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() } catch { problem = error.localizedDescription }
            }
        }
    }
}
