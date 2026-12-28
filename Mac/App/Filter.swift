#if FILTER // Needs a paid Apple account, see README.
import NetworkExtension
import SystemExtensions

/// Installs the system extension and hands it the server's address.
@MainActor @Observable
final class Filter: NSObject, OSSystemExtensionRequestDelegate {
    private(set) var isOn = false
    private(set) var isBusy = false
    private(set) var message: String?
    @ObservationIgnored private var activation: CheckedContinuation<Void, Error>?

    func load() async -> (server: String, key: String)? {
        let manager = NEFilterManager.shared()
        try? await manager.loadFromPreferences()
        isOn = manager.isEnabled
        guard let settings = manager.providerConfiguration?.vendorConfiguration, let server = settings["server"] as? String, let key = settings["key"] as? String else { return nil }
        return (server, key)
    }

    func turnOn(server: String, key: String) async {
        isBusy = true
        message = nil
        defer { isBusy = false }
        do {
            let server = server.trimmingCharacters(in: ["/", " "]), key = key.trimmingCharacters(in: .whitespacesAndNewlines)
            try await check(server: server, key: key)
            try await activate()
            let manager = NEFilterManager.shared()
            try await manager.loadFromPreferences()
            let configuration = NEFilterProviderConfiguration()
            configuration.filterSockets = true
            configuration.vendorConfiguration = ["server": server, "key": key]
            manager.providerConfiguration = configuration
            manager.localizedDescription = "Limit"
            manager.isEnabled = true
            try await manager.saveToPreferences()
            isOn = true
            message = nil
        } catch { message = error.localizedDescription }
    }

    private struct Problem: LocalizedError { var errorDescription: String? }

    private func check(server: String, key: String) async throws {
        guard let url = URL(string: server), url.host() != nil else { throw Problem(errorDescription: "That server address isn't valid.") }
        var request = URLRequest(url: url.appending(path: "api/status"), timeoutInterval: 8)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let (_, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode
        if code == 401 { throw Problem(errorDescription: "The server doesn't know this device key.") }
        if code != 200 { throw Problem(errorDescription: "The server answered with error \(code ?? 0).") }
    }

    private func activate() async throws {
        let request = OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier: "dev.w1zard.limit.mac.filter", queue: .main)
        request.delegate = self
        try await withCheckedThrowingContinuation { continuation in
            activation = continuation
            OSSystemExtensionManager.shared.submitRequest(request)
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        activation?.resume(with: result)
        activation = nil
    }

    nonisolated func request(_ request: OSSystemExtensionRequest, actionForReplacingExtension existing: OSSystemExtensionProperties, withExtension ext: OSSystemExtensionProperties) -> OSSystemExtensionRequest.ReplacementAction { .replace }

    nonisolated func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        MainActor.assumeIsolated { message = "Allow Limit in System Settings, under General, Login Items & Extensions." }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        MainActor.assumeIsolated {
            finish(result == .completed ? .success(()) : .failure(Problem(errorDescription: "Restart your Mac to finish installing the filter.")))
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        MainActor.assumeIsolated { finish(.failure(error)) }
    }
}
#endif
