import Foundation
import Testing

struct FilterTests {
    private let now = Date(timeIntervalSince1970: 1_000)
    private let sites = ClosedSites(services: [
        .init(id: "youtube", sites: ["youtube.com", "youtu.be"], access: .open, until: 1_060_000),
        .init(id: "prime", sites: ["primevideo.com", "amazon.de/gp/video"], access: .closed),
    ])

    @Test func matchesDomainsButNotLookalikesOrParts() {
        #expect(sites.service(for: "www.YouTube.com.")?.id == "youtube")
        #expect(sites.service(for: "notyoutube.com") == nil)
        #expect(sites.service(for: "accounts.youtube.com") == nil)
        #expect(sites.service(for: "www.amazon.de") == nil, "shopping stays open")
    }

    @Test func openTimeEndsWithoutTheServer() {
        #expect(sites.isOpen("youtube", at: now) && !sites.isOpen("youtube", at: now + 61))
        #expect(!sites.isOpen("prime", at: now))
    }

    @Test func readsTheServerName() {
        let hello = Self.hello(name: "www.youtube.com")
        #expect(ServerName(firstBytes: Self.records(hello, size: 5_000)) == .found("www.youtube.com"))
        #expect(ServerName(firstBytes: Self.records(hello, size: 60)) == .found("www.youtube.com"), "split over records")
        #expect(ServerName(firstBytes: Self.records(hello, size: 5_000).prefix(1_000)) == .incomplete)
        #expect(ServerName(firstBytes: Self.records(Self.hello(name: nil), size: 5_000)) == .missing)
        #expect(ServerName(firstBytes: Data("GET / HTTP/1.1\r\n".utf8)) == .missing)
        #expect(ServerName(firstBytes: Data()) == .incomplete)
    }

    @Test func survivesDamagedGreetings() {
        let good = [UInt8](Self.records(Self.hello(name: "www.youtube.com"), size: 5_000))
        for index in good.indices.prefix(120) {
            for value: UInt8 in [0, 1, 0x7F, 0xFF] {
                var bytes = good
                bytes[index] = value
                _ = ServerName(firstBytes: Data(bytes))
            }
        }
    }

    private static func sized(_ bytes: [UInt8], _ width: Int) -> [UInt8] { (0..<width).reversed().map { UInt8(bytes.count >> ($0 * 8) & 0xFF) } + bytes }

    /// A greeting like a browser's, with a big key before the name.
    private static func hello(name: String?) -> [UInt8] {
        var extensions: [UInt8] = [0, 51] + sized([UInt8](repeating: 7, count: 1_200), 2)
        if let name { extensions += [0, 0] + sized(sized([0] + sized([UInt8](name.utf8), 2), 2), 2) }
        let body: [UInt8] = [3, 3] + [UInt8](repeating: 9, count: 32) + sized([UInt8](repeating: 1, count: 32), 1) + sized([0x13, 1], 2) + sized([0], 1) + sized(extensions, 2)
        return [1] + sized(body, 3)
    }

    private static func records(_ bytes: [UInt8], size: Int) -> Data {
        stride(from: 0, to: bytes.count, by: size).reduce(into: Data()) { $0 += [0x16, 3, 1] + sized([UInt8](bytes[$1..<min($1 + size, bytes.count)]), 2) }
    }
}
