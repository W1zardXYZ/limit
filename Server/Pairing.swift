import Foundation

/// Six digits instead of a long key. A connected device shows them, and typing them on a new device connects it.
/// A server without devices prints them, because nobody could show them yet.
actor Pairing {
    struct Invite: Codable, Sendable { var code: String; var seconds: Int }

    private static let lifetime = 10 * 60, tries = 5
    let devices: Devices
    private var code: String?
    private var expires = Date.distantPast
    private var triesLeft = 0

    init(devices: Devices) { self.devices = devices }

    func invite() -> Invite {
        start(until: .now + Double(Self.lifetime))
        return Invite(code: code!, seconds: Self.lifetime)
    }

    func inviteFirstDevice() throws {
        guard try devices.all().isEmpty else { return }
        start(until: .distantFuture)
        // Written directly, since `print` holds lines back when the output is a log file.
        FileHandle.standardOutput.write(Data("\nNo devices yet. Connect the first one with the code \(code!.prefix(3)) \(code!.suffix(3))\n\n".utf8))
    }

    /// The new device's key, or `nil` for a wrong code. A few wrong ones end the code, so it can't be guessed.
    func redeem(_ attempt: String, for name: String) throws -> String? {
        guard let code, expires > .now else { return nil }
        // The first code is only for a server nobody uses yet.
        if expires == .distantFuture, try !devices.all().isEmpty { return nil }
        guard attempt.filter(\.isNumber) == code else {
            triesLeft -= 1
            if triesLeft == 0 {
                self.code = nil
                Task {
                    try? await Task.sleep(for: .seconds(60))
                    try? inviteFirstDevice()
                }
            }
            return nil
        }
        self.code = nil
        return try devices.add(unusedName(like: name))
    }

    private func start(until end: Date) {
        code = String(format: "%06d", Int.random(in: 0..<1_000_000))
        expires = end
        triesLeft = Self.tries
    }

    private func unusedName(like name: String) throws -> String {
        let clean = String(name.filter { !$0.isNewline }.trimmingCharacters(in: .whitespaces).prefix(40)), base = clean.isEmpty ? "Device" : clean
        let taken = Set(try devices.all().map(\.name))
        return taken.contains(base) ? (2...).lazy.map { "\(base) \($0)" }.first { !taken.contains($0) }! : base
    }
}
