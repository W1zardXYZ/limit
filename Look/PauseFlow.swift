import SwiftUI

/// Stands in front of an app that isn't closed. First a breath and a choice of how long.
/// When that time has just run out, a friendly end instead, and more only for a reason.
struct PauseFlow: View {
    private enum Step: Hashable { case breathe, choose, timeIsUp(minutes: Int), whatFor, howMuch(reason: String), goodbye(String) }

    var name: String
    var pauseSeconds: Int
    /// What today's limit still allows, `nil` without one.
    var minutesLeft: Int?
    /// How many minutes just ran out, `nil` when it's a new visit.
    var ended: Int?
    var suggestions: [String]
    /// Time only passes while the pause is in front.
    var isInFront = true
    /// What leaving is called: "I'm done" on the iPhone, "Close the tab" in a browser.
    var leaving = "I'm done"
    var open: (_ minutes: Int, _ reason: String?) -> Void
    var leave: () -> Void
    /// Set when more time is the Gatekeeper's to give.
    var askGatekeeper: (() -> Void)?

    @State private var step: Step?
    /// Starts a moment before the first breath, to arrive.
    @State private var elapsed = -1.9
    /// Time ran out in the middle of something: it starts as late afternoon, then the sun goes down.
    @State private var isSetting = true
    @State private var hasSet = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ideas: [String] = []
    @State private var ownReason = ""

    /// The very first frame already shows where it begins.
    private var current: Step { step ?? ended.map { .timeIsUp(minutes: $0) } ?? .breathe }
    private static let unsure = "No idea, honestly"
    private var breaths: Int { max(1, Int((Double(pauseSeconds) / 10).rounded())) }
    private var breath: Double { Double(pauseSeconds) / Double(breaths) }
    private var inhale: Double { breath * 0.42 }
    private var isIn: Bool { elapsed >= 0 && elapsed < Double(pauseSeconds) && elapsed.truncatingRemainder(dividingBy: breath) < inhale }
    private var pace: Double {
        switch current {
        case .breathe: isIn ? inhale : breath - inhale
        case .timeIsUp where isSetting: 6
        default: 2.2
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let framing: Scenery.Framing = current == .breathe ? .breath : isLong || proxy.size.height < 640 ? .near : .ground
            ZStack {
                Scenery(time: time, rise: rise, framing: framing, fullness: isIn ? 1 : 0, pace: pace, words: current == .breathe ? title : nil, note: breathsLeft)
                Group {
                    if current == .breathe {
                        VStack(spacing: 14) { panel }.frame(maxHeight: .infinity, alignment: .bottom)
                    } else {
                        // The landscape is above, words and answers stand together on the hill.
                        ScrollView {
                            VStack(spacing: 24) {
                                VStack(spacing: 6) {
                                    Text(title).font(.coverTitle).accessibilityAddTraits(.isHeader)
                                    if let note { Text(note).font(.cover).opacity(0.9) }
                                }
                                VStack(spacing: 14) { panel }
                            }
                            .padding(.top, proxy.size.height * (framing == .near ? 0.36 : 0.53))
                        }
                        .scrollBounceBehavior(.basedOnSize).scrollIndicators(.never)
                    }
                }
                .foregroundStyle(.cream).multilineTextAlignment(.center)
                .padding(.horizontal, 24).padding(.bottom, 16)
                .frame(maxWidth: 560).frame(maxWidth: .infinity)
                .id(step).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.6), value: step)
        .onAppear(perform: start)
        .onChange(of: title) { if current == .breathe { AccessibilityNotification.Announcement(title).post() } }
        .task(id: "\(isInFront)\(current == .breathe)") {
            while isInFront, current == .breathe, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(0.1))
                if !Task.isCancelled { elapsed += 0.1 }
                if elapsed >= Double(pauseSeconds) { step = .choose }
            }
        }
    }

    private func start() {
        guard step == nil else { return }
        ideas = Array((suggestions.isEmpty ? ["Stretch for a minute", "Get some water", "Step outside"] : suggestions).shuffled().prefix(3))
        step = current
        isSetting = ended != nil && !reduceMotion
        guard isSetting else { return }
        Task {
            // One look at the afternoon, so that there is something to go down from.
            try? await Task.sleep(for: .seconds(0.3))
            hasSet = true
            try? await Task.sleep(for: .seconds(6))
            isSetting = false
        }
    }

    // MARK: What it shows

    private var time: Scenery.Time {
        switch current {
        case .timeIsUp where isSetting && !hasSet && !reduceMotion: .dawn
        case .timeIsUp, .whatFor, .howMuch: .dusk
        case .goodbye: .day
        default: .dawn
        }
    }

    private var isLong: Bool {
        switch current { case .timeIsUp, .whatFor: true; default: false }
    }

    private var rise: Double {
        switch current {
        case .timeIsUp where isSetting && !hasSet && !reduceMotion: 0.9
        case .timeIsUp, .whatFor: 0.1
        case .howMuch: 0.3
        case .goodbye: 1
        default: 0.7
        }
    }

    private var title: String {
        switch current {
        case .breathe: elapsed < 0 ? "Take a breath" : isIn ? "Breathe in" : "Breathe out"
        case .choose: "Still want \(name)?"
        case .timeIsUp(let minutes): minutes == 1 ? "That was your minute." : "That's your \(minutes) minutes."
        case .whatFor: "What for?"
        case .howMuch(Self.unsure): "Then maybe that's enough?"
        case .howMuch: "How much more?"
        case .goodbye: "Enjoy it."
        }
    }

    private var breathsLeft: String? {
        guard current == .breathe, elapsed >= 0, breaths > 1 else { return nil }
        let left = breaths - Int(elapsed / breath)
        return left <= 1 ? "last one" : "\(left) breaths"
    }

    private var note: String? {
        switch current {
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
        switch current {
        case .breathe: ChoiceButton("I can wait") { leave() }
        case .choose:
            lengths([5, 10, 20, 30, 45, 60])
            Button("I can wait") { leave() }.buttonStyle(PrimaryButtonStyle())
        case .timeIsUp:
            choices(ideas) { goodbye($0) }
            Button(leaving) { leave() }.buttonStyle(PrimaryButtonStyle())
            Button("I need a bit more") { if let askGatekeeper { askGatekeeper() } else { step = .whatFor } }
                .font(.cover).foregroundStyle(.cream).frame(minHeight: 44)
        case .whatFor:
            choices(["Finish what I started", "Look something up", "It's for work", Self.unsure]) { step = .howMuch(reason: $0) }
            TextField("Something else", text: $ownReason, prompt: Text("Something else").foregroundStyle(.white.opacity(0.7))).textFieldStyle(.plain).font(.cover).submitLabel(.next).padding(.horizontal, 20).frame(minHeight: 50).background(.black.opacity(0.35), in: .capsule)
                .onSubmit {
                    let reason = ownReason.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !reason.isEmpty { step = .howMuch(reason: reason) }
                }
            Button("Never mind") { leave() }.font(.cover).foregroundStyle(.cream).frame(minHeight: 44)
        case .howMuch(let reason):
            lengths([5, 10, 15], reason: reason)
            Button(leaving) { leave() }.buttonStyle(PrimaryButtonStyle())
        case .goodbye: EmptyView()
        }
    }

    /// Below each other on a phone, side by side where there is room.
    private func choices(_ all: [String], choose: @escaping (String) -> Void) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220))], spacing: 14) {
            ForEach(all, id: \.self) { choice in ChoiceButton(choice) { choose(choice) } }
        }
    }

    private func lengths(_ all: [Int], reason: String? = nil) -> some View {
        let fitting = all.filter { $0 <= minutesLeft ?? .max }
        let choices = fitting.isEmpty ? [max(1, minutesLeft ?? 1)] : fitting
        return LazyVGrid(columns: Array(repeating: GridItem(spacing: 10), count: min(3, choices.count)), spacing: 10) {
            ForEach(choices, id: \.self) { minutes in
                ChoiceButton("\(minutes) min") { open(minutes, reason) }
            }
        }
    }

    private func goodbye(_ idea: String) {
        step = .goodbye(idea)
        Task {
            try? await Task.sleep(for: .seconds(2))
            leave()
        }
    }
}

struct ChoiceButton: View {
    var label: String
    var action: () -> Void

    init(_ label: String, action: @escaping () -> Void) { (self.label, self.action) = (label, action) }

    var body: some View {
        Button(action: action) {
            Text(label).font(.cover).foregroundStyle(.cream)
                .frame(maxWidth: .infinity, minHeight: 50).background(.white.opacity(0.15), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}
