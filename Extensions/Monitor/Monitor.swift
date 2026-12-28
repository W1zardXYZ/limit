import DeviceActivity

final class Monitor: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) { refresh() }
    override func intervalDidEnd(for activity: DeviceActivityName) { refresh() }
    override func intervalWillEndWarning(for activity: DeviceActivityName) { refresh() }

    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        Signals.markReached(event.rawValue)
        refresh()
    }

    /// Without readable state, leave the current shields alone.
    private func refresh() {
        if let state = Storage.load() { Enforcer.apply(state) }
    }
}
