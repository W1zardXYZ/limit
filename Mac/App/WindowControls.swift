import ApplicationServices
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

    static var isAllowed: Bool { AXIsProcessTrusted() }

    /// macOS shows its own question. The constant for this key isn't safe to use from Swift 6.
    static func askPermission() { AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }

    /// Presses the window's own button, so the app can still ask about unsaved work.
    /// That needs the Accessibility permission. Without it the app is hidden, which gets it out of the way too.
    @MainActor
    func perform(on process: pid_t, frame: CGRect) {
        guard let app = NSRunningApplication(processIdentifier: process) else { return }
        if self == .quit { app.terminate(); return }
        guard Self.isAllowed else {
            app.hide()
            if !UserDefaults.standard.bool(forKey: "askedForAccessibility") { Self.askPermission() }
            UserDefaults.standard.set(true, forKey: "askedForAccessibility")
            return
        }
        if !press(process, frame) { app.hide() }
    }

    private func press(_ process: pid_t, _ frame: CGRect) -> Bool {
        let app = AXUIElementCreateApplication(process)
        // An app that hangs must not take this one with it.
        AXUIElementSetMessagingTimeout(app, 1)
        guard let windows = Self.value(app, kAXWindowsAttribute) as? [AXUIElement],
              let window = windows.first(where: { Self.frame($0).map { abs($0.minX - frame.minX) < 2 && abs($0.minY - frame.minY) < 2 && abs($0.width - frame.width) < 2 && abs($0.height - frame.height) < 2 } ?? false }),
              let button = Self.value(window, self == .close ? kAXCloseButtonAttribute : kAXMinimizeButtonAttribute), CFGetTypeID(button) == AXUIElementGetTypeID() else { return false }
        return AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) == .success
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    /// Measured from the top of the main screen, like the window list.
    private static func frame(_ window: AXUIElement) -> CGRect? {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let position = value(window, kAXPositionAttribute), let extent = value(window, kAXSizeAttribute), CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(extent) == AXValueGetTypeID(),
              AXValueGetValue(position as! AXValue, .cgPoint, &origin), AXValueGetValue(extent as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }
}
