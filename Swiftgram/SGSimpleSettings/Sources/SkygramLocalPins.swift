import Foundation

/// Device-only pin order, kept separately for each account and never sent to Telegram.
public enum SkygramLocalPins {
    public static let didChange = Notification.Name("SkygramLocalPinsDidChange")
    private static let lock = NSLock()
    private static func key(_ account: Int64) -> String { "skygram.localPins.v1.\(account)" }

    public static func peers(account: Int64) -> [Int64] {
        lock.lock()
        defer { lock.unlock() }
        return UserDefaults.standard.data(forKey: key(account)).flatMap { try? JSONDecoder().decode([Int64].self, from: $0) } ?? []
    }

    private static var cache: [Int64: Set<Int64>] = [:]

    /// Fast membership check for list rows: `peers(account:)` is cached until the next write.
    public static func contains(account: Int64, peer: Int64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let values: Set<Int64>
        if let cached = cache[account] {
            values = cached
        } else {
            values = Set(UserDefaults.standard.data(forKey: key(account)).flatMap { try? JSONDecoder().decode([Int64].self, from: $0) } ?? [])
            cache[account] = values
        }
        return values.contains(peer)
    }

    public static func setPinned(_ pinned: Bool, account: Int64, peer: Int64) {
        lock.lock()
        defer { lock.unlock() }
        let defaults = UserDefaults.standard
        let storageKey = key(account)
        var values = defaults.data(forKey: storageKey).flatMap { try? JSONDecoder().decode([Int64].self, from: $0) } ?? []
        values.removeAll { $0 == peer }
        if pinned { values.insert(peer, at: 0) }
        if let encoded = try? JSONEncoder().encode(values) { defaults.set(encoded, forKey: storageKey) }
        cache[account] = Set(values)
        DispatchQueue.main.async { NotificationCenter.default.post(name: didChange, object: account) }
    }
}
