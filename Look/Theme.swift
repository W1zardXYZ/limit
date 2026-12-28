import SwiftUI

extension Color {
    static let ink = Color.hex(0x0E1B20)
    static let card = Color.hex(0x172930)
    static let sage = Color.hex(0x9ED3B0)
    static let gold = Color.hex(0xFFD15C)
    static let coral = Color.hex(0xFF9D7D)
    static let cream = Color.hex(0xFBF3E2)
    static let ticketInk = Color(red: 0.13, green: 0.13, blue: 0.10)
}

extension Font {
    /// For what covers an app. The Mac's own text styles are made for lists and settings and look lost there.
    #if os(macOS)
    static let coverTitle = system(size: 34, weight: .heavy, design: .rounded), cover = system(size: 16, weight: .semibold, design: .rounded)
    #else
    static let coverTitle = system(.largeTitle, design: .rounded, weight: .heavy), cover = system(.headline, design: .rounded)
    #endif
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
        #if os(macOS)
        formStyle(.grouped).scrollContentBackground(.hidden).background(Backdrop())
        #else
        scrollContentBackground(.hidden).background(Backdrop())
        #endif
    }

    func screenBackground() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity).background(Backdrop())
    }
}

/// Night with a little light left at the top.
private struct Backdrop: View {
    var body: some View {
        LinearGradient(stops: [.init(color: .hex(0x245058), location: 0), .init(color: .ink, location: 0.42)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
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
        configuration.label.font(.cover.bold()).foregroundStyle(Color.hex(0x2C2208))
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(.gold.opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.35), in: .capsule)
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
