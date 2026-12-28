import SwiftUI

extension Color {
    static let ink = Color(red: 0.055, green: 0.067, blue: 0.055)
    static let card = Color(red: 0.115, green: 0.13, blue: 0.108)
    static let sage = Color(red: 0.68, green: 0.75, blue: 0.61)
    static let gold = Color(red: 0.82, green: 0.67, blue: 0.40)
    static let coral = Color(red: 0.91, green: 0.50, blue: 0.40)
    static let cream = Color(red: 0.93, green: 0.91, blue: 0.85)
    static let ticketInk = Color(red: 0.13, green: 0.13, blue: 0.10)
}

extension ShapeStyle where Self == Color {
    static var sage: Color { .sage }
    static var gold: Color { .gold }
    static var coral: Color { .coral }
    static var cream: Color { .cream }
}

extension View {
    func card(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.card, in: .rect(cornerRadius: 20))
    }

    /// The app's colors for a `Form` or `List`.
    func themedList() -> some View {
        scrollContentBackground(.hidden).background(Color.ink.ignoresSafeArea())
    }

    func screenBackground() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.ink.ignoresSafeArea())
    }
}

extension ShapeStyle where Self == Color { static var card: Color { .card } }

struct SectionLabel: View {
    var text: String
    var body: some View {
        Text(text).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The one filled button on a screen.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).foregroundStyle(.black)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(.sage.opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.35), in: .capsule)
    }
}

enum Format {
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        return minutes < 60 ? "\(minutes)m" : minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }

    static func timer(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        return total >= 3600 ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60) : String(format: "%d:%02d", total / 60, total % 60)
    }

    static func clock(_ minutes: Int) -> String {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now)!.formatted(date: .omitted, time: .shortened)
    }

    static func days(_ days: Set<Int>) -> String {
        switch days {
        case Set(1...7): "Every day"
        case [2, 3, 4, 5, 6]: "Weekdays"
        case [1, 7]: "Weekends"
        default: orderedWeekdays.filter(days.contains).map { Calendar.current.shortWeekdaySymbols[$0 - 1] }.joined(separator: ", ")
        }
    }

    /// Weekday numbers starting with the user's first day of the week.
    static var orderedWeekdays: [Int] { (0..<7).map { (Calendar.current.firstWeekday - 1 + $0) % 7 + 1 } }
}
