import Foundation

/// The apps and sites Limit knows by name. The scheme reopens the app after a Pass; the addresses are what the browser extension closes.
enum AppCatalog {
    struct Entry { var app: GuardedApp; var sites: [String]; var macApps: [String] }

    /// A site is a domain with all its subdomains, optionally narrowed by a path.
    static let entries: [Entry] = [
        entry("youtube", "YouTube", "youtube://", ["youtube.com", "youtu.be", "youtube-nocookie.com"]),
        entry("prime", "Prime Video", "aiv://", ["primevideo.com", "amazon.de/gp/video", "amazon.com/gp/video", "amazon.de/Prime-Video", "amazon.com/Prime-Video"]),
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
    private static let exempt = ["accounts.youtube.com", "music.youtube.com", "studio.youtube.com"]

    /// What a page belongs to.
    static func id(for page: URL) -> String? {
        guard page.scheme == "http" || page.scheme == "https", let host = page.host()?.lowercased(), !exempt.contains(host) else { return nil }
        return entries.first { entry in
            entry.sites.contains { site in
                let parts = site.split(separator: "/", maxSplits: 1), domain = parts[0]
                return (host == domain || host.hasSuffix("." + domain)) && (parts.count == 1 || page.path().hasPrefix("/" + parts[1]))
            }
        }?.app.id
    }

    private static func entry(_ id: String, _ name: String, _ scheme: String?, _ sites: [String], macApps: [String] = []) -> Entry {
        Entry(app: GuardedApp(id: id, name: name, urlScheme: scheme), sites: sites, macApps: macApps)
    }
}
