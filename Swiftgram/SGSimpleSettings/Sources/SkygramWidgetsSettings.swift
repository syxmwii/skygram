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
        return self.enabled && (self.currency || self.weather || clock || calendar || wind || rain || events || contacts || music) && !(searching && self.hideInSearch)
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

    public static let identifiers = ["currency", "weather", "wind", "rain", "clock", "date", "events", "contacts", "music"]
    public static var order: [String] {
        get {
            let saved = UserDefaults.standard.stringArray(forKey: "skygram.widgets.order") ?? []
            var result: [String] = []
            for id in saved + identifiers where identifiers.contains(id) && !result.contains(id) { result.append(id) }
            return result
        }
        set {
            guard newValue.count == identifiers.count, Set(newValue) == Set(identifiers) else { return }
            UserDefaults.standard.set(newValue, forKey: "skygram.widgets.order")
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }
    public static func size(_ id: String) -> Int {
        min(2, max(0, UserDefaults.standard.object(forKey: "skygram.widgets.size." + id) as? Int ?? 1))
    }
    public static func cycleSize(_ id: String) {
        guard identifiers.contains(id) else { return }
        UserDefaults.standard.set((size(id) + 1) % 3, forKey: "skygram.widgets.size." + id)
        NotificationCenter.default.post(name: didChange, object: nil)
    }
    public static var events: Bool {
        get { flag("skygram.widgets.events", defaultValue: false) }
        set { setFlag("skygram.widgets.events", newValue) }
    }
    public static var contacts: Bool {
        get { flag("skygram.widgets.contacts", defaultValue: false) }
        set { setFlag("skygram.widgets.contacts", newValue) }
    }
    public static var music: Bool {
        get { flag("skygram.widgets.music", defaultValue: false) }
        set { setFlag("skygram.widgets.music", newValue) }
    }

    private static func eventKey(_ account: Int64, _ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "skygram.events.\(account).\(parts.year ?? 0).\(parts.month ?? 0).\(parts.day ?? 0)"
    }
    public static func event(_ account: Int64, _ date: Date) -> String {
        UserDefaults.standard.string(forKey: eventKey(account, date)) ?? ""
    }
    public static func setEvent(_ text: String, account: Int64, date: Date) {
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        UserDefaults.standard.set(trimmed.isEmpty ? nil : trimmed, forKey: eventKey(account, date))
        NotificationCenter.default.post(name: didChange, object: nil)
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

/// Main-thread, process-local transport. No track metadata is persisted by the widget.
public final class SkygramLiveStatus {
    public static let changed = Notification.Name("Skygram.LiveStatus.changed")
    private static var accounts: [Int64: SkygramLiveStatus] = [:]
    public static func status(_ account: Int64) -> SkygramLiveStatus {
        if let status = accounts[account] { return status }
        let status = SkygramLiveStatus()
        accounts[account] = status
        return status
    }
    public private(set) var title = ""
    public private(set) var playing = false
    public private(set) var downloads = 0
    public private(set) var deadline: Date?
    public private(set) var endOfTrack = false
    public private(set) var recordedSince: Date?
    private var recorder: ObjectIdentifier?
    private var player: ObjectIdentifier?
    public var toggle: (() -> Void)?
    public var readLevels: ((@escaping (String?) -> Void) -> Void)?

    public func recording(owner: AnyObject, active: Bool) {
        if active {
            guard recorder != ObjectIdentifier(owner) else { return }
            recordedSince = Date()
            recorder = ObjectIdentifier(owner)
        } else {
            guard recorder == ObjectIdentifier(owner) else { return }
            recordedSince = nil
            recorder = nil
        }
        NotificationCenter.default.post(name: Self.changed, object: self)
    }

    public func update(owner: AnyObject, title: String, playing: Bool, downloads: Int, deadline: Date?, endOfTrack: Bool, toggle: @escaping () -> Void) {
        player = ObjectIdentifier(owner)
        self.toggle = toggle
        guard self.title != title || self.playing != playing || self.downloads != downloads || self.deadline != deadline || self.endOfTrack != endOfTrack else { return }
        self.title = title
        self.playing = playing
        self.downloads = downloads
        self.deadline = deadline
        self.endOfTrack = endOfTrack
        NotificationCenter.default.post(name: Self.changed, object: self)
    }

    public func clear(owner: AnyObject) {
        guard player == ObjectIdentifier(owner) else { return }
        update(owner: owner, title: "", playing: false, downloads: 0, deadline: nil, endOfTrack: false, toggle: {})
        player = nil
        readLevels = nil
        toggle = nil
    }
}
