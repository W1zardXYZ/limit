import SwiftUI

struct TodayView: View {
    @Binding var screen: Screen
    @Environment(AppStore.self) private var store
    @State private var showsEmergency = false
    @State private var showsSetup = false

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                ScrollView { content(now: context.date).padding(.bottom, 32) }.scrollIndicators(.never)
            }
            .screenBackground()
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Emergency Pass", systemImage: "cross.case") { showsEmergency = true }
                }
            }
            .sheet(isPresented: $showsEmergency) { EmergencyPassView() }
            #if os(iOS)
            .sheet(isPresented: $showsSetup) { SetupView() }
            #endif
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let used = store.state.limitProgress(at: now), isUsedUp = used ?? 0 >= 1
        VStack(spacing: 20) {
            VStack(spacing: 6) {
                Text(now.formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.system(.headline, design: .rounded))
                    .foregroundStyle(isUsedUp ? Color.cream : .hex(0x143B38)).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(Format.duration(store.usage(on: Calendar.current.dateInterval(of: .day, for: now)!)))
                    .font(.system(size: 56, weight: .bold, design: .rounded)).monospacedDigit()
                Text(used.map { "\(Int($0 * 100))% of today's limits" } ?? "in guarded apps today").foregroundStyle(.cream.opacity(0.85))
            }
            .foregroundStyle(.cream)
            .frame(maxWidth: .infinity).frame(height: 370)
            // The day's allowance as a sun: high with time left, below the hills once it is used up.
            .background {
                Scenery(time: isUsedUp ? .dusk : .day, rise: 1 - (used ?? 0.15), framing: .open)
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.84), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                    .padding(.top, -200)
            }
            .accessibilityElement(children: .combine)

            VStack(spacing: 20) {
                ForEach(store.state.passes.filter { $0.start <= now && now < $0.end }) { pass in
                    activePass(pass, now: now)
                }
                ForEach(store.state.visits.filter { $0.start <= now && now < $0.end }) { visit in
                    timeLeft(store.state.app(visit.appID)?.name ?? "App", until: visit.end, now: now) { store.endVisit(visit) }
                }
                if store.state.rules.isEmpty { firstSteps } else { closedApps(now: now) }
                quote(now: now)
                streak(now: now)
            }
            .padding(.horizontal, 20).readable()
        }
    }

    private func activePass(_ pass: Pass, now: Date) -> some View {
        timeLeft(pass.isEmergency ? "Emergency Pass" : "Pass for \(pass.appID.flatMap(store.state.app)?.name ?? "app")", until: pass.end, now: now) { store.endPass(pass) }
    }

    private func timeLeft(_ title: String, until end: Date, now: Date, finish: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(Format.timer(end.timeIntervalSince(now))).font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
            }
            Spacer()
            Button("End now", action: finish).buttonStyle(.bordered)
        }
        .card()
    }

    private var firstSteps: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Draw your first line").font(.system(.title2, design: .rounded, weight: .bold))
            Text("Pick the apps that take more than you meant to give, and how much of the day they get.").foregroundStyle(.secondary)
            Button("Add a limit") { screen = .limits }.buttonStyle(PrimaryButtonStyle())
        }
        .card()
    }

    @ViewBuilder
    private func closedApps(now: Date) -> some View {
        let closed = store.state.guardedApps.filter { store.blockReason(for: $0.id, at: now) != nil }
        VStack(alignment: .leading, spacing: 4) {
            if closed.isEmpty {
                Text("Everything is open").font(.headline)
                Text("No limit is used up and no schedule is running.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("Closed right now").font(.headline).padding(.bottom, 4)
                ForEach(closed) { app in
                    Button { store.checkingIn = app } label: {
                        HStack {
                            AppLabel(app: app)
                            Spacer()
                            Text("Check in").font(.subheadline.weight(.medium)).foregroundStyle(.sage)
                        }
                        .frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            #if os(iOS) && !SCREEN_TIME
            Button("How Limit steps in front of apps") { showsSetup = true }.font(.subheadline).padding(.top, 8)
            #endif
        }
        .card()
    }

    private func quote(now: Date) -> some View {
        let quotes = [
            ("The cost of a thing is the amount of what I will call life which is required to be exchanged for it.", "Henry David Thoreau, Walden"),
            ("Our life is frittered away by detail.", "Henry David Thoreau, Walden"),
            ("My experience is what I agree to attend to.", "William James, The Principles of Psychology"),
            ("Time is but the stream I go a-fishing in.", "Henry David Thoreau, Walden"),
        ]
        let quote = quotes[Calendar.current.ordinality(of: .day, in: .era, for: now)! % quotes.count]
        return VStack(alignment: .leading, spacing: 8) {
            Text("“\(quote.0)”").font(.system(.title3, design: .rounded, weight: .bold))
            Text(quote.1).font(.footnote).foregroundStyle(.secondary)
        }
        .card()
    }

    private func streak(now: Date) -> some View {
        let calendar = Calendar.current, count = store.state.streak(at: now)
        let days = (0..<7).reversed().map { calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: now))! }
        return VStack(alignment: .leading, spacing: 12) {
            Label("\(count)-day streak", systemImage: "flame.fill").font(.system(.title3, design: .rounded, weight: .bold)).labelStyle(.titleAndIcon)
            HStack(spacing: 6) {
                ForEach(days, id: \.self) { day in
                    let kept = day >= calendar.startOfDay(for: store.state.firstUse) && store.state.keptBoundaries(on: day)
                    VStack(spacing: 6) {
                        Capsule().fill(kept ? Color.sage : .white.opacity(0.1)).frame(height: 7)
                        Text(day.formatted(.dateTime.weekday(.narrow))).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityHidden(true)
            Text("Days without an Emergency Pass or an abandoned Session.").font(.footnote).foregroundStyle(.secondary)
        }
        .card()
    }
}

struct EmergencyPassView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var hours = 0.5

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text("Real emergency?").font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("Opens every app. No questions, but it ends your streak.").multilineTextAlignment(.center).foregroundStyle(.secondary)
            }
            Picker("Length", selection: $hours) {
                Text("30 min").tag(0.5)
                Text("1 hour").tag(1.0)
                Text("24 hours").tag(24.0)
            }
            .pickerStyle(.segmented)
            Ticket(label: "Emergency Pass", title: hours == 0.5 ? "30 min" : hours == 1 ? "1 hour" : "24 hours", detail: "All apps", started: false) {
                store.startEmergencyPass(hours: hours)
                dismiss()
            }
        }
        #if os(macOS)
        .overlay(alignment: .topTrailing) { Button("Close", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).buttonStyle(.borderless).keyboardShortcut(.cancelAction) }
        #endif
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheetSize(width: 420, height: 320)
        .presentationDetents([.medium])
        .presentationBackground(Color(red: 0.32, green: 0.12, blue: 0.09))
    }
}
