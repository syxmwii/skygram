import Foundation

/// Pinned proxies are listed first; the pin lives next to the settings, not in the account data.
public enum SkygramProxyPins {
    private static let key = "skygram.proxy.pinned.v1"

    public static func id(host: String, port: Int32) -> String {
        return "\(host.lowercased()):\(port)"
    }

    public static var pinned: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: key) }
    }

    public static func isPinned(host: String, port: Int32) -> Bool {
        return pinned.contains(id(host: host, port: port))
    }

    public static func toggle(host: String, port: Int32) {
        let value = id(host: host, port: port)
        var current = pinned
        if current.contains(value) {
            current.remove(value)
        } else {
            current.insert(value)
        }
        pinned = current
    }

    public static func isPinned(_ host: String, _ port: Int32) -> Bool {
        return isPinned(host: host, port: port)
    }

    private static let namesKey = "skygram.proxy.names.v1"

    public static var names: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: namesKey) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: namesKey) }
    }

    public static func name(host: String, port: Int32) -> String? {
        return names[id(host: host, port: port)]
    }

    public static func setName(_ name: String?, host: String, port: Int32) {
        let value = id(host: host, port: port)
        var current = names
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmed, !trimmed.isEmpty, trimmed.count <= 60 {
            current[value] = trimmed
        } else {
            current.removeValue(forKey: value)
        }
        names = current
    }
}
