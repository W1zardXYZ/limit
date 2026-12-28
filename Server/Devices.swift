import Crypto
import Foundation

/// One key per device. Only hashes are stored, and the file is read on every request, so removing a device works at once.
struct Devices: Sendable {
    struct Entry: Codable { var name: String; var hash: String }
    var url: URL

    init(folder: URL) { url = folder.appending(path: "devices.json") }

    func all() throws -> [Entry] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([Entry].self, from: Data(contentsOf: url))
    }

    func name(for key: String) throws -> String? {
        let hash = Self.hash(key)
        return try all().first { $0.hash == hash }?.name
    }

    /// Returns the new key. It can't be shown again.
    func add(_ name: String) throws -> String {
        var entries = try all()
        guard !entries.contains(where: { $0.name == name }) else { throw Problem.exists(name) }
        let key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        entries.append(Entry(name: name, hash: Self.hash(key)))
        try save(entries)
        return key
    }

    func remove(_ name: String) throws {
        let entries = try all(), rest = entries.filter { $0.name != name }
        guard rest.count < entries.count else { throw Problem.unknown(name) }
        try save(rest)
    }

    private func save(_ entries: [Entry]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(entries).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private static func hash(_ key: String) -> String { SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined() }

    enum Problem: Error, CustomStringConvertible {
        case exists(String), unknown(String)
        var description: String {
            switch self {
            case .exists(let name): "There is already a device called \(name). Remove it first or pick another name."
            case .unknown(let name): "There is no device called \(name)."
            }
        }
    }
}
