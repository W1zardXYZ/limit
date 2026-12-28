import SwiftUI

/// Connects this device to the Limit server that other devices use.
struct SyncView: View {
    @Environment(AppStore.self) private var store
    @State private var address = ""
    @State private var key = ""
    @State private var isBusy = false
    @State private var problem: String?
    @State private var invite: SyncClient.Invite?

    var body: some View {
        Form {
            Group {
                if let sync = store.sync {
                    Section {
                        LabeledContent("Server", value: sync.address)
                        LabeledContent("Last sync", value: sync.lastSync?.formatted(date: .omitted, time: .standard) ?? "Never")
                        if !sync.waiting.isEmpty { LabeledContent("Waiting to be sent", value: "\(sync.waiting.count)") }
                    } footer: { Text("Rules, passes and time used are the same on every connected device. Your model choice stays on this one.") }
                    Section {
                        if let invite {
                            Text("\(invite.code.prefix(3)) \(invite.code.suffix(3))").font(.system(size: 44, weight: .heavy, design: .rounded)).monospacedDigit()
                                .frame(maxWidth: .infinity).accessibilityLabel(invite.code.map(String.init).joined(separator: " "))
                        } else {
                            Button("Add a device") { run { invite = try await store.invite() } }.disabled(isBusy)
                        }
                    } footer: { Text(invite == nil ? "Shows a code to enter on the new device." : "Enter this on the new device within 10 minutes, with the address \(sync.address).") }
                    Section {
                        Button("Sync now") { run { try await store.syncNow() } }.disabled(isBusy)
                        Button("Disconnect", role: .destructive) { store.disconnect() }
                    }
                } else {
                    Section {
                        TextField("Address", text: $address, prompt: Text(verbatim: "https://limit.example.com"))
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityLabel("Address")
                        TextField("Code", text: $key)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    } footer: { Text("On a device that's already connected, choose “Add a device” to get a code. For the first one, the server shows it when it starts. A device key works too.") }
                    Button("Connect") { run { try await store.connect(to: address, key: key.trimmingCharacters(in: .whitespacesAndNewlines)) } }
                        .disabled(isBusy || address.isEmpty || key.isEmpty)
                }
                if isBusy { ProgressView() }
                if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.coral) }
            }
            .listRowBackground(Color.card)
        }
        .themedList()
        .navigationTitle("Devices")
    }

    private func run(_ work: @escaping () async throws -> Void) {
        isBusy = true
        problem = nil
        Task {
            do { try await work() } catch { problem = error.localizedDescription }
            isBusy = false
        }
    }
}
