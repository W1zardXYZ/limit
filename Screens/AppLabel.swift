import SwiftUI
#if SCREEN_TIME
import FamilyControls
#endif

struct AppLabel: View {
    var app: GuardedApp

    var body: some View {
        #if SCREEN_TIME
        if let token = app.token { Label(token) } else { named }
        #else
        named
        #endif
    }

    private var named: some View {
        HStack(spacing: 12) {
            Text(app.name.prefix(1).uppercased()).font(.caption.weight(.bold)).foregroundStyle(.sage)
                .frame(width: 28, height: 28).background(.white.opacity(0.07), in: .rect(cornerRadius: 8))
                .accessibilityHidden(true)
            Text(app.name)
        }
    }
}
