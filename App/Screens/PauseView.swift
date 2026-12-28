import SwiftUI

/// Stands in front of an app that isn't closed. First a breath and a choice of how long.
/// When that time has just run out, a friendly end instead, and more only for a reason.
struct PauseView: View {
    private enum Step: Hashable { case breathe, choose, timeIsUp(minutes: Int), whatFor, howMuch(reason: String), goodbye(String) }

    var app: GuardedApp
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var step: Step?
    @State private var elapsed = 0.0
    @State private var ideas: [String] = []
    @State private var ownReason = ""
    @State private var asksGatekeeper = false

    private static let breathIn = 4.0, breath = 10.0, unsure = "No idea, honestly"
    private var isIn: Bool { elapsed.truncatingRemainder(dividingBy: Self.breath) < Self.breathIn }
    private var left: Double { Double(store.state.pauseSeconds) - elapsed }

    var body: some View {
        ZStack {
            Scenery(time: time, rise: rise, pace: step == .breathe ? (isIn ? Self.breathIn : Self.breath - Self.breathIn) : 2.4, number: step == .breathe ? Int(left.rounded(.up)) : nil, isNear: isLong)
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    Text(title).font(.system(.largeTitle, design: .rounded, weight: .heavy)).accessibilityAddTraits(.isHeader)
                    if let note { Text(note).font(.system(.headline, design: .rounded)) }
                }
                .foregroundStyle(time == .dusk ? Color.cream : .hex(0x143B38))
                .multilineTextAlignment(.center).padding(.top, 48)
                Spacer()
                VStack(spacing: 14) { panel }
            }
            .padding(.horizontal, 24).padding(.bottom, 16)
            .frame(maxWidth: 560)
            .id(step).transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.45), value: step)
        .fullScreenCover(isPresented: $asksGatekeeper, onDismiss: { dismiss() }) { CheckInView(app: app, reason: nil) }
        .onAppear(perform: start)
        .task(id: "\(scenePhase)\(step == .breathe)") {
            // Time only passes while Limit is in front.
            while scenePhase == .active, step == .breathe, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(0.1))
                if !Task.isCancelled { elapsed += 0.1 }
                if left <= 0 { step = .choose }
            }
        }
    }

    private func start() {
        guard step == nil else { return }
        let own = store.state.ideas ?? []
        ideas = Array((own.isEmpty ? ["Stretch for a minute", "Get some water", "Step outside"] : own).shuffled().prefix(3))
        step = store.state.justEnded(app.id, at: .now).map { .timeIsUp(minutes: $0.minutes) } ?? .breathe
    }

    // MARK: What it shows

    private var time: Scenery.Time {
        switch step {
        case .timeIsUp, .whatFor, .howMuch: .dusk
        case .goodbye: .day
        default: .dawn
        }
    }

    private var isLong: Bool {
        switch step { case .timeIsUp, .whatFor: true; default: false }
    }

    private var rise: Double {
        switch step {
        case .breathe: isIn && elapsed > 0 ? 1 : 0
        case .timeIsUp, .whatFor: 0.12
        case .howMuch: 0.3
        case .goodbye: 1
        default: 0.75
        }
    }

    private var title: String {
        switch step {
        case .breathe: isIn ? "Breathe in" : "Breathe out"
        case .choose: "Still want \(app.name)?"
        case .timeIsUp(let minutes): minutes == 1 ? "That was your minute." : "That's your \(minutes) minutes."
        case .whatFor: "What for?"
        case .howMuch(Self.unsure): "Then maybe that's enough?"
        case .howMuch: "How much more?"
        case .goodbye: "Enjoy it."
        case nil: ""
        }
    }

    private var note: String? {
        switch step {
        case .choose: minutesLeft.map { "You have \($0) min left today. Pick how long." } ?? "Then pick how long."
        case .timeIsUp: "Hope it was a good one. What's next?"
        case .whatFor: "One honest answer, then you decide."
        case .howMuch(Self.unsure): "Happens to everyone. It'll still be here tomorrow."
        case .howMuch(let reason): reason
        case .goodbye(let idea): idea
        default: nil
        }
    }

    @ViewBuilder
    private var panel: some View {
        switch step {
        case .breathe: ChoiceButton("I can wait") { dismiss() }
        case .choose:
            lengths([5, 10, 20, 30, 45, 60])
            Button("I can wait") { dismiss() }.buttonStyle(PrimaryButtonStyle())
        case .timeIsUp:
            ForEach(ideas, id: \.self) { idea in ChoiceButton(idea) { goodbye(idea) } }
            Button("I'm done") { dismiss() }.buttonStyle(PrimaryButtonStyle())
            Button("I need a bit more") { if store.state.extraTimeNeedsGatekeeper == true { asksGatekeeper = true } else { step = .whatFor } }
                .font(.headline).foregroundStyle(.cream).frame(minHeight: 44)
        case .whatFor:
            ForEach(["Finish what I started", "Look something up", "It's for work", Self.unsure], id: \.self) { reason in ChoiceButton(reason) { step = .howMuch(reason: reason) } }
            TextField("Something else", text: $ownReason, prompt: Text("Something else").foregroundStyle(.white.opacity(0.7))).submitLabel(.next).padding(.horizontal, 20).frame(minHeight: 50).background(.black.opacity(0.35), in: .capsule)
                .onSubmit {
                    let reason = ownReason.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !reason.isEmpty { step = .howMuch(reason: reason) }
                }
            Button("Never mind") { dismiss() }.font(.headline).foregroundStyle(.cream).frame(minHeight: 44)
        case .howMuch(let reason):
            lengths([5, 10, 15], reason: reason)
            Button("I'm done") { dismiss() }.buttonStyle(PrimaryButtonStyle())
        case .goodbye, nil: EmptyView()
        }
    }

    private var minutesLeft: Int? {
        #if SCREEN_TIME
        nil // Screen Time keeps the count and closes the app when it's used up.
        #else
        store.state.timeLeft(for: app.id, at: .now).map { Int($0 / 60) }
        #endif
    }

    private func lengths(_ all: [Int], reason: String? = nil) -> some View {
        let fitting = all.filter { $0 <= minutesLeft ?? .max }
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 90))], spacing: 10) {
            ForEach(fitting.isEmpty ? [max(1, minutesLeft ?? 1)] : fitting, id: \.self) { minutes in
                ChoiceButton("\(minutes) min") {
                    store.update { $0.visit(app.id, minutes: minutes, reason: reason, at: .now) }
                    dismiss()
                    if let scheme = app.urlScheme, let url = URL(string: scheme) { openURL(url) }
                }
            }
        }
    }

    private func goodbye(_ idea: String) {
        step = .goodbye(idea)
        Task {
            try? await Task.sleep(for: .seconds(2))
            dismiss()
        }
    }
}

private struct ChoiceButton: View {
    var label: String
    var action: () -> Void

    init(_ label: String, action: @escaping () -> Void) { (self.label, self.action) = (label, action) }

    var body: some View {
        Button(action: action) {
            Text(label).font(.system(.headline, design: .rounded)).foregroundStyle(.cream)
                .frame(maxWidth: .infinity, minHeight: 50).background(.white.opacity(0.15), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}
