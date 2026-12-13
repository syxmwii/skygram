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
        return self.enabled && (self.currency || self.weather || clock || calendar || wind || rain) && !(searching && self.hideInSearch)
    }

    public struct City: Codable, Equatable {
        public let name: String
        public let latitude: Double
        public let longitude: Double
        public let country: String?
        public let admin1: String?

        public var valid: Bool {
            !name.isEmpty && name.count <= 120 && (-90...90).contains(latitude) && (-180...180).contains(longitude)
        }
    }

    public static var city: City {
        get {
            if let data = UserDefaults.standard.data(forKey: "skygram.widgets.city"),
               let value = try? JSONDecoder().decode(City.self, from: data), value.valid { return value }
            return City(name: "Москва", latitude: 55.7558, longitude: 37.6173, country: nil, admin1: nil)
        }
        set {
            guard newValue.valid, let bytes = try? JSONEncoder().encode(newValue) else { return }
            UserDefaults.standard.set(bytes, forKey: "skygram.widgets.city")
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    public static var clock: Bool {
        get { flag("skygram.widgets.clock", defaultValue: false) }
        set { setFlag("skygram.widgets.clock", newValue) }
    }
    public static var calendar: Bool {
        get { flag("skygram.widgets.calendar", defaultValue: false) }
        set { setFlag("skygram.widgets.calendar", newValue) }
    }
    public static var wind: Bool {
        get { flag("skygram.widgets.wind", defaultValue: false) }
        set { setFlag("skygram.widgets.wind", newValue) }
    }
    public static var rain: Bool {
        get { flag("skygram.widgets.rain", defaultValue: false) }
        set { setFlag("skygram.widgets.rain", newValue) }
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
