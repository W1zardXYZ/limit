import Foundation

/// The site a browser asks for at the start of an encrypted connection. Browsers that look up addresses themselves
/// give the system no name, so this is the only place to read it.
enum ServerName: Equatable {
    case found(String), incomplete, missing

    init(firstBytes data: Data) {
        var reader = Reader(bytes: [UInt8](data))
        self = (try? reader.serverName()) ?? .incomplete
        if case .incomplete = self, let first = data.first, first != 0x16 { self = .missing }
    }

    private struct Reader {
        struct End: Error {}
        var bytes: [UInt8]
        var position = 0

        mutating func number(_ size: Int) throws -> Int { try take(size).reduce(0) { $0 << 8 | Int($1) } }

        mutating func take(_ count: Int) throws -> ArraySlice<UInt8> {
            guard position + count <= bytes.count else { throw End() }
            defer { position += count }
            return bytes[position..<position + count]
        }

        mutating func serverName() throws -> ServerName {
            // A long greeting can be spread over several records. Join them first.
            var greeting: [UInt8] = [], length = 4
            while greeting.count < length {
                guard try number(1) == 0x16 else { return .missing }
                _ = try take(2)
                greeting += try take(number(2))
                if greeting.count >= 4 { length = 4 + greeting[1...3].reduce(0) { $0 << 8 | Int($1) } }
            }
            var hello = Reader(bytes: greeting)
            guard try hello.number(1) == 1 else { return .missing }
            // Past this point the greeting is complete, so running out of bytes means it is malformed.
            return (try? hello.nameInHello()) ?? .missing
        }

        mutating func nameInHello() throws -> ServerName {
            _ = try take(3 + 2 + 32) // Length, version, random.
            _ = try take(number(1)) // Session.
            _ = try take(number(2)) // Ciphers.
            _ = try take(number(1)) // Compression.
            let end = try number(2) + position
            while position < end {
                let type = try number(2), size = try number(2)
                guard type == 0 else { _ = try take(size); continue }
                _ = try take(2) // Length of the list.
                guard try number(1) == 0 else { return .missing }
                return .found(String(decoding: try take(number(2)), as: UTF8.self))
            }
            return .missing
        }
    }
}
