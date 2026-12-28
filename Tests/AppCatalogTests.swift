import Foundation
import Testing
@testable import Limit

struct AppCatalogTests {
    private func state(_ kind: Rule.Kind = .pause, additions: [Addition]? = nil) -> AppState {
        var state = AppState()
        state.additions = additions
        state.rules = [Rule(kind: kind, apps: AppCatalog.apps + state.ownApps)]
        return state
    }

    @Test(arguments: [
        ("https://www.youtube.com/watch?v=1", "youtube"), ("https://M.YouTube.com/", "youtube"), ("http://youtube.com", "youtube"),
        ("https://music.youtube.com/", nil), ("https://notyoutube.com/", nil), ("https://youtube.com.example.org/", nil),
        ("file:///youtube.com", nil), ("chrome-extension://abc/gate.html?url=https://youtube.com", nil),
        ("https://www.amazon.de/-/en/Amazon-Video/", "prime"), ("https://www.amazon.de/-/en/gp/video/storefront", "prime"), ("https://www.amazon.com/amazon-video/b?node=1", "prime"),
        ("https://www.amazon.de/dp/B000", nil), ("https://www.amazon.de/s?k=/gp/video", nil),
        ("https://play.example.com/fun/today", "own"), ("https://example.com/work", nil),
    ] as [(String, String?)])
    func knowsWhatAPageBelongsTo(address: String, id: String?) throws {
        let state = state(additions: [Addition(id: "own", name: "Fun", sites: ["example.com/fun"])])
        #expect(state.service(for: try #require(URL(string: address))) == id)
    }

    @Test func onlyGuardedSitesCount() throws {
        #expect(AppState().service(for: try #require(URL(string: "https://youtube.com/"))) == nil)
    }

    @Test(arguments: [
        ("https://www.Example.com/", "example.com"), ("example.com/Fun/?a=1#b", "example.com/Fun"), (" news.example.co.uk ", "news.example.co.uk"), ("https://www.amazon.de/-/en/Amazon-Video/", "amazon.de/-/en/Amazon-Video"),
        ("Steam", nil), ("", nil), ("ftp://example.com", nil), ("two words.com", nil), ("example..com", nil), (".com", nil),
    ] as [(String, String?)])
    func readsTypedAddresses(typed: String, site: String?) { #expect(Addition.site(from: typed) == site) }

    @Test func additionsTravelAndAreCleaned() throws {
        var new = AppState()
        new.additions = [Addition(id: "prime", name: "Prime Video", sites: ["https://www.example.com/tv/", "example.com/tv", "nonsense"], macApps: [" TV ", ""])]
        let change = try JSONDecoder().decode(Change.self, from: JSONEncoder().encode(try #require(Change(from: AppState(), to: new))))
        var other = AppState()
        other.apply(change)
        #expect(other.additions == [Addition(id: "prime", name: "Prime Video", sites: ["example.com/tv"], macApps: ["TV"])])
        new.additions = [Addition(id: "prime", name: "Prime Video")]
        other.apply(try #require(Change(from: other, to: new)))
        #expect(other.additions == [], "nothing added is no entry")
    }

    @Test func closedThingsKeepTheirAddresses() throws {
        let own = Addition(id: "own", name: "Fun", sites: ["example.com"], macApps: ["Steam"])
        for (kind, isClosed) in [(Rule.Kind.schedule(start: 0, end: 1439), true), (.pause, false)] {
            let noon = try #require(Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: .now))
            var now = state(kind, additions: [own]), wanted = now
            wanted.additions = [Addition(id: "own", name: "Fun", sites: ["example.org"])]
            now.apply(try #require(Change(from: now, to: wanted)).respectingLocks(of: now, at: noon))
            #expect(now.additions?.first?.sites == (isClosed ? ["example.com", "example.org"] : ["example.org"]))
            #expect(now.additions?.first?.macApps == (isClosed ? ["Steam"] : []))
            let before = now
            wanted.additions = []
            now.apply(try #require(Change(from: before, to: wanted)).respectingLocks(of: now, at: noon))
            #expect(now.additions?.isEmpty == !isClosed)
        }
    }
}
