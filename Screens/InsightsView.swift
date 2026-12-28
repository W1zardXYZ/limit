import Charts
import SwiftUI

struct InsightsView: View {
    enum Range: String, CaseIterable, Identifiable {
        case week, month, year
        var id: Self { self }
        var component: Calendar.Component { switch self { case .week: .weekOfYear; case .month: .month; case .year: .year } }
        var bar: Calendar.Component { self == .year ? .month : .day }
    }

    @Environment(AppStore.self) private var store
    @State private var range = Range.week
    @State private var anchor = Date.now
    @State private var selected: Date?

    private var calendar: Calendar { .current }
    private var interval: DateInterval { calendar.dateInterval(of: range.component, for: anchor)! }

    private var bars: [(start: Date, seconds: TimeInterval)] {
        var bars: [(Date, TimeInterval)] = [], start = interval.start
        while start < interval.end {
            let bar = calendar.dateInterval(of: range.bar, for: start)!
            bars.append((bar.start, store.usage(on: bar)))
            start = bar.end
        }
        return bars
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Range", selection: $range) { ForEach(Range.allCases) { Text($0.rawValue.capitalized).tag($0) } }.pickerStyle(.segmented).labelsHidden()
                    summary
                    chart
                    counts
                    history
                }
                .padding(.horizontal, 20).padding(.bottom, 32).readable()
            }
            .screenBackground()
            .navigationTitle("Insights")
            .toolbar { ShareLink(item: recap) }
            .onChange(of: range) { anchor = .now; selected = nil }
        }
    }

    private var summary: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(Format.duration(store.usage(on: interval))).font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                Text(comparison).font(.subheadline).foregroundStyle(.sage)
                Text(title).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Earlier", systemImage: "chevron.left") { step(-1) }.disabled(interval.start <= store.state.firstUse)
            Button("Later", systemImage: "chevron.right") { step(1) }.disabled(interval.end > .now)
        }
        .labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.circle)
        .padding(.top, 8)
    }

    private var chart: some View {
        let bars = bars
        return VStack(alignment: .leading, spacing: 12) {
            if let selected, let bar = bars.last(where: { $0.start <= selected }) {
                Text("\(bar.start.formatted(range == .year ? .dateTime.month(.wide) : .dateTime.weekday(.wide).month().day())): \(Format.duration(bar.seconds))").font(.subheadline)
            } else {
                Text("Choose a bar for details").font(.subheadline).foregroundStyle(.secondary)
            }
            Chart(bars, id: \.start) { bar in
                BarMark(x: .value("Date", bar.start, unit: range.bar), y: .value("Hours", bar.seconds / 3600))
                    .foregroundStyle(calendar.isDate(bar.start, equalTo: .now, toGranularity: range.bar) ? Color.gold : .sage)
                    .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: range.bar, count: range == .month ? 7 : 1)) { _ in
                    AxisValueLabel(format: range == .week ? .dateTime.weekday(.abbreviated) : range == .month ? .dateTime.day() : .dateTime.month(.narrow), centered: range != .month)
                }
            }
            .chartYAxisLabel("hours")
            .chartXSelection(value: $selected)
            .frame(height: 170)
        }
        .card()
    }

    private var counts: some View {
        let checkIns = store.state.checkIns.filter { interval.contains($0.date) }
        let holds = checkIns.count { $0.outcome == .hold }
        let sessions = store.state.pastSessions.count { $0.completed && interval.contains($0.start) }
        return HStack(spacing: 8) {
            ForEach([("Check-ins", checkIns.count), ("Passes", checkIns.count - holds), ("Holds", holds), ("Sessions", sessions)], id: \.0) { label, value in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(value)").font(.system(.title, design: .rounded, weight: .bold))
                    Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                .card(padding: 12).accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder
    private var history: some View {
        let checkIns = store.state.checkIns.filter { interval.contains($0.date) }.suffix(20).reversed()
        if !checkIns.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("Check-ins").font(.headline)
                ForEach(Array(checkIns)) { item in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.appName).font(.subheadline.weight(.medium))
                            Text(item.reason).font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        switch item.outcome {
                        case .pass(let minutes): Text("Pass, \(minutes)m").foregroundStyle(.sage)
                        case .hold: Text("Hold").foregroundStyle(.coral)
                        }
                    }
                    .font(.subheadline)
                }
            }
            .card()
        }
    }

    private var title: String {
        switch range {
        case .week: "\(interval.start.formatted(.dateTime.month().day())) – \((interval.end - 1).formatted(.dateTime.month().day()))"
        case .month: anchor.formatted(.dateTime.month(.wide).year())
        case .year: anchor.formatted(.dateTime.year())
        }
    }

    /// Averages per day so far, so an unfinished week compares fairly.
    private var comparison: String {
        let previous = calendar.dateInterval(of: range.component, for: interval.start - 1)!
        guard previous.end > store.state.firstUse else { return "No earlier \(range.rawValue) to compare" }
        func perDay(_ interval: DateInterval) -> TimeInterval {
            let start = max(interval.start, calendar.startOfDay(for: store.state.firstUse)), end = min(interval.end, .now)
            return store.usage(on: interval) / max(1, (end.timeIntervalSince(start) / 86400).rounded(.up))
        }
        let change = perDay(interval) - perDay(previous)
        if abs(change) < 60 { return "About the same per day as the \(range.rawValue) before" }
        return "\(Format.duration(abs(change))) \(change < 0 ? "less" : "more") per day than the \(range.rawValue) before"
    }

    private var recap: String { "My \(range.rawValue) with Limit: \(Format.duration(store.usage(on: interval))) in guarded apps, \(store.state.streak(at: .now))-day streak." }

    private func step(_ amount: Int) {
        selected = nil
        anchor = calendar.date(byAdding: range.component, value: amount, to: anchor)!
    }
}
