import Foundation

public enum NortGramMapProvider: String, CaseIterable {
    case apple, openStreetMap, yandex

    public static let didChange = Notification.Name("nortgram.map.providerChanged")

    public static var current: Self {
        get {
            let storage = UserDefaults.standard
            if storage.bool(forKey: "nortgram.osm.maps") { return .openStreetMap }
            return storage.bool(forKey: "nortgram.yandex.maps") ? .yandex : .apple
        }
        set {
            UserDefaults.standard.set(newValue == .yandex, forKey: "nortgram.yandex.maps")
            UserDefaults.standard.set(newValue == .openStreetMap, forKey: "nortgram.osm.maps")
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    public var credit: String {
        switch self {
        case .apple: return ""
        case .openStreetMap: return "© OpenStreetMap contributors"
        case .yandex: return "© Яндекс"
        }
    }

    public var attributionURL: String {
        switch self {
        case .apple: return ""
        case .openStreetMap: return "https://www.openstreetmap.org/copyright"
        case .yandex: return "https://yandex.ru/maps/"
        }
    }

    var cachePrefix: String {
        switch self {
        case .apple: return ""
        case .openStreetMap: return "osm-"
        case .yandex: return "ya-"
        }
    }

    // One HTTP cache for both visible MapKit tiles and inline previews.
    public static let tileSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 64 << 20, diskPath: "nortgram-tiles")
        config.requestCachePolicy = .useProtocolCachePolicy
        config.httpMaximumConnectionsPerHost = 4
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        return URLSession(configuration: config)
    }()

    public func tileRequest(x: Int, y: Int, zoom: Int) -> URLRequest? {
        guard (0...(self == .openStreetMap ? 19 : 21)).contains(zoom),
              (0..<(1 << zoom)).contains(x), (0..<(1 << zoom)).contains(y) else { return nil }
        let address: String
        switch self {
        case .apple: return nil
        case .openStreetMap: address = "https://tile.openstreetmap.org/\(zoom)/\(x)/\(y).png"
        case .yandex: address = "https://vmusic.space:8444/tiles/\(zoom)/\(x)/\(y)"
        }
        guard let url = URL(string: address) else { return nil }
        var request = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 8)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "iOS"
        request.setValue("NortGram/\(version) (iOS; +https://github.com/syxmwii/skygram)", forHTTPHeaderField: "User-Agent")
        return request
    }
}
