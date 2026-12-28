import SwiftUI

struct ModelView: View {
    @Environment(AppStore.self) private var store
    @State private var settings = ModelSettings()
    @State private var info: ModelInfo?
    /// Typed just now. A saved key isn't shown again.
    @State private var key = ""
    @State private var models: [String] = []
    @State private var status: Status?
    @State private var isBusy = false

    private enum Status: Equatable { case good(String), bad(String) }

    private var edit: ModelEdit { ModelEdit(settings: settings, key: key.isEmpty ? nil : key.trimmingCharacters(in: .whitespacesAndNewlines)) }
    private var service: ModelService { store.modelService }

    var body: some View {
        Form {
            Group {
                if let info {
                    Section {
                        Picker("Run on", selection: $settings.source) {
                            Text(service.home).tag(ModelSettings.Source.onDevice)
                            Text("Your AI server").tag(ModelSettings.Source.server)
                        }
                        .pickerStyle(.segmented)
                    } footer: { Text(explanation(info)) }
                    if settings.source == .server { server(info) }
                    Section {
                        Button("Test check-in") { run { try await save(); return answer(try await service.test()) } }.disabled(isBusy)
                    }
                }
                Section {
                    if isBusy || (info == nil && status == nil) { ProgressView() }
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
        .task {
            do {
                let loaded = try await service.load()
                (info, settings) = (loaded, loaded.settings)
            } catch { status = .bad(error.localizedDescription) }
        }
        .onChange(of: settings) { old, new in
            if old.address != new.address || old.serverKind != new.serverKind { models = [] }
        }
        // Chosen is saved at once, typed is saved when it is done.
        .onChange(of: [settings.source.rawValue, settings.serverKind.rawValue, models.contains(settings.model) ? settings.model : ""]) { saveQuietly() }
        .onDisappear { saveQuietly() }
    }

    @ViewBuilder
    private func server(_ info: ModelInfo) -> some View {
        Section("Server") {
            Picker("Type", selection: $settings.serverKind) { ForEach(ModelSettings.ServerKind.allCases) { Text($0.title).tag($0) } }
            TextField("Address", text: $settings.address, prompt: Text(verbatim: settings.serverKind.exampleAddress)).addressField().onSubmit { run(find) }
            SecureField("API key", text: $key, prompt: Text(info.hasKey ? "Saved. Type to replace it." : "If it needs one"))
            if info.hasKey { Button("Remove the API key", role: .destructive) { run { key = ""; self.info = try await service.save(ModelEdit(settings: settings, key: "")); return "Removed." } } }
        }
        Section {
            Button("Find models") { run(find) }.disabled(isBusy || settings.address.isEmpty)
            if models.isEmpty {
                TextField("Model name", text: $settings.model).literalField().onSubmit(saveQuietly)
            } else {
                Picker("Model", selection: $settings.model) {
                    if !models.contains(settings.model) { Text("Choose").tag(settings.model) }
                    ForEach(models, id: \.self) { Text($0).tag($0) }
                }
            }
        } header: { Text("Model") } footer: { Text(hint) }
    }

    private func explanation(_ info: ModelInfo) -> String {
        if settings.source == .onDevice { return info.builtInProblem ?? "Uses Apple Intelligence. Your messages stay on \(service.home.lowercasedFirst)." }
        return "Your messages, instructions and memory go to this server and nowhere else."
    }

    private var hint: String {
        switch settings.serverKind {
        case .ollama: "On your computer, let Ollama listen on the network: turn on “Expose Ollama to the network” in its settings."
        case .lmStudio: "In LM Studio, start the server in Developer and turn on “Serve on Local Network”."
        case .custom: "Any server with an OpenAI-style API works. Use https outside your own network."
        }
    }

    private func save() async throws {
        guard let old = info, old.settings != settings || !key.isEmpty else { return }
        info = try await service.save(edit)
        key = ""
    }

    private func saveQuietly() {
        guard info != nil else { return }
        Task { do { try await save() } catch { status = .bad("That wasn't saved. \(error.localizedDescription)") } }
    }

    private func run(_ work: @escaping () async throws -> String) {
        (isBusy, status) = (true, nil)
        Task {
            do { status = .good(try await work()) } catch { status = .bad(error.localizedDescription) }
            isBusy = false
        }
    }

    private func find() async throws -> String {
        models = try await service.find(edit)
        if models.count == 1 { settings.model = models[0] }
        try await save()
        return models.isEmpty ? "Connected, but the server has no models yet." : "Connected. \(models.count) model\(models.count == 1 ? "" : "s") found."
    }

    private func answer(_ verdict: Verdict) -> String {
        "“\(verdict.reply)” (\(verdict.decision == .pass ? "Pass, \(verdict.minutes) min" : verdict.decision.rawValue.capitalized))"
    }
}

extension String {
    /// "This Mac" in the middle of a sentence.
    fileprivate var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
