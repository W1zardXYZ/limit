import SwiftUI

@MainActor @Observable
final class Conversation {
    enum Offer: Equatable { case pass(minutes: Int), hold(until: Date) }

    /// `nil` for an open chat, which can't open apps.
    let app: GuardedApp?
    private let reason: BlockReason?
    private(set) var messages: [ChatMessage]
    private(set) var offer: Offer?
    private(set) var isThinking = false
    private(set) var problem: String?
    var suggestedMemory: String?
    private let store: AppStore

    init(app: GuardedApp?, reason: BlockReason?, store: AppStore) {
        self.app = app
        self.store = store
        self.reason = reason
        messages = [ChatMessage(role: .assistant, text: app == nil ? "What's on your mind?" : "What do you need?")]
        if let app, let hold = store.state.activeHold(for: app.id, at: .now) { offer = .hold(until: hold.end) }
    }

    var reasonGiven: String { messages.filter { $0.role == .user }.map(\.text).joined(separator: " / ") }

    func send(_ text: String) async {
        messages.append(ChatMessage(role: .user, text: text))
        await answer()
    }

    /// Asks again about the last message, after an error or a change of model.
    func answer() async {
        guard !isThinking, messages.last?.role == .user else { return }
        isThinking = true
        problem = nil
        defer { isThinking = false }
        let gatekeeper = Gatekeeper(settings: store.state.model, profile: store.state.gatekeeper, apiKey: Keychain.read(.modelKey))
        do {
            guard let app else {
                messages.append(ChatMessage(role: .assistant, text: try await gatekeeper.chat(messages: messages)))
                return
            }
            let verdict = try await gatekeeper.checkIn(app, reason: reason, messages: messages, state: store.state, now: .now)
            messages.append(ChatMessage(role: .assistant, text: verdict.reply))
            suggestedMemory = verdict.remember.isEmpty ? nil : verdict.remember
            switch verdict.decision {
            case .ask: offer = nil
            case .pass: offer = .pass(minutes: verdict.minutes)
            case .hold:
                store.hold(app, reason: reasonGiven)
                offer = .hold(until: store.state.activeHold(for: app.id, at: .now)?.end ?? .now)
            }
        } catch is CancellationError {
        } catch {
            problem = error.localizedDescription
        }
    }

    func holdEnded() { if case .hold = offer { offer = nil } }
}

struct CheckInView: View {
    var app: GuardedApp?
    var reason: BlockReason?
    @Environment(AppStore.self) private var store
    @State private var conversation: Conversation?

    var body: some View {
        ZStack {
            Color.ink.ignoresSafeArea()
            if let conversation { ConversationView(conversation: conversation) }
        }
        .onAppear { if conversation == nil { conversation = Conversation(app: app, reason: reason, store: store) } }
    }
}

private struct ConversationView: View {
    @Bindable var conversation: Conversation
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var draft = ""
    @State private var pass: Pass?
    @State private var showsEmergency = false
    @FocusState private var isWriting: Bool

    private var isHeld: Bool { if case .hold = conversation.offer { true } else { false } }
    private var mood: Color { isHeld ? .coral : .sage }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(conversation.messages) { Bubble(message: $0) }
                    if conversation.isThinking {
                        ProgressView().padding(.horizontal, 16).padding(.vertical, 12).background(.card, in: .rect(cornerRadius: 20)).accessibilityLabel("Thinking")
                    }
                    if let problem = conversation.problem { failure(problem) }
                    if !conversation.isThinking { offer }
                    if let note = conversation.suggestedMemory { memory(note) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .animation(.smooth, value: conversation.messages)
                .animation(.smooth, value: conversation.offer)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .background(alignment: .top) {
                LinearGradient(colors: [mood.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom).frame(height: 320).ignoresSafeArea()
                    .animation(.smooth(duration: 0.8), value: isHeld)
            }
            .background(Color.ink.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) { if pass == nil, !isHeld { composer } }
            .navigationTitle(store.state.gatekeeper.name)
            .navigationSubtitle(conversation.app.map { "Check-in for \($0.name)" } ?? "Chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                if conversation.app != nil {
                    ToolbarItem(placement: .topBarTrailing) { Button("Emergency Pass", systemImage: "cross.case") { showsEmergency = true } }
                }
            }
            .sheet(isPresented: $showsEmergency) { EmergencyPassView() }
        }
        .onAppear { isWriting = !isHeld }
    }

    @ViewBuilder
    private var offer: some View {
        switch conversation.offer {
        case .pass(let minutes)?:
            if let app = conversation.app {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Ticket(label: "Pass", title: pass.map { Format.timer($0.end.timeIntervalSince(context.date)) } ?? "\(minutes) min", detail: app.name, started: pass != nil) {
                        isWriting = false
                        withAnimation(.snappy) { pass = store.startPass(for: app, minutes: minutes, reason: conversation.reasonGiven) }
                        open(app)
                    }
                }
                if pass != nil, app.urlScheme != nil {
                    Button("Open \(app.name)") { open(app) }.buttonStyle(PrimaryButtonStyle())
                } else if pass != nil {
                    Text("\(app.name) is open. You can go back to it now.").font(.subheadline).foregroundStyle(.secondary)
                }
            }
        case .hold(let end)?:
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Hold").font(.caption.weight(.bold)).foregroundStyle(Color(red: 0.62, green: 0.22, blue: 0.14))
                        Spacer()
                        Image(systemName: "lock.fill").font(.caption).foregroundStyle(Color(red: 0.62, green: 0.22, blue: 0.14))
                    }
                    Text("Not right now").font(.system(.title, design: .serif))
                    HStack {
                        Text(Format.timer(end.timeIntervalSince(context.date))).font(.system(.title2, design: .serif)).monospacedDigit()
                        Spacer()
                        Button("Done") { dismiss() }.font(.headline).foregroundStyle(.cream)
                            .padding(.horizontal, 20).frame(minHeight: 44).background(Color.ticketInk, in: .capsule)
                    }
                }
                .foregroundStyle(Color.ticketInk).padding(16).background(.cream, in: .rect(cornerRadius: 14))
                .onChange(of: context.date) { if context.date >= end { conversation.holdEnded() } }
            }
        case nil: EmptyView()
        }
    }

    private func failure(_ problem: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(problem).font(.subheadline)
            HStack {
                Button("Try again") { Task { await conversation.answer() } }
                if store.state.model.source == .server, OnDeviceModel.problem == nil {
                    Button("Use on-device model") {
                        store.update { $0.model.source = .onDevice }
                        Task { await conversation.answer() }
                    }
                }
            }
            .buttonStyle(.bordered)
        }
        .card()
    }

    private func memory(_ note: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Remember this?").font(.subheadline.weight(.semibold))
            Text(note).font(.subheadline).foregroundStyle(.secondary)
            HStack {
                Button("Remember") {
                    store.update { $0.gatekeeper.memory.append(note) }
                    conversation.suggestedMemory = nil
                }
                Button("No") { conversation.suggestedMemory = nil }
            }
            .buttonStyle(.bordered)
        }
        .card()
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Reply to \(store.state.gatekeeper.name)", text: $draft, axis: .vertical)
                .lineLimit(1...5).focused($isWriting).padding(.horizontal, 16).padding(.vertical, 12)
                .background(.card, in: .rect(cornerRadius: 24))
            Button("Send", systemImage: "arrow.up") {
                let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                draft = ""
                Task { await conversation.send(text) }
            }
            .labelStyle(.iconOnly).font(.headline).foregroundStyle(.black)
            .frame(width: 46, height: 46).background(.sage.opacity(canSend ? 1 : 0.35), in: .circle)
            .disabled(!canSend)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    private var canSend: Bool { !conversation.isThinking && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func open(_ app: GuardedApp) {
        if let scheme = app.urlScheme, let url = URL(string: scheme) { openURL(url) }
    }
}

private struct Bubble: View {
    var message: ChatMessage

    var body: some View {
        let isUser = message.role == .user
        Text(message.text)
            .foregroundStyle(isUser ? Color.black : .cream)
            .padding(.horizontal, 16).padding(.vertical, 11)
            .background(isUser ? Color.sage : .card, in: .rect(cornerRadius: 20))
            .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
            .padding(isUser ? .leading : .trailing, 48)
            .accessibilityLabel(isUser ? "You: \(message.text)" : message.text)
    }
}
