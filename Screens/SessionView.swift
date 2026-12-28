import SwiftUI

struct SessionView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        if let session = store.state.session { RunningSession(session: session) } else { NewSession() }
    }
}

private struct RunningSession: View {
    var session: FocusSession
    @Environment(AppStore.self) private var store
    @State private var asksToEnd = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date, phase = session.phase(at: now)
            ZStack {
                Scenery(time: .dawn, rise: min(1, session.elapsed(at: now) / session.plan.totalLength), framing: .open)
                VStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.plan.name).font(.system(.title, design: .rounded, weight: .bold))
                        Text(subtitle(phase)).font(.subheadline)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer()
                    Text(Format.timer(phase?.remaining ?? 0)).font(.system(size: 76, weight: .bold, design: .rounded)).monospacedDigit()
                    Text(session.pausedAt != nil ? "Paused, apps stay closed" : "ends at \(session.plannedEnd(at: now).formatted(date: .omitted, time: .shortened))").font(.subheadline)
                    Spacer()
                    Spacer()
                    HStack(spacing: 12) {
                        Button(session.pausedAt == nil ? "Pause" : "Resume", systemImage: session.pausedAt == nil ? "pause.fill" : "play.fill", action: store.togglePause)
                            .labelStyle(.iconOnly).frame(width: 52, height: 52).background(.black.opacity(0.75), in: .circle)
                        Button("End early") { asksToEnd = true }.frame(maxWidth: .infinity, minHeight: 52).background(.black.opacity(0.75), in: .capsule)
                    }
                    .font(.headline).foregroundStyle(.cream).buttonStyle(.plain)
                }
                .foregroundStyle(Color.ticketInk)
                .padding(20)
            }
            .onChange(of: phase == nil, initial: true) { if phase == nil { store.refresh() } }
        }
        .confirmationDialog("End this session?", isPresented: $asksToEnd, titleVisibility: .visible) {
            Button("End early", role: .destructive, action: store.endSessionEarly)
            Button("Keep going", role: .cancel) {}
        } message: { Text("Your apps open again and your streak starts over.") }
    }

    private func subtitle(_ phase: FocusSession.Phase?) -> String {
        guard session.plan.isPomodoro, let phase else { return session.plan.appIDs.count == 1 ? "1 app closed" : "\(session.plan.appIDs.count) apps closed" }
        return phase.isBreak ? "Break, apps are open" : "Round \(phase.index / 2 + 1) of \(session.plan.rounds)"
    }
}

private struct NewSession: View {
    @Environment(AppStore.self) private var store
    @State private var plan = SessionPlan()

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if !store.state.presets.isEmpty {
                        Section("Saved") {
                            ForEach(store.state.presets) { preset in
                                Button { store.startSession(preset) } label: {
                                    HStack {
                                        Text(preset.name).foregroundStyle(.primary)
                                        Spacer()
                                        Text(preset.isPomodoro ? "\(preset.rounds) × \(preset.focusMinutes)m" : "\(preset.focusMinutes)m").foregroundStyle(.secondary)
                                        Image(systemName: "play.fill").foregroundStyle(.sage)
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain).frame(minHeight: 28)
                                .removable(preset.name) { store.update { $0.presets.removeAll { $0.id == preset.id } } }
                            }
                            .onDelete { offsets in store.update { $0.presets.remove(atOffsets: offsets) } }
                        }
                    }
                    Section("Time") {
                        Picker("Style", selection: .init(get: { plan.isPomodoro }, set: { plan.breakMinutes = $0 ? 5 : 0; plan.rounds = $0 ? 4 : 1 })) {
                            Text("Regular").tag(false)
                            Text("Pomodoro").tag(true)
                        }
                        .pickerStyle(.segmented)
                        Stepper("Focus for \(plan.focusMinutes) min", value: $plan.focusMinutes, in: 5...180, step: 5)
                        if plan.isPomodoro {
                            Stepper("Break for \(plan.breakMinutes) min", value: $plan.breakMinutes, in: 1...30)
                            Stepper("\(plan.rounds) rounds", value: $plan.rounds, in: 2...8)
                        }
                    }
                    Section("Close these apps") {
                        if store.state.guardedApps.isEmpty { Text("Add apps under Limits first.").foregroundStyle(.secondary) }
                        ForEach(store.state.guardedApps) { app in
                            Toggle(isOn: .init(get: { plan.appIDs.contains(app.id) }, set: { if $0 { plan.appIDs.insert(app.id) } else { plan.appIDs.remove(app.id) } })) { AppLabel(app: app) }
                        }
                    }
                    Section {
                        TextField("Name", text: $plan.name)
                        Button("Save as preset") { store.update { var copy = plan; copy.id = UUID(); $0.presets.append(copy) } }
                            .disabled(plan.name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .listRowBackground(Color.card)
            }
            .themedList()
            .navigationTitle("Session")
            .safeAreaInset(edge: .bottom) {
                Button("Start session") {
                    Reminders.askPermission()
                    store.startSession(plan)
                }
                .buttonStyle(PrimaryButtonStyle()).padding(.horizontal, 20).padding(.bottom, 8)
            }
            .onChange(of: store.state.guardedApps.map(\.id), initial: true) { plan.appIDs = Set($1) }
        }
    }
}
