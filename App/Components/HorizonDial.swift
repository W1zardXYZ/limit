import SwiftUI

/// The day's allowance as a sun: high with time left, below the horizon once it is used up.
struct HorizonDial: View {
    /// 0...1 of today's limits used, `nil` without limits.
    var used: Double?

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size, sun = size.height * 0.62, horizon = size.height * 0.8
            let top = sun / 2 + 4, bottom = horizon + sun / 2
            let y = top + (bottom - top) * (used ?? 0)
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [.gold, .sage], startPoint: .top, endPoint: .bottom))
                    .frame(width: sun, height: sun)
                    .position(x: size.width / 2, y: y)
                    .mask(alignment: .top) { Rectangle().frame(height: horizon - 5) }
                Circle()
                    .stroke(.sage.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [2, 5]))
                    .frame(width: sun, height: sun)
                    .position(x: size.width / 2, y: y)
                    .mask(alignment: .bottom) { Rectangle().frame(height: size.height - horizon - 5) }
                Capsule().fill(.sage).frame(width: size.width * 0.82, height: 4).position(x: size.width / 2, y: horizon)
            }
        }
        .animation(.smooth(duration: 0.8), value: used)
        .accessibilityHidden(true)
    }
}
