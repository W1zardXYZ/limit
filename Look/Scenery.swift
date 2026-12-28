import SwiftUI

/// The landscape behind Limit's full screens, the same as in the browser (see Extension/scene.js): dawn for a pause,
/// dusk when time is up, night when an app is closed, day when all is well.
struct Scenery: View {
    enum Time { case dawn, day, dusk, night }
    /// How the landscape is framed: `breath` is all sun, `ground` has room for answers on the hill, `near` even more,
    /// `open` is mostly sky, `talk` steps back, `banner` is a strip.
    enum Framing { case breath, ground, near, open, talk, banner }

    var time: Time
    /// 0 is setting behind the hills, 1 is high above them.
    var rise: Double
    var framing = Framing.ground
    /// How far the breath has filled the sun, from 0 to 1. Only for `breath`.
    var fullness = 0.0
    /// Seconds for the sun to get to a new place, and for a breath in or out.
    var pace = 2.2
    /// Spoken from inside the sun.
    var words: String?
    var note: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                LinearGradient(stops: [.init(color: sky[0], location: 0), .init(color: sky[1], location: 0.46), .init(color: sky[2], location: 0.76)], startPoint: .top, endPoint: .bottom)
                Self.stars.opacity(time == .night ? 1 : time == .dusk ? 0.5 : 0)
                RadialGradient(colors: [orb.mix(with: .white, by: 0.55), orb.opacity(0)], center: UnitPoint(x: 0.5, y: 0.44), startRadius: 0, endRadius: max(size.width, size.height) * 0.62)
                    .opacity(isBreathing ? 0.1 + fullness * 0.9 : time == .night || time == .dusk ? 0.12 : 0.35)
                    .animation(breath, value: fullness)
                clouds(size)
                sun(size)
                ForEach(0..<3) { index in hill(index, size).offset(y: size.height * hillTops[index]) }
                    .offset(y: isBreathing && !reduceMotion ? size.height * (0.025 - fullness * 0.04) : 0)
                    .animation(breath, value: fullness)
                if let words {
                    VStack(spacing: 2) {
                        Text(words).font(.system(size: max(17, min(size.width, size.height) * 0.043), weight: .heavy, design: .rounded))
                        if let note { Text(note).font(.system(.subheadline, design: .rounded, weight: .bold)).opacity(0.75) }
                    }
                    .foregroundStyle(Color.hex(0x4A3104)).id(words).transition(.opacity).animation(.easeInOut(duration: 0.4), value: words)
                    .position(x: size.width / 2, y: size.height * 0.43)
                }
            }
            .animation(.easeInOut(duration: max(1.6, pace * 0.8)), value: time)
            .animation(.timingCurve(0.45, 0, 0.25, 1, duration: pace), value: rise)
            .animation(.timingCurve(0.45, 0, 0.25, 1, duration: 2.2), value: framing)
        }
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private var isBreathing: Bool { framing == .breath }
    private var breath: Animation { .timingCurve(0.42, 0, 0.4, 1, duration: pace) }

    // MARK: Sun

    private func sun(_ size: CGSize) -> some View {
        let diameter = framing == .banner ? size.height * 0.6 : min(size.width, size.height) * 0.54
        let (x, y, scale): (Double, Double, Double) = switch framing {
        case .breath: (0.5, 0.43, 1)
        case .ground: (0.5, 0.37 - rise * 0.21, 0.44)
        case .near: (0.5, 0.24 - rise * 0.13, 0.34)
        case .open: (0.5, 0.8 - rise * 0.54, 0.6)
        case .talk: (0.84, 0.2, 0.31)
        case .banner: (0.7, 0.62 - rise * 0.24, 1)
        }
        let full = reduceMotion ? 0.6 : fullness
        return ZStack {
            // The rings leave the sun one after the other while breathing in.
            ForEach(0..<3) { index in
                Circle().fill(orb.opacity([0.18, 0.13, 0.08][index]))
                    .scaleEffect(isBreathing ? 0.58 + (0.7 + Double(index) * 0.27) * full : [1.3, 1.62, 1.98][index])
                    .animation(breath.delay(0.13 * Double(index + 1)), value: fullness)
            }
            Circle().fill(RadialGradient(colors: [orb.mix(with: .white, by: 0.45), orb], center: UnitPoint(x: 0.38, y: 0.3), startRadius: 0, endRadius: diameter * 0.58))
                .scaleEffect(isBreathing ? 0.56 + 0.44 * full : 1)
                .animation(breath, value: fullness)
        }
        .frame(width: diameter, height: diameter).scaleEffect(scale).position(x: size.width * x, y: size.height * y)
    }

    // MARK: Hills

    /// The tops from back to front, as shares of the height.
    private var hillTops: [Double] {
        switch framing {
        case .breath, .open: [0.46, 0.45, 0.54]
        case .ground: [0.06, 0.05, 0.17]
        case .near: [-0.08, -0.10, 0]
        case .talk: [0.48, 0.48, 0.58]
        case .banner: [0.08, 0.14, 0.36]
        }
    }

    /// Always in the same proportions. A narrow screen shows less of it, never a squeezed one.
    private func hill(_ index: Int, _ size: CGSize) -> some View {
        let width = framing == .banner ? max(size.width, 900) : max(size.width, size.height * 3), scale = width / 3000, color = hills[index]
        let light = index == 2 ? color.mix(with: hills[1], by: 0.3) : color.mix(with: sky[2], by: 0.16)
        return ZStack(alignment: .topLeading) {
            Drawing(path: Self.trees[index], scale: scale).fill(color.mix(with: .hex(0x0B1C22), by: 0.16)).frame(width: width, height: width / 5)
            Drawing(path: Self.hills[index], scale: scale)
                .fill(LinearGradient(stops: [.init(color: light, location: 0), .init(color: color, location: 1)], startPoint: UnitPoint(x: 0, y: 0.15), endPoint: UnitPoint(x: 0, y: 0.85)))
                .frame(width: width, height: width / 5)
            color.frame(width: width, height: size.height).offset(y: width / 5 - 1)
        }
        .frame(width: width, height: width / 5, alignment: .topLeading).offset(x: (size.width - width) / 2)
    }

    // MARK: Clouds and stars

    /// Each crosses the sky in its own time, over minutes, and they start in different places.
    private func clouds(_ size: CGSize) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: reduceMotion)) { context in
            let short = min(size.width, size.height), now = context.date.timeIntervalSinceReferenceDate
            ForEach(0..<3) { index in
                let (top, share, least, most, seconds, start) = [(0.15, 0.34, 170.0, 400.0, 420.0, 0.62), (0.30, 0.20, 110, 240, 610, 0.29), (0.07, 0.25, 130, 300, 530, 0.07)][index]
                let width = framing == .banner ? 90 : min(most, max(least, short * share)), shape = Self.clouds[index]
                let way = (now - Self.opened) / seconds + start
                Drawing(path: shape.path, scale: width / shape.width).fill(cloud).frame(width: width, height: width * shape.height / shape.width)
                    .opacity([1, 0.8, 0.65][index])
                    .offset(x: way.truncatingRemainder(dividingBy: 1) * (size.width + width + 40) - width - 20, y: size.height * top)
            }
        }
    }

    private static let opened = Date.now.timeIntervalSinceReferenceDate

    private static let stars = Canvas { context, size in
        for index in 0..<60 {
            // The same ones every time, without a pattern.
            func spread(_ seed: Double) -> Double { let value = sin(Double(index + 1) * seed) * 43758.5453; return value - value.rounded(.down) }
            let width = 1.4 + spread(39.425) * 2
            context.fill(Path(ellipseIn: CGRect(x: spread(12.9898) * size.width, y: spread(78.233) * size.height * 0.55, width: width, height: width)), with: .color(.white.opacity(0.3 + spread(93.989) * 0.6)))
        }
    }

    // MARK: Shapes, the same as in the browser

    private static let clouds: [(width: Double, height: Double, path: Path)] = [
        (320, 110, Path(drawing: "M44 110C10 110 0 88 10 70 18 56 34 50 48 54 50 26 74 8 102 14 118 -6 156 -4 172 20 190 10 214 18 220 40 242 32 264 44 266 64 292 62 314 74 312 92 311 104 300 110 284 110Z")),
        (240, 70, Path(drawing: "M30 70C6 70 -2 50 12 40 22 32 34 34 42 38 50 14 82 8 98 26 116 14 142 20 148 38 170 30 192 38 196 52 216 50 234 56 230 64 228 69 220 70 210 70Z")),
        (280, 84, Path(drawing: "M26 84C4 84 -4 66 10 54 20 46 32 48 40 52 46 34 66 28 82 36 92 8 134 0 154 22 164 32 166 40 166 46 184 36 208 40 214 56 238 52 262 60 258 74 256 82 246 84 232 84Z")),
    ]

    /// In a box of 3000 by 600. The sun rises behind the dip in the middle.
    private static let hills = [
        "M0 250C120 236 210 196 320 160 410 131 470 128 540 160 640 206 720 176 830 128 900 98 962 104 1040 158 1140 228 1270 292 1450 300 1620 307 1730 262 1850 204 1950 156 2010 160 2090 192 2180 228 2250 170 2370 112 2470 64 2560 78 2650 128 2760 190 2880 196 3000 176V600H0Z",
        "M0 392C260 352 480 330 760 336 1010 341 1180 384 1390 380 1660 375 1840 268 2110 222 2360 180 2610 190 3000 262V600H0Z",
        "M0 190C330 176 620 214 900 262 1180 310 1380 312 1640 300 1990 284 2300 330 2560 340 2760 347 2890 336 3000 320V600H0Z",
    ].map(Path.init(drawing:))

    private static let trees: [Path] = [
        Path(),
        Path { tree in
            for (x, y, size) in [(330.0, 346.0, 62.0), (372, 344, 46), (1890, 286, 60), (1932, 274, 44), (1968, 262, 54)] { tree.addPine(x, y, size) }
            for (x, y, size) in [(1010.0, 350.0, 50.0), (1052, 356, 36), (2590, 196, 54)] { tree.addRoundTree(x, y, size) }
        },
        Path { tree in
            for (x, y, size) in [(660.0, 224.0, 92.0), (728, 238, 66), (2190, 318, 84), (2250, 324, 60)] { tree.addPine(x, y, size) }
            for (x, y, size) in [(1205.0, 304.0, 78.0), (1262, 308, 54), (2700, 344, 80)] { tree.addRoundTree(x, y, size) }
        },
    ]

    // MARK: Colors

    private var sky: [Color] {
        switch time {
        case .dawn: [.hex(0x7FC4CF), .hex(0xF6D9A4), .hex(0xFFB585)]
        case .day: [.hex(0x4AABD6), .hex(0x98D8E6), .hex(0xE6F5E0)]
        case .dusk: [.hex(0x252A5C), .hex(0x9D4D7C), .hex(0xFF9A66)]
        case .night: [.hex(0x0F1C3A), .hex(0x274468), .hex(0x5A86A0)]
        }
    }

    private var hills: [Color] {
        switch time {
        case .dawn: [.hex(0x9CC3A4), .hex(0x4F937D), .hex(0x1D5650)]
        case .day: [.hex(0xA9D6A2), .hex(0x559F80), .hex(0x1D6156)]
        case .dusk: [.hex(0x87507A), .hex(0x463A66), .hex(0x1C2345)]
        case .night: [.hex(0x35586C), .hex(0x20414F), .hex(0x112A33)]
        }
    }

    private var orb: Color {
        switch time { case .dusk: .hex(0xFF8550); case .night: .cream; default: .hex(0xFFD15C) }
    }

    private var cloud: Color {
        switch time { case .dawn: .white.opacity(0.69); case .day: .white.opacity(0.82); case .dusk: .hex(0xFFC2A0).opacity(0.32); case .night: .white.opacity(0.11) }
    }
}

extension Color {
    static func hex(_ value: Int) -> Color {
        Color(red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}

private struct Drawing: Shape {
    var path: Path
    var scale: Double

    func path(in _: CGRect) -> Path { path.applying(CGAffineTransform(scaleX: scale, y: scale)) }
}

private extension Path {
    /// Reads the few commands used here: M, H, V, C and Z, all absolute.
    init(drawing: String) {
        self.init()
        let scanner = Scanner(string: drawing)
        var command: Character = "M"
        func point() -> CGPoint { CGPoint(x: scanner.scanDouble() ?? 0, y: scanner.scanDouble() ?? 0) }
        while !scanner.isAtEnd {
            if let letters = scanner.scanCharacters(from: .uppercaseLetters), let last = letters.last { command = last }
            switch command {
            case "M": move(to: point())
            case "H": addLine(to: CGPoint(x: scanner.scanDouble() ?? 0, y: currentPoint?.y ?? 0))
            case "V": addLine(to: CGPoint(x: currentPoint?.x ?? 0, y: scanner.scanDouble() ?? 0))
            case "C":
                let first = point(), second = point()
                addCurve(to: point(), control1: first, control2: second)
            default:
                closeSubpath()
                return
            }
        }
    }

    mutating func addPine(_ x: Double, _ y: Double, _ size: Double) {
        func at(_ across: Double, _ up: Double) -> CGPoint { CGPoint(x: x + across * size, y: y - up * size) }
        move(to: at(0, 1))
        addCurve(to: at(0.32, 0.38), control1: at(0.1, 0.7), control2: at(0.2, 0.55))
        addQuadCurve(to: at(0.2, 0.24), control: at(0.36, 0.24))
        addLine(to: at(-0.2, 0.24))
        addQuadCurve(to: at(-0.32, 0.38), control: at(-0.36, 0.24))
        addCurve(to: at(0, 1), control1: at(-0.2, 0.55), control2: at(-0.1, 0.7))
        addRect(CGRect(x: x - size * 0.08, y: y - size * 0.25, width: size * 0.16, height: size * 0.31))
    }

    mutating func addRoundTree(_ x: Double, _ y: Double, _ size: Double) {
        addEllipse(in: CGRect(x: x - size * 0.38, y: y - size, width: size * 0.76, height: size * 0.76))
        addRect(CGRect(x: x - size * 0.045, y: y - size * 0.4, width: size * 0.09, height: size * 0.46))
    }
}
