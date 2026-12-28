import SwiftUI

/// Connects this device to the Limit server that other devices use.
struct SyncView: View {
    @Environment(AppStore.self) private var store
    @State private var address = ""
    @State private var key = ""
    @State private var isBusy = false
    @State private var problem: String?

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
                        Button("Sync now") { run { try await store.syncNow() } }.disabled(isBusy)
                        Button("Disconnect", role: .destructive) { store.disconnect() }
                    }
                } else {
                    Section {
                        TextField("https://limit.example.com", text: $address)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityLabel("Address")
                        SecureField("Device key", text: $key)
                    } footer: { Text("The server prints a key when you add this device to it.") }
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
