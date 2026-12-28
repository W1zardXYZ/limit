import SwiftUI

/// What counts as each site or app: what Limit knows, and what the user added.
struct PlacesView: View {
    @Environment(AppStore.self) private var store

    private var apps: [GuardedApp] {
        let guarded = store.state.guardedApps
        return guarded + store.state.ownApps.filter { app in !guarded.contains { $0.id == app.id } }
    }

    var body: some View {
        List {
            Section {
                ForEach(apps) { app in
                    NavigationLink { PlaceView(app: app) } label: {
                        HStack {
                            AppLabel(app: app)
                            Spacer()
                            let count = store.state.entry(app).sites.count
                            Text(count == 0 ? "No address" : count == 1 ? "1 address" : "\(count) addresses").foregroundStyle(.secondary)
                        }
                    }
                }
            } footer: { Text(apps.isEmpty ? "Add a rule first." : "Add an address if one slips through.") }
            .listRowBackground(Color.card)
        }
        .themedList()
        .navigationTitle("Addresses and apps")
    }
}

private struct PlaceView: View {
    var app: GuardedApp
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var site = ""
    @State private var name = ""
    @State private var problem: String?
    @State private var picksApp = false

    private var known: AppCatalog.Entry? { AppCatalog.entries.first { $0.app.id == app.id } }
    private var own: Addition { store.state.additions?.first { $0.id == app.id } ?? Addition(id: app.id, name: app.name) }
    private var rules: [Rule] { store.state.rules.filter { rule in rule.apps.contains { $0.id == app.id } } }
    private var isClosed: Bool { rules.contains(where: store.isLocked) }

    var body: some View {
        List {
            Group {
                if isClosed { Text("It's closed right now. You can add something, but not take anything away.") }
                Section {
                    ForEach(known?.sites ?? [], id: \.self) { Text($0).foregroundStyle(.secondary) }
                    added(own.sites) { gone in change { $0.sites.removeAll { $0 == gone } } }
                    HStack {
                        TextField("example.com/videos", text: $site).addressField().onSubmit(addSite)
                        Button("Add", action: addSite).disabled(isBlank(site))
                    }
                } header: { Text("Addresses") } footer: { if let problem { Text(problem).foregroundStyle(.coral) } }
                Section {
                    if known?.macApps.isEmpty == false { Text(app.name).foregroundStyle(.secondary) }
                    added(own.macApps) { gone in change { $0.macApps.removeAll { $0 == gone } } }
                    HStack {
                        TextField("Steam", text: $name).literalField().onSubmit { addApp(name) }
                        Button("Add") { addApp(name) }.disabled(isBlank(name))
                    }
                    #if os(macOS)
                    Button("Choose an app") { picksApp = true }
                    #endif
                } header: { Text("Apps on the Mac") }
                if known == nil, rules.isEmpty {
                    Button("Delete", role: .destructive) {
                        store.update { $0.additions?.removeAll { $0.id == app.id } }
                        dismiss()
                    }
                }
            }
            .listRowBackground(Color.card)
        }
        .themedList()
        .navigationTitle(app.name)
        #if os(macOS)
        .fileImporter(isPresented: $picksApp, allowedContentTypes: [.application]) { if case .success(let file) = $0 { addApp(file.deletingPathExtension().lastPathComponent) } }
        .fileDialogDefaultDirectory(.applicationDirectory)
        #endif
    }

    @ViewBuilder
    private func added(_ all: [String], remove: @escaping (String) -> Void) -> some View {
        if isClosed {
            ForEach(all, id: \.self) { Text($0) }
        } else {
            ForEach(all, id: \.self) { entry in Text(entry).removable(entry) { remove(entry) } }.onDelete { offsets in offsets.map { all[$0] }.forEach(remove) }
        }
    }

    private func isBlank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }

    private func addSite() {
        guard !isBlank(site) else { return }
        guard let new = Addition.site(from: site) else { problem = "That address isn't valid."; return }
        if !store.state.entry(app).sites.contains(new) { change { $0.sites.append(new) } }
        (site, problem) = ("", nil)
    }

    private func addApp(_ typed: String) {
        guard !isBlank(typed) else { return }
        change { $0.macApps.append(typed) }
        name = ""
    }

    private func change(_ edit: (inout Addition) -> Void) {
        var new = own
        edit(&new)
        new = new.cleaned
        store.update { $0.additions = ($0.additions ?? []).filter { $0.id != app.id } + [new] }
    }
}
