import Foundation

public enum SkygramVisualStyle: String, CaseIterable {
    case skygram, material, nothing, classic

    private static let key = "skygram.visualStyle.v1"
    private static let accentKey = "skygram.visualStyle.accent.v1"
    public static let didChange = Notification.Name("Skygram.VisualStyle.didChange")
    private static let launchSnapshot = (style: selected, accent: accent)
    public static var atLaunch: SkygramVisualStyle { return launchSnapshot.style }
    public static var accentAtLaunch: Int { return launchSnapshot.accent }

    public static var selected: SkygramVisualStyle {
        return UserDefaults.standard.string(forKey: key).flatMap(SkygramVisualStyle.init(rawValue:)) ?? .skygram
    }

    public static var accent: Int {
        let defaults = UserDefaults.standard
        let key = accentKey + "." + selected.rawValue
        let value = defaults.object(forKey: key) as? Int ?? defaults.integer(forKey: accentKey)
        return max(0, min(2, value))
    }

    public static func selectAccent(_ value: Int) {
        UserDefaults.standard.set(max(0, min(2, value)), forKey: accentKey + "." + selected.rawValue)
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    public static func select(_ style: SkygramVisualStyle) {
        UserDefaults.standard.set(style.rawValue, forKey: key)
        AyuGramSettings.shared.updateExtra { $0.disableLiquidGlass = style == .classic }
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}
