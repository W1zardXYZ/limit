import AppKit
import ApplicationServices

/// Reads other apps' windows, once the user allowed that. Everything is measured from the top of the main screen, like the window list.
enum Accessibility {
    static var isAllowed: Bool { AXIsProcessTrusted() }

    /// macOS shows its own question. The constant for this key isn't safe to use from Swift 6.
    static func askPermission() { AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }

    static func window(of process: pid_t, at frame: CGRect) -> AXUIElement? {
        let app = AXUIElementCreateApplication(process)
        // An app that hangs must not take this one with it.
        AXUIElementSetMessagingTimeout(app, 1)
        return elements(app, kAXWindowsAttribute).first {
            guard let found = self.frame($0) else { return false }
            return abs(found.minX - frame.minX) < 2 && abs(found.minY - frame.minY) < 2 && abs(found.width - frame.width) < 2 && abs(found.height - frame.height) < 2
        }
    }

    /// Where a browser's window shows its page, next to its tabs and tools.
    static func page(of process: pid_t, in frame: CGRect) -> CGRect? {
        guard isAllowed, let window = window(of: process, at: frame) else { return nil }
        // Dia doesn't list the page itself, only the bar right above it.
        if let bar = elements(window, kAXChildrenAttribute).first(where: { value($0, kAXIdentifierAttribute) as? String == "navigationBar" }).flatMap(self.frame) {
            let margin = max(0, frame.maxX - bar.maxX)
            return CGRect(x: bar.minX, y: bar.maxY, width: bar.width, height: frame.maxY - margin - bar.maxY)
        }
        // Elsewhere it is the innermost of the big parts.
        var element = window, page = frame
        for _ in 0..<16 {
            guard value(element, kAXRoleAttribute) as? String != "AXWebArea" else { break }
            let parts = elements(element, kAXChildrenAttribute).compactMap { part in self.frame(part).map { (part, $0.intersection(page)) } }
            guard let biggest = parts.max(by: { $0.1.area < $1.1.area }), biggest.1.area > page.area * 0.4 else { break }
            (element, page) = biggest
        }
        return page.area < frame.area ? page : nil
    }

    static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private static func elements(_ element: AXUIElement, _ name: String) -> [AXUIElement] { value(element, name) as? [AXUIElement] ?? [] }

    private static func frame(_ element: AXUIElement) -> CGRect? {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let position = value(element, kAXPositionAttribute), let extent = value(element, kAXSizeAttribute), CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(extent) == AXValueGetTypeID(),
              AXValueGetValue(position as! AXValue, .cgPoint, &origin), AXValueGetValue(extent as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
