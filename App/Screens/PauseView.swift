import SwiftUI

/// Stands in front of an app that isn't closed: take a breath, then choose how long, or leave it.
struct PauseView: View {
    var app: GuardedApp
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var elapsed = 0.0
    @State private var isUp = false

    private static let breathIn = 4.0, breath = 10.0
    private var isDone: Bool { elapsed >= Double(store.state.pauseSeconds) }
    private var isIn: Bool { elapsed.truncatingRemainder(dividingBy: Self.breath) < Self.breathIn }

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            sky
            Text(isDone ? "Still want \(app.name)?" : isIn ? "Breathe in" : "Breathe out")
                .font(.system(.largeTitle, design: .serif)).multilineTextAlignment(.center)
            if isDone { lengths } else {
                Text("\(Int((Double(store.state.pauseSeconds) - elapsed).rounded(.up)))")
                    .font(.system(.title2, design: .serif)).monospacedDigit().foregroundStyle(.secondary)
            }
            Spacer()
            Button("I can wait") { dismiss() }.buttonStyle(PrimaryButtonStyle())
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.ink.ignoresSafeArea())
        .task(id: scenePhase) {
            // Time only passes while Limit is in front.
            while scenePhase == .active, !isDone, !Task.isCancelled {
                let rises = isIn
                if isUp != rises { withAnimation(.easeInOut(duration: rises ? Self.breathIn : Self.breath - Self.breathIn)) { isUp = rises } }
                try? await Task.sleep(for: .seconds(0.1))
                if !Task.isCancelled { elapsed += 0.1 }
            }
        }
    }

    private var sky: some View {
        Circle().fill(LinearGradient(colors: [.gold, .sage], startPoint: .top, endPoint: .bottom))
            .frame(width: 160, height: 160)
            .offset(y: reduceMotion || isUp || isDone ? 0 : 180)
            .frame(width: 280, height: 200)
            .clipped()
            .overlay(alignment: .bottom) { Capsule().fill(.sage).frame(height: 3) }
            .accessibilityHidden(true)
    }

    private var lengths: some View {
        #if SCREEN_TIME
        let left: Int? = nil // Screen Time keeps the count and closes the app when it's used up.
        #else
        let left = store.state.timeLeft(for: app.id, at: .now).map { Int($0 / 60) }
        #endif
        let fitting = [5, 10, 20, 30, 45, 60].filter { $0 <= left ?? .max }
        return VStack(spacing: 16) {
            Text(left.map { "\($0) min left today. For how long?" } ?? "For how long?").foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 90))], spacing: 10) {
                ForEach(fitting.isEmpty ? [max(1, left ?? 1)] : fitting, id: \.self) { minutes in
                    Button {
                        store.update { $0.visit(app.id, minutes: minutes, at: .now) }
                        dismiss()
                        if let scheme = app.urlScheme, let url = URL(string: scheme) { openURL(url) }
                    } label: {
                        Text("\(minutes) min").frame(maxWidth: .infinity, minHeight: 48).background(.card, in: .capsule).contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
