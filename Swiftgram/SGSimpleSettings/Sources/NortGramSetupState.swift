import Foundation

/// This preference belongs to the installation. Adding another account must not
/// reset the tabs or appearance shared by the existing accounts.
public enum NortGramSetupState {
    private static let key = "nortgram.firstSetup.pending"

    public static func observe(hasAccounts: Bool, loggingIn: Bool, defaults: UserDefaults = .standard) {
        // The first authorization is observed as an unauthorized context with
        // no accounts. Keep the marker while the authorized account opens.
        // Existing installations get a permanent "already configured" marker.
        guard defaults.object(forKey: key) == nil else { return }
        if !hasAccounts && loggingIn {
            defaults.set(true, forKey: key)
        } else if hasAccounts {
            defaults.set(false, forKey: key)
        }
    }

    public static func isPending(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: key)
    }

    public static func didPresent(defaults: UserDefaults = .standard) {
        defaults.set(false, forKey: key)
    }
}
