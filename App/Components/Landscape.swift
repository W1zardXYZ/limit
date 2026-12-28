import SwiftUI

/// The view during a session. The sun climbs as the session goes on.
struct Landscape: View {
    var progress: Double

    var body: some View {
        Canvas { context, size in
            let sky = Gradient(colors: [Color(red: 0.52, green: 0.58, blue: 0.75), Color(red: 0.86, green: 0.67, blue: 0.68), Color(red: 0.96, green: 0.80, blue: 0.62)])
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 0.62)))

            let radius = size.width * 0.085
            let sun = CGPoint(x: size.width * 0.86, y: size.height * (0.60 - 0.46 * progress))
            let glow = Gradient(colors: [.white.opacity(0.45), .clear])
            context.fill(Path(ellipseIn: CGRect(x: sun.x - radius * 4, y: sun.y - radius * 4, width: radius * 8, height: radius * 8)),
                         with: .radialGradient(glow, center: sun, startRadius: radius * 0.6, endRadius: radius * 4))
            context.fill(Path(ellipseIn: CGRect(x: sun.x - radius, y: sun.y - radius, width: radius * 2, height: radius * 2)), with: .color(Color(red: 1, green: 0.93, blue: 0.78)))

            let hills: [(height: Double, swell: Double, wave: Double, shift: Double, color: Color)] = [
                (0.60, 0.040, 2.6, 0.4, Color(red: 0.66, green: 0.60, blue: 0.72)),
                (0.67, 0.022, 1.7, 2.1, Color(red: 0.78, green: 0.72, blue: 0.75)),
                (0.74, 0.045, 1.1, 3.6, Color(red: 0.50, green: 0.55, blue: 0.62)),
                (0.83, 0.040, 1.3, 0.9, Color(red: 0.27, green: 0.38, blue: 0.33)),
                (0.92, 0.030, 1.0, 4.4, Color(red: 0.15, green: 0.24, blue: 0.19)),
            ]
            for hill in hills {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                for x in stride(from: 0, through: size.width + 4, by: 4) {
                    let t = x / size.width * .pi * hill.wave + hill.shift
                    path.addLine(to: CGPoint(x: x, y: size.height * (hill.height - hill.swell * (sin(t) + 0.35 * sin(t * 2.3)))))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                context.fill(path, with: .linearGradient(Gradient(colors: [hill.color, hill.color.opacity(0.75)]),
                                                         startPoint: CGPoint(x: 0, y: size.height * (hill.height - 0.05)), endPoint: CGPoint(x: 0, y: size.height)))
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
