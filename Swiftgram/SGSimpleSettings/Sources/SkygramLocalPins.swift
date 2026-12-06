import Foundation

/// Device-only pin order, kept separately for each account and never sent to Telegram.
public enum SkygramLocalPins {
    private static let lock = NSLock()
    private static func key(_ account: Int64) -> String { "skygram.localPins.v1.\(account)" }

    public static func peers(account: Int64) -> [Int64] {
        lock.lock()
        defer { lock.unlock() }
        return UserDefaults.standard.data(forKey: key(account)).flatMap { try? JSONDecoder().decode([Int64].self, from: $0) } ?? []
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
    }
}
