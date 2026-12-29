import SwiftUI

struct GatekeeperView: View {
    @Environment(AppStore.self) private var store
    @State private var renames = false
    @State private var newName = ""
    @State private var chats = false
    @State private var model: ModelInfo?

    private var profile: GatekeeperProfile { store.state.gatekeeper }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Your Gatekeeper").font(.footnote).foregroundStyle(.secondary)
                            Text(profile.name).font(.system(.title2, design: .rounded, weight: .bold))
                        }
                        Spacer()
                        Button("Rename") { newName = profile.name; renames = true }.font(.subheadline.weight(.medium))
                    }
                    .card()
                    personality
                    strictness
                    VStack(spacing: 10) {
                        link("AI model", detail: modelSummary, icon: "cpu") { ModelView() }
                        link("Custom instructions", detail: profile.instructions.isEmpty ? "Goals, or how it should speak to you" : profile.instructions, icon: "text.quote") { InstructionsView() }
                        link("Starting prompt", detail: profile.prompt == nil ? "What it is told before every talk" : "Your own version", icon: "text.alignleft") { PromptView() }
                        link("Memory", detail: profile.memory.isEmpty ? "Nothing remembered yet. You decide what stays." : "\(profile.memory.count) remembered", icon: "leaf") { MemoryView() }
                        #if os(iOS) && !SCREEN_TIME // Screen Time names apps differently on every device.
                        link("Devices", detail: store.sync == nil ? "Share rules and time with your Mac and iPad" : "Connected to your server", icon: "laptopcomputer.and.iphone") { SyncView() }
                        #endif
                    }
                    Button("Chat now", systemImage: "bubble.left.and.bubble.right") { chats = true }.buttonStyle(PrimaryButtonStyle())
                }
                .padding(.horizontal, 20).padding(.bottom, 32).readable()
            }
            .screenBackground()
            .navigationTitle("Gatekeeper")
            .onAppear { Task { model = try? await store.modelService.load() } }
            .takeover(isPresented: $chats) { CheckInView(app: nil, reason: nil) }
            .alert("Name your Gatekeeper", isPresented: $renames) {
                TextField("Name", text: $newName)
                Button("Save") {
                    let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !name.isEmpty { store.update { $0.gatekeeper.name = String(name.prefix(24)) } }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private var personality: some View {
        VStack(spacing: 8) {
            SectionLabel(text: "Personality")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                ForEach(GatekeeperProfile.Personality.allCases) { option in
                    let isOn = profile.personality == option
                    Button(option.title) { store.update { $0.gatekeeper.personality = option } }
                        .buttonStyle(.plain).font(.subheadline.weight(isOn ? .semibold : .regular)).foregroundStyle(isOn ? .black : .primary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 48).background(isOn ? Color.sage : .card, in: .rect(cornerRadius: 14))
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
    }

    private var strictness: some View {
        VStack(spacing: 10) {
            SectionLabel(text: "Strictness")
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(1...5, id: \.self) { level in
                    Button { store.update { $0.gatekeeper.strictness = level } } label: {
                        RoundedRectangle(cornerRadius: 8).fill(level <= profile.strictness ? Color.sage : .card)
                            .frame(height: 20 + CGFloat(level) * 9).frame(maxWidth: .infinity, minHeight: 66, alignment: .bottom).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .animation(.snappy, value: profile.strictness)
            .accessibilityElement()
            .accessibilityLabel("Strictness")
            .accessibilityValue(profile.strictnessTitle)
            .accessibilityAdjustableAction { direction in
                store.update { $0.gatekeeper.strictness = min(5, max(1, $0.gatekeeper.strictness + (direction == .increment ? 1 : -1))) }
            }
            HStack {
                Text(profile.strictnessTitle).font(.subheadline.weight(.semibold))
                Spacer()
                Text("Passes up to \(profile.longestPass) min").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var modelSummary: String {
        guard let model = model?.settings else { return "Which model answers" }
        if model.source == .onDevice { return self.model?.builtInProblem == nil ? "Apple Intelligence" : "Apple's model isn't available" }
        return model.model.isEmpty ? "Your server isn't set up yet" : "\(model.model), \(model.serverKind == .custom ? "on your server" : "from \(model.serverKind.title)")"
    }

    private func link(_ title: String, detail: String, icon: String, @ViewBuilder destination: @escaping () -> some View) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 14) {
                Image(systemName: icon).foregroundStyle(.sage).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
            }
            .card().contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct InstructionsView: View {
    @Environment(AppStore.self) private var store
    @State private var text = ""

    var body: some View {
        Form {
            Group {
                Section {
                    TextField("I want to be asleep by eleven. Ask me about my thesis.", text: $text, axis: .vertical).lineLimit(5...12)
                } footer: { Text("Your Gatekeeper reads this in every check-in and chat.") }
            }
            .listRowBackground(Color.card)
        }
        .themedList()
        .navigationTitle("Custom instructions")
        .onAppear { text = store.state.gatekeeper.instructions }
        .onDisappear { store.update { $0.gatekeeper.instructions = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(600)) } }
    }
}

private struct PromptView: View {
    @Environment(AppStore.self) private var store
    @State private var text = ""

    var body: some View {
        Form {
            Group {
                Section {
                    TextEditor(text: $text).font(.callout).scrollContentBackground(.hidden).frame(height: 380).accessibilityLabel("Starting prompt")
                    if Prompt.edited(text) != nil { Button("Restore the original") { text = Prompt.standard } }
                } footer: { Text("Whatever you write here, your Gatekeeper stays on the topic of your time, and strictness still caps every pass.") }
                Section {
                    ForEach(Prompt.blanks(store.state.gatekeeper), id: \.name) { blank in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: "{\(blank.name)}").font(.callout.monospaced().weight(.semibold))
                            Text(blank.text).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                } header: { Text("Filled in for you") } footer: { Text("These follow the name, personality and strictness you chose. Leave one out and that choice no longer changes how it talks.") }
            }
            .listRowBackground(Color.card)
        }
        .themedList()
        .navigationTitle("Starting prompt")
        .onAppear { text = store.state.gatekeeper.prompt ?? Prompt.standard }
        .onDisappear { store.update { $0.gatekeeper.prompt = Prompt.edited(text) } }
    }
}

private struct MemoryView: View {
    @Environment(AppStore.self) private var store
    @State private var note = ""

    var body: some View {
        List {
            Group {
                Section {
                    ForEach(Array(store.state.gatekeeper.memory.enumerated()), id: \.offset) { index, note in
                        Text(note).removable(note) { store.update { if $0.gatekeeper.memory.indices.contains(index) { $0.gatekeeper.memory.remove(at: index) } } }
                    }
                        .onDelete { offsets in store.update { $0.gatekeeper.memory.remove(atOffsets: offsets) } }
                    HStack {
                        TextField("Add a note", text: $note)
                        Button("Add") {
                            store.update { $0.gatekeeper.memory.append(note.trimmingCharacters(in: .whitespaces)) }
                            note = ""
                        }
                        .disabled(note.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } footer: { Text("Your Gatekeeper suggests notes during check-ins. Nothing is saved until you agree.") }
            }
            .listRowBackground(Color.card)
        }
        .themedList()
        .navigationTitle("Memory")
    }
}
