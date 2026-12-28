import SwiftUI

/// What the browser extension leaves of YouTube.
struct YouTubeView: View {
    @Environment(AppStore.self) private var store

    private var video: VideoSettings { store.state.video }

    var body: some View {
        Form {
            Group {
                Section {
                    toggle("Hide Shorts", \.hidesShorts)
                    Toggle("Only show channels I follow", isOn: .init(get: { video.onlySubscriptions ?? false }, set: { isOn in store.update { $0.video.onlySubscriptions = isOn } }))
                    toggle("Hide videos longer than the time I have left", \.hidesWhatDoesNotFit)
                } footer: { Text("Works in browsers with the Limit extension.") }
                Section("Length") {
                    length("Never shorter than", [1, 2, 3, 5, 10], seconds: video.shortestSeconds, below: video.longestMinutes.map { $0 * 60 }) { seconds in store.update { $0.video.shortestSeconds = seconds } }
                    length("Never longer than", [10, 20, 30, 45, 60, 90], seconds: video.longestMinutes.map { $0 * 60 }, above: video.shortestSeconds) { seconds in store.update { $0.video.longestMinutes = seconds.map { $0 / 60 } } }
                }
            }
            .listRowBackground(Color.card)
        }
        .themedList()
        .navigationTitle("YouTube")
    }

    private func toggle(_ title: String, _ path: WritableKeyPath<VideoSettings, Bool>) -> some View {
        Toggle(title, isOn: .init(get: { video[keyPath: path] }, set: { isOn in store.update { $0.video[keyPath: path] = isOn } }))
    }

    /// Only lengths that leave something to watch. One chosen in the browser that isn't in the list stays.
    private func length(_ title: String, _ minutes: [Int], seconds: Int?, above: Int? = nil, below: Int? = nil, set: @escaping @MainActor (Int?) -> Void) -> some View {
        let all = Set(minutes.map { $0 * 60 }.filter { $0 > above ?? 0 && $0 < below ?? .max } + [seconds].compactMap { $0 }).sorted()
        return Picker(title, selection: .init(get: { seconds }, set: { set($0) })) {
            Text("Any length").tag(Int?.none)
            ForEach(all, id: \.self) { Text($0 % 60 == 0 ? "\($0 / 60) min" : "\($0) s").tag(Int?.some($0)) }
        }
    }
}
