import AppKit

/// Asks a browser about its front tab through macOS automation. The user allows that once per browser.
struct Browser: Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    /// The four-letter names each browser gives its front tab and that tab's address and title.
    private var tab = "acTa", address = "URL "

    static let all = [
        Browser(id: "company.thebrowser.dia", name: "Dia"),
        Browser(id: "com.apple.Safari", name: "Safari", tab: "cTab", address: "pURL"),
        Browser(id: "com.google.Chrome", name: "Chrome"),
        Browser(id: "company.thebrowser.Browser", name: "Arc"),
        Browser(id: "com.microsoft.edgemac", name: "Edge"),
        Browser(id: "com.brave.Browser", name: "Brave"),
        Browser(id: "com.vivaldi.Vivaldi", name: "Vivaldi"),
        Browser(id: "com.google.chrome.for.testing", name: "Chrome for Testing"),
    ]

    @MainActor static var installed: [Browser] { all.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.id) != nil && $0.id != "com.google.chrome.for.testing" } }

    enum Permission: Sendable { case allowed, denied, notAsked, notRunning }

    /// Asking shows the system's question if the user hasn't answered it yet, and waits for the answer.
    @concurrent
    func permission(asking: Bool) async -> Permission {
        let target = NSAppleEventDescriptor(bundleIdentifier: id)
        return switch AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, asking) {
        case noErr: .allowed
        case OSStatus(errAEEventNotPermitted): .denied
        case OSStatus(procNotFound): .notRunning
        default: .notAsked
        }
    }

    struct Page: Equatable, Sendable { var url: URL; var title: String }

    @concurrent
    func frontPage(of process: pid_t) async -> Page? {
        guard let text = ask(process, for: address), let url = URL(string: text) else { return nil }
        return Page(url: url, title: ask(process, for: "pnam") ?? "")
    }

    @concurrent
    func closeFrontTab(of process: pid_t) async -> Bool {
        let event = NSAppleEventDescriptor(eventClass: "core".code, eventID: "clos".code, targetDescriptor: .init(processIdentifier: process), returnID: -1, transactionID: 0)
        event.setParam(frontTab, forKeyword: "----".code)
        guard let reply = try? event.sendEvent(options: .waitForReply, timeout: 3) else { return false }
        return reply.paramDescriptor(forKeyword: "errn".code)?.int32Value ?? 0 == 0
    }

    private func ask(_ process: pid_t, for property: String) -> String? {
        let event = NSAppleEventDescriptor(eventClass: "core".code, eventID: "getd".code, targetDescriptor: .init(processIdentifier: process), returnID: -1, transactionID: 0)
        event.setParam(Self.property(property, of: frontTab), forKeyword: "----".code)
        return (try? event.sendEvent(options: .waitForReply, timeout: 2))?.paramDescriptor(forKeyword: "----".code)?.stringValue
    }

    private var frontTab: NSAppleEventDescriptor {
        Self.property(tab, of: Self.specifier(want: "cwin", form: "indx", data: .init(int32: 1), in: .null()))
    }

    private static func property(_ name: String, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        specifier(want: "prop", form: "prop", data: .init(typeCode: name.code), in: container)
    }

    private static func specifier(want: String, form: String, data: NSAppleEventDescriptor, in container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(.init(typeCode: want.code), forKeyword: "want".code)
        record.setDescriptor(.init(enumCode: form.code), forKeyword: "form".code)
        record.setDescriptor(data, forKeyword: "seld".code)
        record.setDescriptor(container, forKeyword: "from".code)
        return record.coerce(toDescriptorType: "obj ".code)!
    }
}

private extension String {
    var code: FourCharCode { utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
}
