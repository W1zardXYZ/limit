import Foundation
import Hummingbird

let environment = ProcessInfo.processInfo.environment
let folder = environment["LIMIT_DATA"].map { URL(filePath: $0) } ?? Storage.supportFolder.appending(path: "Limit Server")
let devices = Devices(folder: folder)
let arguments = Array(CommandLine.arguments.dropFirst())

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

do {
    switch (arguments.first, arguments.dropFirst().first) {
    case ("add", let name?): print(try devices.add(name))
    case ("remove", let name?): try devices.remove(name)
    case ("devices", nil): try devices.all().forEach { print($0.name) }
    case (nil, _), ("serve", nil):
        var model = ModelSettings()
        if let address = environment["LIMIT_MODEL_URL"], !address.isEmpty {
            (model.source, model.address, model.model) = (.server, address, environment["LIMIT_MODEL"] ?? "")
        }
        let pairing = Pairing(devices: devices)
        try await pairing.inviteFirstDevice()
        let api = API(hub: try Hub(folder: folder), devices: devices, pairing: pairing, model: model, modelKey: environment["LIMIT_MODEL_KEY"])
        // Only this machine unless told otherwise. The container sets 0.0.0.0.
        let address = BindAddress.hostname(environment["LIMIT_HOST"] ?? "127.0.0.1", port: environment["LIMIT_PORT"].flatMap(Int.init) ?? 8430)
        try await Application(router: api.router(), configuration: .init(address: address, serverName: "limit")).runService()
    default: fail("Usage: limit-server [serve | add <device> | remove <device> | devices]")
    }
} catch { fail("\(error)") }
