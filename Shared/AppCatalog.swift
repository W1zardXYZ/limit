import Foundation

/// The apps and sites Limit knows by name. The scheme reopens the app after a Pass; the addresses are what the browser extension closes.
enum AppCatalog {
    struct Entry: Sendable {
        var app: GuardedApp
        var sites: [String]
        var macApps: [String]

        /// The path can come after a prefix, such as the language in `amazon.de/-/en/gp/video`. Same in `sites.js`.
        func covers(_ page: URL) -> Bool {
            guard page.scheme == "http" || page.scheme == "https", let host = page.host()?.lowercased(), !AppCatalog.exempt.contains(host) else { return false }
            return sites.contains { site in
                let parts = site.lowercased().split(separator: "/", maxSplits: 1), domain = parts[0]
                return (host == domain || host.hasSuffix("." + domain)) && (parts.count == 1 || page.path().lowercased().contains("/" + parts[1]))
            }
        }
    }

    /// A site is a domain with all its subdomains, optionally narrowed by a path.
    static let entries: [Entry] = [
        entry("youtube", "YouTube", "youtube://", ["youtube.com", "youtu.be", "youtube-nocookie.com"]),
        entry("prime", "Prime Video", "aiv://", ["primevideo.com"] + ["amazon.de", "amazon.com", "amazon.co.uk"].flatMap { shop in ["gp/video", "Prime-Video", "Amazon-Video"].map { "\(shop)/\($0)" } }),
        entry("twitch", "Twitch", "twitch://", ["twitch.tv"]),
        entry("beacon", "Beacon", nil, ["beacon.tv"]),
        entry("artstation", "ArtStation", nil, ["artstation.com"]),
        entry("bluesky", "Bluesky", "bluesky://", ["bsky.app"]),
        entry("reddit", "Reddit", "reddit://", ["reddit.com", "redd.it"]),
        entry("pinterest", "Pinterest", "pinterest://", ["pinterest.com", "pinterest.de", "pinterest.at", "pinterest.ch", "pinterest.co.uk", "pinterest.fr", "pin.it"]),
        entry("hackernews", "Hacker News", nil, ["news.ycombinator.com"]),
        entry("instagram", "Instagram", "instagram://", ["instagram.com"]),
        entry("tiktok", "TikTok", "snssdk1233://", ["tiktok.com"]),
        entry("x", "X", "twitter://", ["x.com", "twitter.com"]),
        entry("snapchat", "Snapchat", "snapchat://", ["snapchat.com"]),
        entry("facebook", "Facebook", "fb://", ["facebook.com"]),
        entry("threads", "Threads", "barcelona://", ["threads.com", "threads.net"]),
        entry("discord", "Discord", "discord://", ["discord.com"], macApps: ["com.hnc.Discord"]),
        entry("telegram", "Telegram", "tg://", ["web.telegram.org"], macApps: ["ru.keepcoder.Telegram", "org.telegram.desktop"]),
        entry("whatsapp", "WhatsApp", "whatsapp://", ["web.whatsapp.com"], macApps: ["net.whatsapp.WhatsApp"]),
        entry("netflix", "Netflix", "nflx://", ["netflix.com"]),
        entry("linkedin", "LinkedIn", "linkedin://", ["linkedin.com"]),
    ]

    static let apps = entries.map(\.app)

    static func app(_ id: String) -> GuardedApp? { apps.first { $0.id == id } }

    // The same exceptions as in the browser extension.
    fileprivate static let exempt = ["accounts.youtube.com", "music.youtube.com", "studio.youtube.com"]

    private static func entry(_ id: String, _ name: String, _ scheme: String?, _ sites: [String], macApps: [String] = []) -> Entry {
        Entry(app: GuardedApp(id: id, name: name, urlScheme: scheme), sites: sites, macApps: macApps)
    }
}

extension AppState {
    /// What Limit knows about it, together with what the user added.
    func entry(_ app: GuardedApp) -> AppCatalog.Entry {
        let known = AppCatalog.entries.first { $0.app.id == app.id }, added = additions?.first { $0.id == app.id }
        return AppCatalog.Entry(app: app, sites: (known?.sites ?? []) + (added?.sites ?? []), macApps: (known?.macApps ?? []) + (added?.macApps ?? []))
    }

    var guardedEntries: [AppCatalog.Entry] { guardedApps.map(entry) }

    /// The guarded site a page belongs to.
    func service(for page: URL) -> String? { guardedEntries.first { $0.covers(page) }?.app.id }

    /// Sites and apps of the user's own.
    var ownApps: [GuardedApp] { (additions ?? []).filter { AppCatalog.app($0.id) == nil }.map { GuardedApp(id: $0.id, name: $0.name) } }

    /// Something new from what was typed: an address, or the name of an app on the Mac. `places.js` does the same.
    func addition(from typed: String) throws -> Addition {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines), site = Addition.site(from: text)
        if let site, let page = URL(string: "https://" + site) {
            let known = AppCatalog.entries + ownApps.map(entry)
            if let same = known.first(where: { $0.covers(page) }) { throw AdditionProblem(errorDescription: "That already belongs to \(same.app.name).") }
        }
        if text.isEmpty || site == nil && text.contains(where: { "./".contains($0) }) { throw AdditionProblem(errorDescription: "That address isn't valid.") }
        return Addition(id: "custom-\(UUID().uuidString)", name: String((site ?? text).prefix(40)), sites: site.map { [$0] } ?? [], macApps: site == nil ? [text] : [])
    }
}

struct AdditionProblem: LocalizedError { var errorDescription: String? }
