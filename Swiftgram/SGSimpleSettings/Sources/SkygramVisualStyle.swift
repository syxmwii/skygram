import Foundation

public enum SkygramVisualStyle: String, CaseIterable {
    case skygram, material, nothing, classic

    private static let key = "skygram.visualStyle.v1"
    private static let accentKey = "skygram.visualStyle.accent.v1"
    public static let didChange = Notification.Name("Skygram.VisualStyle.didChange")
    public static let atLaunch = selected
    public static let accentAtLaunch = accent

    public static var selected: SkygramVisualStyle {
        return UserDefaults.standard.string(forKey: key).flatMap(SkygramVisualStyle.init(rawValue:)) ?? .skygram
    }

    public static var accent: Int {
        return max(0, min(2, UserDefaults.standard.integer(forKey: accentKey)))
    }

    public static func selectAccent(_ value: Int) {
        UserDefaults.standard.set(max(0, min(2, value)), forKey: accentKey)
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    public static func select(_ style: SkygramVisualStyle) {
        UserDefaults.standard.set(style.rawValue, forKey: key)
        AyuGramSettings.shared.updateExtra { $0.disableLiquidGlass = style == .classic }
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}
