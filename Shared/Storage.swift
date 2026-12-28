import Foundation

/// One JSON file, written only by the app. Extensions read it and answer through `Signals`.
enum Storage {
    #if SCREEN_TIME
    static let appGroup = "group.dev.w1zard.limit"
    #endif

    /// `URL.applicationSupportDirectory` doesn't exist on Linux.
    static var supportFolder: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0] }

    static var fileURL: URL {
        #if SCREEN_TIME
        let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) ?? supportFolder
        #else
        let folder = supportFolder
        #endif
        return folder.appending(path: "limit.json")
    }

    static func load(from url: URL = fileURL) -> AppState? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(AppState.self, from: data)
    }

    /// Keeps an unreadable file aside instead of letting the next save replace it.
    static func loadOrStartFresh(from url: URL = fileURL) -> AppState {
        if let state = load(from: url) { return state }
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.moveItem(at: url, to: url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json"))
        }
        return AppState()
    }

    private static var options: Data.WritingOptions {
        #if os(iOS)
        [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        .atomic
        #endif
    }

    static func save(_ state: AppState, to url: URL = fileURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Readable after first unlock, so automations and extensions work on a locked phone.
        try JSONEncoder().encode(state).write(to: url, options: options)
    }
}
