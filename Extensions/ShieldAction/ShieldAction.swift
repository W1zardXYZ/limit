import ManagedSettings

final class ShieldAction: ShieldActionDelegate {
    override func handle(action: ManagedSettings.ShieldAction, for application: ApplicationToken, completionHandler: @escaping (ShieldActionResponse) -> Void) {
        guard action == .primaryButtonPressed else { return completionHandler(.close) }
        Signals.pendingCheckIn = GuardedApp(application)?.id
        completionHandler(.openParentalControlsApp)
    }
}
