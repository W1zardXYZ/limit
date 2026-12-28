import SwiftUI

/// The landscape behind Limit's full screens, the same as in the browser: dawn for a pause,
/// dusk when time is up, night when an app is closed, day when all is well.
struct Scenery: View {
    enum Time { case dawn, day, dusk, night }

    var time: Time
    /// 0 is the horizon, 1 is high above it.
    var rise: Double
    var pace: Double = 2.4
    var number: Int?
    /// Brings the hills up, so that a longer list of answers stands on them.
    var isNear = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drifts = false

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size, sun = min(size.height * 0.3, size.width * 0.58), height = reduceMotion ? 0.6 : rise
            ZStack {
                LinearGradient(stops: [.init(color: sky[0], location: 0), .init(color: sky[1], location: 0.45), .init(color: sky[2], location: 0.72)], startPoint: .top, endPoint: .bottom)
                if time == .night {
                    Canvas { context, size in
                        for index in 0..<40 {
                            // Spread evenly, so that it looks random but stays put.
                            let x = (Double(index) * 0.7549).truncatingRemainder(dividingBy: 1), y = (Double(index) * 0.5698).truncatingRemainder(dividingBy: 1) * 0.55
                            context.fill(Path(ellipseIn: CGRect(x: x * size.width, y: y * size.height, width: index % 5 == 0 ? 3 : 2, height: index % 5 == 0 ? 3 : 2)), with: .color(.white.opacity(0.6)))
                        }
                    }
                }
                ForEach(0..<3) { index in
                    let spot = [(0.08, 0.36, 0.5), (0.92, 0.29, 0.38), (0.98, 0.5, 0.52)][index]
                    CloudShape().fill(cloud).frame(width: size.width * spot.2, height: size.width * spot.2 * 0.37)
                        .position(x: size.width * spot.0, y: size.height * spot.1)
                        // Only the drifting repeats. Colors and everything else change once.
                        .animation(.easeInOut(duration: 26).repeatForever()) { $0.offset(x: size.width * (drifts ? 0.05 : -0.04) * (index == 1 ? -1 : 1)) }
                }
                ZStack {
                    Circle().fill(orb.opacity(0.14)).frame(width: sun * 1.9).scaleEffect(0.86 + height * 0.2)
                    Circle().fill(orb.opacity(0.26)).frame(width: sun * 1.42).scaleEffect(0.86 + height * 0.2)
                    Circle().fill(RadialGradient(colors: [orb.mix(with: .white, by: 0.38), orb], center: UnitPoint(x: 0.36, y: 0.3), startRadius: 0, endRadius: sun * 0.6)).frame(width: sun)
                    if let number {
                        Text("\(number)").font(.system(size: sun * 0.3, weight: .heavy, design: .rounded)).monospacedDigit()
                            .foregroundStyle(Color(red: 0.36, green: 0.24, blue: 0.02))
                    }
                }
                .scaleEffect((0.74 + height * 0.26) * (time == .night ? 0.45 : 1))
                .position(x: size.width * (time == .night ? 0.8 : 0.5), y: time == .night ? size.height * 0.24 : size.height * (isNear ? 0.36 : 0.52) + (1 - height) * sun * 0.68)
                .animation(.easeInOut(duration: pace), value: height)
                ForEach(0..<3) { index in
                    HillShape(index: index).fill(hills[index]).frame(height: size.height * ([0.42, 0.37, 0.32][index] + (isNear ? 0.17 : 0))).frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .animation(.easeInOut(duration: 1.2), value: time)
            .animation(.easeInOut(duration: 1.2), value: isNear)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .onAppear { drifts = !reduceMotion }
    }

    private var sky: [Color] {
        switch time {
        case .dawn: [.hex(0x8CCBD2), .hex(0xF9DCA5), .hex(0xFFB27D)]
        case .day: [.hex(0x4FB0D8), .hex(0x9BD9E4), .hex(0xE2F4E2)]
        case .dusk: [.hex(0x2A2F63), .hex(0xA9527C), .hex(0xFF9C64)]
        case .night: [.hex(0x111C40), .hex(0x2C477A), .hex(0x5B86A8)]
        }
    }

    private var hills: [Color] {
        switch time {
        case .dawn: [.hex(0x8DBF98), .hex(0x4B8F78), .hex(0x1F5A52)]
        case .day: [.hex(0xA5D39A), .hex(0x58A582), .hex(0x1F6A5C)]
        case .dusk: [.hex(0x7B4A72), .hex(0x41385F), .hex(0x1C2443)]
        case .night: [.hex(0x34566A), .hex(0x1F4250), .hex(0x122D38)]
        }
    }

    private var orb: Color {
        switch time { case .dusk: .hex(0xFF7F4D); case .night: .cream; default: .hex(0xFFD15C) }
    }

    private var cloud: Color {
        switch time { case .dusk: .hex(0xFFC2A0).opacity(0.36); case .night: .white.opacity(0.08); default: .white.opacity(0.72) }
    }
}

extension Color {
    static func hex(_ value: Int) -> Color {
        Color(red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}

private struct HillShape: Shape {
    var index: Int

    func path(in rect: CGRect) -> Path {
        let (swell, wave, shift) = [(0.10, 2.1, 0.6), (0.11, 1.6, 2.4), (0.10, 1.3, 4.6)][index]
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for x in stride(from: rect.minX, through: rect.maxX + 4, by: 4) {
            path.addLine(to: CGPoint(x: x, y: rect.minY + rect.height * swell * (1 - sin(x / rect.width * .pi * wave + shift))))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return path
    }
}

private struct CloudShape: Shape {
    func path(in rect: CGRect) -> Path {
        func puff(_ x: Double, _ y: Double, _ radius: Double) -> Path {
            Path(ellipseIn: CGRect(x: rect.minX + rect.width * (x - radius), y: rect.maxY - rect.width * (y + radius), width: rect.width * radius * 2, height: rect.width * radius * 2))
        }
        let base = Path(roundedRect: CGRect(x: rect.minX, y: rect.maxY - rect.width * 0.22, width: rect.width, height: rect.width * 0.22), cornerRadius: rect.width * 0.11)
        return base.union(puff(0.36, 0.2, 0.19)).union(puff(0.62, 0.17, 0.15))
    }
}
