import Foundation

/// The Limit server inside this app. It runs as long as the app does.
@MainActor
final class LocalServer {
    private static let environment = ProcessInfo.processInfo.environment
    static var address: String { "http://127.0.0.1:\(environment["LIMIT_PORT"] ?? "8430")" }
    private static var program: URL { Bundle.main.bundleURL.appending(path: "Contents/Helpers/limit-server") }
    static var isIncluded: Bool { FileManager.default.isExecutableFile(atPath: program.path) }

    private var process: Process?

    /// Leaves a server alone that is already running, such as one started in a terminal.
    func start() async throws {
        if process?.isRunning == true { return }
        guard await !Client.answers(at: Self.address) else { return }
        let log = URL.libraryDirectory.appending(path: "Logs/Limit Server.log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let server = Process()
        server.executableURL = Self.program
        // The server ends with this app, also when the app crashes or is replaced by a newer one.
        server.standardInput = Pipe()
        server.environment = Self.environment.merging(["LIMIT_FOLLOWS_INPUT": "1"]) { $1 }
        if let output = try? FileHandle(forWritingTo: log) { (server.standardOutput, server.standardError) = (output, output) }
        try server.run()
        process = server
        for _ in 0..<40 {
            if await Client.answers(at: Self.address) { return }
            try await Task.sleep(for: .milliseconds(150))
        }
        throw Client.Problem.unreachable
    }

    func stop() {
        process?.terminate()
        process = nil
    }

    /// A key for this Mac. An old one under the same name is replaced, since it can't be read again.
    func key() async throws -> String {
        let name = "Limit for Mac"
        _ = try? await Self.run("remove", name)
        return try await Self.run("add", name)
    }

    @concurrent
    private static func run(_ arguments: String...) async throws -> String {
        let command = Process(), output = Pipe()
        command.executableURL = await program
        command.arguments = arguments
        command.standardOutput = output
        command.standardError = Pipe()
        try command.run()
        let text = String(decoding: try output.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        command.waitUntilExit()
        guard command.terminationStatus == 0 else { throw Client.Problem.server("The server couldn't add this Mac.") }
        return text
    }
}
