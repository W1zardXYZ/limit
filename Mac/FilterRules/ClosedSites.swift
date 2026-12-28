import Foundation

/// The server's last word on which services are open, for connections instead of pages.
struct ClosedSites: Codable, Equatable {
    struct Service: Codable, Equatable {
        enum Access: String, Codable { case open, pause, closed }
        var id: String
        /// Domains. An entry with a path covers only part of a site, which a connection doesn't reveal, so the browser extension handles it.
        var sites: [String]
        var access: Access
        /// Milliseconds since 1970.
        var until: Double?
    }

    var services: [Service] = []
    // The same exceptions as in the browser extension.
    private static let exempt = ["accounts.youtube.com", "music.youtube.com", "studio.youtube.com"]

    func service(for host: String) -> Service? {
        let host = host.lowercased().trimmingCharacters(in: ["."])
        guard !Self.exempt.contains(host) else { return nil }
        return services.first { $0.sites.contains { host == $0 || host.hasSuffix("." + $0) } }
    }

    func isOpen(_ id: String, at now: Date = .now) -> Bool {
        guard let service = services.first(where: { $0.id == id }) else { return true }
        return service.access == .open && service.until.map { $0 > now.timeIntervalSince1970 * 1000 } ?? true
    }
}
