import SwiftUI

/// What happened on all devices, newest first.
struct LogView: View {
    @Environment(AppStore.self) private var store
    @State private var entries: [LogEntry] = []
    @State private var problem: String?

    var body: some View {
        List {
            Group {
                if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.coral) }
                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.text)
                        Text("\(entry.device), \(entry.date.formatted(.dateTime.weekday().day().month().hour().minute()))").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .listRowBackground(Color.card)
        }
        .themedList()
        .overlay { if entries.isEmpty, problem == nil { Text("Nothing yet").foregroundStyle(.secondary) } }
        .navigationTitle("Log")
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do { (entries, problem) = (try await store.log(), nil) } catch { problem = error.localizedDescription }
    }
}
