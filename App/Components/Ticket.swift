import SwiftUI

/// A Pass that starts when its stub is torn off.
struct Ticket: View {
    var label: String
    var title: String
    var detail: String
    var started: Bool
    var start: () -> Void

    @State private var pull: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let tearDistance: CGFloat = 44

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(label).font(.caption.weight(.bold)).foregroundStyle(Color(red: 0.45, green: 0.33, blue: 0.10))
                    Spacer()
                    Text(detail).font(.caption).foregroundStyle(Color.ticketInk.opacity(0.7))
                }
                Text(title).font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit().contentTransition(.numericText())
            }
            .padding(16)
            .background(.cream, in: .rect(topLeadingRadius: 14, bottomLeadingRadius: 14, bottomTrailingRadius: 6, topTrailingRadius: 6))

            if !started {
                VStack(spacing: 6) {
                    Text("Pull").font(.caption.weight(.bold))
                    Image(systemName: "arrow.right")
                }
                .frame(width: 78).frame(maxHeight: .infinity)
                .background(.cream, in: .rect(topLeadingRadius: 6, bottomLeadingRadius: 6, bottomTrailingRadius: 14, topTrailingRadius: 14))
                .overlay(alignment: .leading) {
                    Line().stroke(Color.ticketInk.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 4])).frame(width: 1).opacity(pull > 0 ? 0 : 1)
                }
                .offset(x: pull)
                .rotationEffect(.degrees(reduceMotion ? 0 : pull / 14), anchor: .bottomLeading)
                .gesture(
                    DragGesture()
                        .onChanged { pull = max(0, min($0.translation.width, 110)) }
                        .onEnded { _ in
                            if pull > tearDistance { start() }
                            withAnimation(.snappy) { pull = 0 }
                        }
                )
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .foregroundStyle(Color.ticketInk)
        .fixedSize(horizontal: false, vertical: true)
        .sensoryFeedback(.impact(weight: .medium), trigger: pull > tearDistance) { $1 }
        .sensoryFeedback(.success, trigger: started) { $1 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(started ? [] : .isButton)
        .accessibilityHint(started ? "" : "Starts the Pass")
        .accessibilityAction { if !started { start() } }
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path { Path { $0.move(to: rect.origin); $0.addLine(to: CGPoint(x: rect.minX, y: rect.maxY)) } }
    }
}
