import NetworkExtension
import os

/// Sees every connection any app on this Mac opens, and drops those to services that aren't open.
final class FilterProvider: NEFilterDataProvider, @unchecked Sendable {
    private struct State {
        var sites = ClosedSites()
        var checked = Date.distantPast
        /// Connections to guarded services that are let through for now, by service.
        var watched: [UUID: String] = [:]
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private var polling: Task<Void, Never>?
    /// The last answer survives a restart, so being offline doesn't open anything.
    private let saved = URL.applicationSupportDirectory.appending(path: "limit-status.json")

    override func startFilter(completionHandler: @escaping @Sendable (Error?) -> Void) {
        if let data = try? Data(contentsOf: saved), let sites = try? JSONDecoder().decode(ClosedSites.self, from: data) { state.withLock { $0.sites = sites } }
        polling = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(10))
            }
        }
        let outgoing = NENetworkRule(remoteNetworkEndpoint: nil, remotePrefix: 0, localNetworkEndpoint: nil, localPrefix: 0, protocol: .any, direction: .outbound)
        apply(NEFilterSettings(rules: [NEFilterRule(networkRule: outgoing, action: .filterData)], defaultAction: .allow), completionHandler: completionHandler)
    }

    override func stopFilter(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        polling?.cancel()
        completionHandler()
    }

    override func handleNewFlow(_ flow: NEFilterFlow) -> NEFilterNewFlowVerdict {
        guard let flow = flow as? NEFilterSocketFlow else { return .allow() }
        if let host = flow.url?.host() ?? flow.remoteHostname, !Self.isAddress(host) {
            guard let service = state.withLock({ $0.sites.service(for: host) }) else { return .allow() }
            return decide(service.id, flow, open: Self.watch, closed: .drop(), wait: .pause())
        }
        guard case .hostPort(_, let port)? = flow.remoteFlowEndpoint, port == 443 else { return .allow() }
        // QUIC hides the name. Without it browsers use a plain encrypted connection, where the name can be read.
        if flow.socketProtocol == IPPROTO_UDP { return state.withLock { $0.sites.services.isEmpty } ? .allow() : .drop() }
        return .filterDataVerdict(withFilterInbound: false, peekInboundBytes: 0, filterOutbound: true, peekOutboundBytes: 16_384)
    }

    override func handleOutboundData(from flow: NEFilterFlow, readBytesStartOffset offset: Int, readBytes: Data) -> NEFilterDataVerdict {
        if let id = watchedService(of: flow) { return recheck(id, readBytes) }
        switch ServerName(firstBytes: readBytes) {
        case .incomplete where readBytes.count < 16_384: return NEFilterDataVerdict(passBytes: 0, peekBytes: 16_384)
        case .found(let host):
            guard let service = state.withLock({ $0.sites.service(for: host) }) else { return .allow() }
            let pass = NEFilterDataVerdict(passBytes: readBytes.count, peekBytes: .max)
            pass.shouldReport = true
            return decide(service.id, flow, open: pass, closed: .drop(), wait: .pause())
        case .incomplete, .missing: return .allow()
        }
    }

    override func handleInboundData(from flow: NEFilterFlow, readBytesStartOffset offset: Int, readBytes: Data) -> NEFilterDataVerdict {
        guard let id = watchedService(of: flow) else { return .allow() }
        return recheck(id, readBytes)
    }

    override func handle(_ report: NEFilterReport) {
        guard report.event == .flowClosed, let id = report.flow?.identifier else { return }
        state.withLock { _ = $0.watched.removeValue(forKey: id) }
    }

    // MARK: Deciding

    /// Keeps an eye on an open connection, so it ends with the time.
    private static var watch: NEFilterNewFlowVerdict {
        let verdict = NEFilterNewFlowVerdict.filterDataVerdict(withFilterInbound: true, peekInboundBytes: .max, filterOutbound: true, peekOutboundBytes: .max)
        verdict.shouldReport = true
        return verdict
    }

    private func watchedService(of flow: NEFilterFlow) -> String? {
        let connection = flow.identifier
        return state.withLock { $0.watched[connection] }
    }

    private func recheck(_ id: String, _ data: Data) -> NEFilterDataVerdict {
        state.withLock { $0.sites.isOpen(id) } ? NEFilterDataVerdict(passBytes: data.count, peekBytes: .max) : .drop()
    }

    /// If it looks closed, asks the server again before refusing: it may have been opened a moment ago.
    private func decide<Verdict: NEFilterVerdict>(_ id: String, _ flow: NEFilterFlow, open: Verdict, closed: Verdict, wait: Verdict) -> Verdict {
        let connection = flow.identifier
        let (isOpen, isFresh) = state.withLock { state in
            let isOpen = state.sites.isOpen(id)
            if isOpen { state.watched[connection] = id }
            return (isOpen, state.checked.timeIntervalSinceNow > -1)
        }
        if isOpen || isFresh { return isOpen ? open : closed }
        nonisolated(unsafe) let (flow, open, closed) = (flow, open, closed)
        Task {
            await refresh()
            let isOpen = state.withLock { state in
                let isOpen = state.sites.isOpen(id)
                if isOpen { state.watched[connection] = id }
                return isOpen
            }
            resumeFlow(flow, with: isOpen ? open : closed)
        }
        return wait
    }

    private static func isAddress(_ host: String) -> Bool { host.contains(":") || host.allSatisfy { $0.isNumber || $0 == "." } }

    private func refresh() async {
        guard let settings = filterConfiguration.vendorConfiguration, let server = settings["server"] as? String, let key = settings["key"] as? String,
              let url = URL(string: server)?.appending(path: "api/status") else { return }
        var request = URLRequest(url: url, timeoutInterval: 3)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let answer = try? await URLSession.shared.data(for: request)
        state.withLock { $0.checked = .now }
        guard let (data, response) = answer, (response as? HTTPURLResponse)?.statusCode == 200, let sites = try? JSONDecoder().decode(ClosedSites.self, from: data) else { return }
        state.withLock { $0.sites = sites }
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(sites).write(to: saved, options: .atomic)
    }
}
