import Testing
@testable import Limit

struct ServerAddressTests {
    @Test(arguments: [
        ("limit.example.com", "https://limit.example.com"), (" https://limit.example.com/ ", "https://limit.example.com"), ("http://limit.example.com/api", "http://limit.example.com"),
        ("192.168.1.70:8430", "http://192.168.1.70:8430"), ("192.168.1.70", "http://192.168.1.70"), ("server:8430", "http://server:8430"), ("server.local", "http://server.local"),
        ("http://[fd00::1]:8430", "http://[fd00::1]:8430"),
    ])
    func completes(typed: String, expected: String) throws { #expect(try SyncClient.address(from: typed) == expected) }

    @Test(arguments: ["", "ftp://server", "https://", "not an address"])
    func refuses(typed: String) { #expect(throws: SyncClient.SyncError.self) { try SyncClient.address(from: typed) } }
}
