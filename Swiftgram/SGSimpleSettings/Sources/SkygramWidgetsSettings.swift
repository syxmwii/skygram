import Foundation

/// Search accessory pills with a master switch and independent source preferences.
public enum SkygramWidgetsSettings {
    public static let didChange = Notification.Name("Skygram.Widgets.didChange")

    private static let enabledKey = "skygram.widgets.enabled"
    private static let currencyKey = "skygram.widgets.currency"
    private static let weatherKey = "skygram.widgets.weather"
    private static let hideInSearchKey = "skygram.widgets.hideInSearch"

    private static func flag(_ key: String, defaultValue: Bool) -> Bool {
        if UserDefaults.standard.object(forKey: key) == nil {
            return defaultValue
        }
        return UserDefaults.standard.bool(forKey: key)
    }

    private static func setFlag(_ key: String, _ value: Bool) {
        UserDefaults.standard.set(value, forKey: key)
        NotificationCenter.default.post(name: self.didChange, object: nil)
    }

    public static func isVisible(searching: Bool) -> Bool {
        return self.enabled && (self.currency || self.weather) && !(searching && self.hideInSearch)
    }

    public static var enabled: Bool {
        get { self.flag(self.enabledKey, defaultValue: true) }
        set { self.setFlag(self.enabledKey, newValue) }
    }

    public static var currency: Bool {
        get { self.flag(self.currencyKey, defaultValue: true) }
        set { self.setFlag(self.currencyKey, newValue) }
    }

    public static var weather: Bool {
        get { self.flag(self.weatherKey, defaultValue: true) }
        set { self.setFlag(self.weatherKey, newValue) }
    }

    public static var hideInSearch: Bool {
        get { self.flag(self.hideInSearchKey, defaultValue: false) }
        set { self.setFlag(self.hideInSearchKey, newValue) }
    }
}
