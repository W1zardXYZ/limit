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
                #if os(iOS)
                if store.sync != nil {
                    Section {
                        Picker("Answers come from", selection: .init(get: { store.answersHere }, set: { choose(answersHere: $0) })) {
                            Text("Limit server").tag(false)
                            Text(Device.kind).tag(true)
                        }
                        .pickerStyle(.segmented)
                    } footer: { Text(store.answersHere ? "Only this \(Device.kind) uses the model chosen here." : "Your messages go to your Limit server. All devices share the model chosen here.") }
                }
                #endif
                if let info {
                    Section {
                        Picker("Model from", selection: place) {
                            Text("Apple Intelligence").tag(ModelSettings.ServerKind?.none)
                            ForEach(ModelSettings.ServerKind.allCases) { Text($0.title).tag(ModelSettings.ServerKind?.some($0)) }
                        }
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
        .task { await load() }
        .onChange(of: settings) { old, new in
            if old.resolvedAddress != new.resolvedAddress || old.serverKind != new.serverKind { models = [] }
            // Its list is public, so there is something to choose from at once.
            if new.source == .server, new.serverKind == .openRouter, old.source != new.source || old.serverKind != new.serverKind { run(find) }
        }
        // Chosen is saved at once, typed is saved when it is done.
        .onChange(of: [settings.source.rawValue, settings.serverKind.rawValue, models.contains(settings.model) ? settings.model : ""]) { saveQuietly() }
        .onDisappear { saveQuietly() }
    }

    @ViewBuilder
    private func server(_ info: ModelInfo) -> some View {
        let isOpenRouter = settings.serverKind == .openRouter
        Section(settings.serverKind == .custom ? "Server" : settings.serverKind.title) {
            if !isOpenRouter { TextField("Address", text: $settings.address, prompt: Text(verbatim: settings.serverKind.exampleAddress)).addressField().onSubmit { run(find) } }
            SecureField("API key", text: $key, prompt: Text(info.hasKey ? "Saved. Type to replace it." : isOpenRouter ? "API key" : "API key, if it needs one")).onSubmit(saveQuietly)
            if info.hasKey { Button("Remove the API key", role: .destructive) { run { key = ""; self.info = try await service.save(ModelEdit(settings: settings, key: "")); return "Removed." } } }
            if isOpenRouter, !info.hasKey, let page = URL(string: "https://openrouter.ai/settings/keys") { Link("Get a key", destination: page) }
        }
        Section {
            if !models.isEmpty {
                Picker("Model", selection: $settings.model) {
                    if !models.contains(settings.model) { Text(settings.model.isEmpty ? "Choose" : settings.model).tag(settings.model) }
                    ForEach(models, id: \.self) { Text($0).tag($0) }
                }
            }
            if models.isEmpty || isOpenRouter { TextField("Model name", text: $settings.model).literalField().onSubmit(saveQuietly) }
            Button("Find models") { run(find) }.disabled(isBusy || settings.resolvedAddress.isEmpty)
        } header: { Text("Model") } footer: { Text(hint) }
    }

    /// Apple's model, or where another one is.
    private var place: Binding<ModelSettings.ServerKind?> {
        Binding { settings.source == .onDevice ? nil : settings.serverKind } set: { kind in
            var new = settings
            new.source = kind == nil ? .onDevice : .server
            if let kind, kind != new.serverKind { (new.serverKind, new.model) = (kind, "") }
            settings = new
        }
    }

    private func load() async {
        do {
            let loaded = try await service.load()
            (info, settings) = (loaded, loaded.settings)
        } catch { status = .bad(error.localizedDescription) }
    }

    private func choose(answersHere: Bool) {
        Task {
            try? await save()
            (info, status, key, models) = (nil, nil, "", [])
            store.answersHere = answersHere
            await load()
        }
    }

    private func explanation(_ info: ModelInfo) -> String {
        if settings.source == .onDevice { return info.builtInProblem ?? "Your messages stay on \(service.home.lowercasedFirst)." }
        if settings.serverKind == .openRouter { return "Your messages, instructions and memory go to OpenRouter and the company that runs the model. Free models may keep them." }
        return "Your messages, instructions and memory go to this server and nowhere else."
    }

    private var hint: String {
        switch settings.serverKind {
        case .openRouter: "Models ending in “:free” cost nothing. All others use up credit on your OpenRouter account."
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
