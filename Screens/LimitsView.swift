import SwiftUI
#if SCREEN_TIME
import FamilyControls
#endif

struct LimitsView: View {
    @Environment(AppStore.self) private var store
    @State private var editing: Rule?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    section("Daily limits", rules: store.state.rules.filter(\.isLimit), add: "New limit", template: Rule(kind: .limit(minutes: 30, shared: false)))
                    section("Schedules", rules: store.state.rules.filter(\.isSchedule), add: "New schedule",
                            template: Rule(kind: .schedule(start: 9 * 60, end: 17 * 60), days: [2, 3, 4, 5, 6]))
                        .padding(.top, 16)
                    section("Pause only", rules: store.state.rules.filter { $0.kind == .pause }, add: "New pause", template: Rule(kind: .pause))
                        .padding(.top, 16)
                    pauseLength
                    timeIsUp
                    #if !SCREEN_TIME
                    places
                    youTube
                    #endif
                }
                .padding(.horizontal, 20).padding(.bottom, 32).readable()
            }
            .screenBackground()
            .navigationTitle("Limits")
            .sheet(item: $editing) { RuleEditor(rule: $0).sheetSize() }
        }
    }

    private var pauseLength: some View {
        HStack {
            Text("Breathe before opening")
            Spacer()
            Picker("Breathe before opening", selection: .init(get: { store.state.pauseSeconds }, set: { seconds in store.update { $0.pauseSeconds = seconds } })) {
                Text("Off").tag(0)
                ForEach([5, 10, 20, 30, 60], id: \.self) { Text("\($0) s").tag($0) }
            }
            .labelsHidden()
        }
        .card()
    }

    private var timeIsUp: some View {
        NavigationLink { TimeIsUpView() } label: {
            HStack {
                Text("When time is up")
                Spacer()
                Text(store.state.extraTimeNeedsGatekeeper == true ? "Ask the Gatekeeper" : "Ask me why").foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
            }
            .card().contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var places: some View {
        NavigationLink { PlacesView() } label: {
            HStack {
                Text("Addresses and apps")
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
            }
            .card().contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var youTube: some View {
        NavigationLink { YouTubeView() } label: {
            HStack {
                Text("YouTube in the browser")
                Spacer()
                Text(store.state.video.onlySubscriptions == true ? "Only subscriptions" : store.state.video.hidesShorts ? "Shorts hidden" : "Everything shown").foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
            }
            .card().contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func section(_ title: String, rules: [Rule], add: String, template: Rule) -> some View {
        VStack(spacing: 8) {
            SectionLabel(text: title)
            VStack(spacing: 0) {
                ForEach(rules) { rule in
                    Button { editing = rule } label: { RuleRow(rule: rule) }.buttonStyle(.plain)
                    Divider()
                }
                Button { editing = template } label: {
                    Label(add, systemImage: "plus").foregroundStyle(.gold).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .background(.card, in: .rect(cornerRadius: 20))
        }
    }
}

private struct TimeIsUpView: View {
    @Environment(AppStore.self) private var store
    @State private var idea = ""

    var body: some View {
        List {
            Group {
                Section {
                    Toggle("Ask the Gatekeeper for more time", isOn: .init(get: { store.state.extraTimeNeedsGatekeeper ?? false }, set: { isOn in store.update { $0.extraTimeNeedsGatekeeper = isOn } }))
                } footer: { Text("Off: say what for, then take up to \(AppState.longestExtraTime) more minutes.") }
                Section {
                    ForEach(store.state.ideas ?? [], id: \.self) { idea in
                        Text(idea).removable(idea) { store.update { $0.ideas?.removeAll { $0 == idea } } }
                    }
                        .onDelete { offsets in store.update { $0.ideas?.remove(atOffsets: offsets) } }
                    HStack {
                        TextField("Go for a walk", text: $idea)
                        Button("Add") {
                            let text = String(idea.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
                            if store.state.ideas?.contains(text) != true { store.update { $0.ideas = ($0.ideas ?? []) + [text] } }
                            idea = ""
                        }
                        .disabled(idea.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } header: { Text("Things I'd rather do") } footer: { Text("Suggested when your time is up.") }
            }
            .listRowBackground(Color.card)
        }
        .themedList()
        .navigationTitle("When time is up")
    }
}

private struct RuleRow: View {
    var rule: Rule
    @Environment(AppStore.self) private var store

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 8) {
                if !rule.name.isEmpty { Text(rule.name).font(.subheadline.weight(.semibold)) }
                ForEach(rule.apps) { AppLabel(app: $0) }
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 3) {
                Text(headline).font(.system(.title3, design: .rounded, weight: .bold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
                Text(status.text).font(.caption.weight(.semibold)).foregroundStyle(status.color)
            }
            .multilineTextAlignment(.trailing)
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 14).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var headline: String {
        switch rule.kind {
        case .limit(let minutes, _): Format.duration(Double(minutes) * 60)
        case .schedule(let start, let end): "\(Format.clock(start)) – \(Format.clock(end))"
        case .pause: "Pause"
        }
    }

    private var detail: String {
        if case .limit(_, let shared) = rule.kind, rule.apps.count > 1 { return "\(shared ? "shared" : "per app"), \(Format.days(rule.days).lowercased())" }
        return Format.days(rule.days)
    }

    private var status: (text: String, color: Color) {
        if !rule.appliesToday(.now), !rule.scheduleIsActive(at: .now) { return ("Not today", .secondary) }
        if rule.kind == .pause { return ("On", .sage) }
        if !rule.isLimit { return rule.scheduleIsActive(at: .now) ? ("Active now", .gold) : ("Not active now", .secondary) }
        let reached = rule.apps.contains { if case .limit(let hit)? = store.blockReason(for: $0.id) { hit.id == rule.id } else { false } }
        return reached ? ("Reached", .coral) : ("Not reached", .sage)
    }
}

struct RuleEditor: View {
    @State var rule: Rule
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var picksApps = false
    /// Sites and apps typed in here. Kept once the rule is.
    @State private var fresh: [Addition] = []
    #if SCREEN_TIME
    @State private var selection = FamilyActivitySelection()
    #endif

    private var isLocked: Bool { store.state.rules.first { $0.id == rule.id }.map(store.isLocked) ?? false }
    private var isNew: Bool { !store.state.rules.contains { $0.id == rule.id } }

    var body: some View {
        NavigationStack {
            Form {
                if isLocked { Text("This rule is closing something right now. You can change it once that's over.").listRowBackground(Color.card) }
                Group {
                    Section("Apps") {
                        ForEach(rule.apps) { app in AppLabel(app: app).removable(app.name) { rule.apps.removeAll { $0.id == app.id } } }.onDelete { rule.apps.remove(atOffsets: $0) }
                        Button("Choose apps", action: chooseApps)
                    }
                    switch rule.kind {
                    case .limit(let minutes, let shared): limitFields(minutes: minutes, shared: shared)
                    case .schedule(let start, let end): scheduleFields(start: start, end: end)
                    case .pause: EmptyView()
                    }
                    Section("Days") { DayPicker(days: $rule.days) }
                    Section("Name") { TextField("Optional", text: $rule.name) }
                    if !isNew {
                        Button("Delete", role: .destructive) {
                            store.update { $0.rules.removeAll { $0.id == rule.id } }
                            dismiss()
                        }
                    }
                }
                .listRowBackground(Color.card)
                .disabled(isLocked)
            }
            .themedList()
            .navigationTitle(rule.isLimit ? "Limit" : rule.isSchedule ? "Schedule" : "Pause")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(problem != nil || isLocked) }
            }
            #if SCREEN_TIME
            .familyActivityPicker(isPresented: $picksApps, selection: $selection)
            .onChange(of: selection) {
                rule.apps = selection.applications.compactMap { app in app.token.flatMap { GuardedApp($0, name: app.localizedDisplayName) } }
            }
            #else
            .sheet(isPresented: $picksApps) { AppPicker(selected: $rule.apps, fresh: $fresh).sheetSize(width: 400) }
            #endif
        }
    }

    @ViewBuilder
    private func limitFields(minutes: Int, shared: Bool) -> some View {
        Section {
            Stepper(value: .init(get: { minutes }, set: { rule.kind = .limit(minutes: $0, shared: shared) }), in: 5...480, step: 5) {
                Text(Format.duration(Double(minutes) * 60)).font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
            }
            if rule.apps.count > 1 {
                Toggle("Share across these apps", isOn: .init(get: { shared }, set: { rule.kind = .limit(minutes: minutes, shared: $0) }))
            }
        } header: { Text("Each day") }
    }

    @ViewBuilder
    private func scheduleFields(start: Int, end: Int) -> some View {
        Section {
            DatePicker("From", selection: clock(start) { rule.kind = .schedule(start: $0, end: end) }, displayedComponents: .hourAndMinute)
            DatePicker("To", selection: clock(end) { rule.kind = .schedule(start: start, end: $0) }, displayedComponents: .hourAndMinute)
        } header: { Text("Closed") } footer: { if let problem, !rule.apps.isEmpty { Text(problem) } }
    }

    private func clock(_ minutes: Int, set: @escaping (Int) -> Void) -> Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now)!
        } set: {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
            set(parts.hour! * 60 + parts.minute!)
        }
    }

    private var problem: String? {
        if rule.apps.isEmpty { return "Choose at least one app." }
        if rule.days.isEmpty { return "Choose at least one day." }
        // Screen Time doesn't accept shorter intervals.
        if case .schedule(let start, let end) = rule.kind, (end - start + 1440) % 1440 < 15 { return "A schedule needs at least 15 minutes." }
        return nil
    }

    private func chooseApps() {
        #if SCREEN_TIME
        Task {
            do {
                try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
                picksApps = true
            } catch { store.problem = "Limit needs Screen Time access to close apps. \(error.localizedDescription)" }
        }
        #else
        picksApps = true
        #endif
    }

    private func save() {
        store.update { state in
            let new = fresh.filter { place in rule.apps.contains { $0.id == place.id } }
            if !new.isEmpty { state.additions = (state.additions ?? []) + new }
            if let index = state.rules.firstIndex(where: { $0.id == rule.id }) { state.rules[index] = rule } else { state.rules.append(rule) }
        }
        Reminders.askPermission()
        dismiss()
    }
}

private struct DayPicker: View {
    @Binding var days: Set<Int>

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Format.orderedWeekdays, id: \.self) { day in
                let isOn = days.contains(day)
                Button(Calendar.current.veryShortWeekdaySymbols[day - 1]) { if isOn { days.remove(day) } else { days.insert(day) } }
                    .buttonStyle(.plain).font(.subheadline.weight(.semibold)).foregroundStyle(isOn ? .black : .primary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(isOn ? Color.sage : .white.opacity(0.08), in: .rect(cornerRadius: 12))
                    .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
                    .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}

#if !SCREEN_TIME
private struct AppPicker: View {
    @Binding var selected: [GuardedApp]
    @Binding var fresh: [Addition]
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var problem: String?

    private var all: [GuardedApp] {
        let known = AppCatalog.apps + store.state.ownApps + fresh.map { GuardedApp(id: $0.id, name: $0.name) }
        return known + selected.filter { app in !known.contains { $0.id == app.id } }
    }

    private func add() {
        do {
            var state = store.state
            state.additions = (state.additions ?? []) + fresh
            let place = try state.addition(from: typed)
            fresh.append(place)
            selected.append(GuardedApp(id: place.id, name: place.name))
            (typed, problem) = ("", nil)
        } catch { problem = error.localizedDescription }
    }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    ForEach(all) { app in
                        let isOn = selected.contains { $0.id == app.id }
                        Button { if isOn { selected.removeAll { $0.id == app.id } } else { selected.append(app) } } label: {
                            HStack {
                                AppLabel(app: app)
                                Spacer()
                                if isOn { Image(systemName: "checkmark").foregroundStyle(.sage) }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                    Section {
                        HStack {
                            TextField("example.com or Steam", text: $typed).literalField().onSubmit(add)
                            Button("Add", action: add).disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    } header: { Text("Something else") } footer: { Text(problem ?? "An address, or the name of an app.").foregroundStyle(problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.coral)) }
                }
                .listRowBackground(Color.card)
            }
            .themedList()
            .navigationTitle("Choose apps").inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
#endif
