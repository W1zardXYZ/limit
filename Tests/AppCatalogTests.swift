import Foundation
import Testing
@testable import Limit

struct AppCatalogTests {
    @Test(arguments: [
        ("https://www.youtube.com/watch?v=1", "youtube"), ("https://M.YouTube.com/", "youtube"), ("http://youtube.com", "youtube"),
        ("https://music.youtube.com/", nil), ("https://notyoutube.com/", nil), ("https://youtube.com.example.org/", nil),
        ("file:///youtube.com", nil), ("chrome-extension://abc/gate.html?url=https://youtube.com", nil),
    ] as [(String, String?)])
    func knowsWhatAPageBelongsTo(address: String, id: String?) throws {
        #expect(AppCatalog.id(for: try #require(URL(string: address))) == id)
    }
}
