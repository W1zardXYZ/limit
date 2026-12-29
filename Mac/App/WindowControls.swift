import AppKit
import SwiftUI

/// Close, minimize and quit for a covered window, whose own buttons are under the cover.
struct WindowControls: View {
    var name: String
    var isFullScreen: Bool
    var perform: (WindowAction) -> Void

    var body: some View {
        // Small windows have no room for the words.
        ViewThatFits(in: .horizontal) {
            row.labelStyle(.titleAndIcon)
            row.labelStyle(.iconOnly)
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(.cream).buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading).padding(14)
    }

    private var row: some View {
        HStack(spacing: 8) {
            button("Close window", "xmark", .close)
            // macOS doesn't minimize windows in full screen.
            if !isFullScreen { button("Minimize", "minus", .minimize) }
            button("Quit \(name)", "power", .quit)
        }
        .fixedSize()
    }

    private func button(_ title: String, _ icon: String, _ action: WindowAction) -> some View {
        Button { perform(action) } label: {
            Label(title, systemImage: icon).padding(.horizontal, 12).frame(minWidth: 30, minHeight: 30).background(.black.opacity(0.28), in: .capsule).contentShape(.capsule)
        }
        .help(title)
    }
}

enum WindowAction {
    case close, minimize, quit

    /// Presses the window's own button, so the app can still ask about unsaved work.
    /// That needs the Accessibility permission. Without it the app is hidden, which gets it out of the way too.
    @MainActor
    func perform(on process: pid_t, frame: CGRect) {
        guard let app = NSRunningApplication(processIdentifier: process) else { return }
        if self == .quit { app.terminate(); return }
        guard Accessibility.isAllowed else {
            app.hide()
            if !UserDefaults.standard.bool(forKey: "askedForAccessibility") { Accessibility.askPermission() }
            UserDefaults.standard.set(true, forKey: "askedForAccessibility")
            return
        }
        if !press(process, frame) { app.hide() }
    }

    private func press(_ process: pid_t, _ frame: CGRect) -> Bool {
        guard let window = Accessibility.window(of: process, at: frame),
              let button = Accessibility.value(window, self == .close ? kAXCloseButtonAttribute : kAXMinimizeButtonAttribute), CFGetTypeID(button) == AXUIElementGetTypeID() else { return false }
        return AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) == .success
    }
}
