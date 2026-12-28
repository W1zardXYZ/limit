import SwiftUI

struct ModelView: View {
    @Environment(AppStore.self) private var store
    @State private var settings = ModelSettings()
    @State private var apiKey = ""
    @State private var models: [String] = []
    @State private var status: Status?
    @State private var isBusy = false
    @State private var isLoaded = false

    private enum Status: Equatable { case good(String), bad(String) }

    var body: some View {
        Form {
            Group {
                Section {
                    Picker("Run on", selection: $settings.source) {
                        Text("This iPhone").tag(ModelSettings.Source.onDevice)
                        Text("Your server").tag(ModelSettings.Source.server)
                    }
                    .pickerStyle(.segmented)
                } footer: { Text(explanation) }

                if settings.source == .server {
                    Section("Server") {
                        Picker("Type", selection: $settings.serverKind) { ForEach(ModelSettings.ServerKind.allCases) { Text($0.title).tag($0) } }
                        TextField(settings.serverKind.exampleAddress, text: $settings.address)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityLabel("Address")
                        .submitLabel(.search).onSubmit { run(findModels) }
                        SecureField("API key, if it needs one", text: $apiKey)
                    }
                    Section {
                        Button("Find models") { run(findModels) }.disabled(isBusy || settings.address.isEmpty)
                        if !models.isEmpty {
                            Picker("Model", selection: $settings.model) {
                                if !models.contains(settings.model) { Text("Choose").tag(settings.model) }
                                ForEach(models, id: \.self) { Text($0).tag($0) }
                            }
                        } else {
                            TextField("Model name", text: $settings.model).textInputAutocapitalization(.never).autocorrectionDisabled()
                        }
                    } header: { Text("Model") } footer: { Text(serverHint) }
                }

                Section {
                    Button("Test check-in") { run(test) }.disabled(isBusy)
                    if isBusy { ProgressView() }
                    switch status {
                    case .good(let text)?: Label(text, systemImage: "checkmark.circle.fill").foregroundStyle(.sage)
                    case .bad(let text)?: Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.coral)
                    case nil: EmptyView()
                    }
                }
            }
            .listRowBackground(Color.card)
        }
        .themedList()
        .navigationTitle("AI model")
        .onAppear {
            settings = store.state.model
            apiKey = Keychain.read(.modelKey) ?? ""
            isLoaded = true
        }
        .onChange(of: settings) { old, new in
            guard isLoaded else { return }
            if old.address != new.address || old.serverKind != new.serverKind { models = [] }
            if old.model == new.model { status = nil }
            store.update { $0.model = new }
        }
        .onDisappear(perform: saveKey)
    }

    private var explanation: String {
        if settings.source == .onDevice { return OnDeviceModel.problem ?? "Uses Apple Intelligence. Your messages never leave this iPhone." }
        return "Your messages, instructions and memory go to this server and nowhere else."
    }

    private var serverHint: String {
        switch settings.serverKind {
        case .ollama: "On your computer, let Ollama listen on the network: turn on “Expose Ollama to the network” in its settings."
        case .lmStudio: "In LM Studio, start the server in Developer and turn on “Serve on Local Network”."
        case .custom: "Any server with an OpenAI-style API works. Use https outside your own network."
        }
    }

    private func saveKey() {
        if apiKey != Keychain.read(.modelKey) ?? "", !Keychain.store(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), as: .modelKey) {
            store.problem = "The API key couldn't be saved."
        }
    }

    private func run(_ work: @escaping () async throws -> String) {
        saveKey()
        isBusy = true
        status = nil
        Task {
            do { status = .good(try await work()) } catch { status = .bad(error.localizedDescription) }
            isBusy = false
        }
    }

    private func findModels() async throws -> String {
        models = try await ServerModel(address: settings.address, apiKey: apiKey).models()
        if models.count == 1 { settings.model = models[0] }
        return models.isEmpty ? "Connected, but the server has no models yet." : "Connected. \(models.count) model\(models.count == 1 ? "" : "s") found."
    }

    private func test() async throws -> String {
        let profile = store.state.gatekeeper
        let messages = [ChatMessage(role: .user, text: "I need 5 minutes to look up the address for tonight's dinner.")]
        let verdict = try await Gatekeeper(settings: settings, profile: profile, apiKey: Keychain.read(.modelKey)).verdict(
            instructions: Prompt.checkIn(profile: profile, appName: "Instagram", boundary: "today's limit of 30 minutes is used up", passesToday: 0, holdsToday: 0, messages: messages, now: .now),
            messages: messages)
        return "“\(verdict.reply)” (\(verdict.decision == .pass ? "Pass, \(verdict.minutes) min" : verdict.decision.rawValue.capitalized))"
    }
}
