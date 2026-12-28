import SwiftUI

@main
struct LimitMacApp: App {
    @State private var filter = Filter()

    var body: some Scene {
        Window("Limit", id: "main") { SetupView().environment(filter) }.windowResizability(.contentSize)
    }
}

struct SetupView: View {
    @Environment(Filter.self) private var filter
    @State private var server = ""
    @State private var key = ""

    var body: some View {
        Form {
            Section {
                LabeledContent("Traffic filter", value: filter.isOn ? "On" : "Off")
                if let message = filter.message { Text(message).foregroundStyle(.secondary) }
            } footer: { Text("Closes guarded sites in every browser and app on this Mac. Rules and passes come from your Limit server.") }
            Section {
                TextField("Server", text: $server, prompt: Text(verbatim: "https://limit.example.com"))
                SecureField("Device key", text: $key)
                Button(filter.isOn ? "Save" : "Turn on") { Task { await filter.turnOn(server: server, key: key) } }
                    .disabled(filter.isBusy || server.isEmpty || key.isEmpty)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .task { if let saved = await filter.load() { (server, key) = saved } }
    }
}
