import ManagedSettings
import ManagedSettingsUI
import UIKit

final class ShieldConfig: ShieldConfigurationDataSource {
    override func configuration(shielding application: Application) -> ShieldConfiguration { screen(application.localizedDisplayName) }
    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
        screen(application.localizedDisplayName)
    }

    private func screen(_ app: String?) -> ShieldConfiguration {
        let cream = UIColor(red: 0.93, green: 0.91, blue: 0.85, alpha: 1)
        return ShieldConfiguration(
            backgroundBlurStyle: .systemUltraThinMaterialDark,
            backgroundColor: UIColor(red: 0.06, green: 0.07, blue: 0.06, alpha: 0.9),
            icon: UIImage(systemName: "sun.horizon.fill")?.withTintColor(cream, renderingMode: .alwaysOriginal),
            title: .init(text: "\(app ?? "This app") is resting", color: cream),
            subtitle: .init(text: "You drew this line. Check in if you have a reason to cross it.", color: cream.withAlphaComponent(0.65)),
            primaryButtonLabel: .init(text: "Check In", color: .black),
            primaryButtonBackgroundColor: UIColor(red: 0.66, green: 0.73, blue: 0.60, alpha: 1),
            secondaryButtonLabel: .init(text: "Not now", color: cream))
    }
}
