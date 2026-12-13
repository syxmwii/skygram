import Foundation

/// Device lock for individual chats: Face ID / Touch ID with the device passcode as the fallback.
/// Locked peers stay on the phone; the lock only gates opening the chat.
public enum SkygramChatLock {
    public static let didChange = Notification.Name("SkygramChatLockDidChange")

    private static let lock = NSLock()
    private static var cache: [Int64: Set<Int64>] = [:]
    /// Keyed by account and peer: the same peer id in two accounts must not share an unlock.
    private static var unlockedAt: [String: Date] = [:]

    private static func graceKey(peer: Int64, account: Int64) -> String {
        return "\(account):\(peer)"
    }

    private static func key(_ account: Int64) -> String {
        return "skygram.lockedChats.v1.\(account)"
    }

    private static func read(_ account: Int64) -> Set<Int64> {
        if let cached = cache[account] {
            return cached
        }
        let values = Set(UserDefaults.standard.data(forKey: key(account)).flatMap { try? JSONDecoder().decode([Int64].self, from: $0) } ?? [])
        cache[account] = values
        // Migrate locks created before the notification extension shared this key.
        publish(values, account: account)
        return values
    }

    private static func publish(_ values: Set<Int64>, account: Int64) {
        UserDefaults(suiteName: APP_GROUP_IDENTIFIER)?.set(values.sorted().map { String($0) }, forKey: key(account))
    }

    public static func lockedPeers(account: Int64) -> Set<Int64> {
        lock.lock()
        defer { lock.unlock() }
        return read(account)
    }

    public static func isLocked(peer: Int64, account: Int64) -> Bool {
        return lockedPeers(account: account).contains(peer)
    }

    public static func setLocked(_ locked: Bool, peer: Int64, account: Int64) {
        lock.lock()
        defer { lock.unlock() }
        var values = read(account)
        if locked {
            values.insert(peer)
        } else {
            values.remove(peer)
            UserDefaults.standard.removeObject(forKey: overrideKey(peer: peer, account: account))
            unlockedAt[graceKey(peer: peer, account: account)] = nil
        }
        cache[account] = values
        if let data = try? JSONEncoder().encode(values.sorted()) {
            UserDefaults.standard.set(data, forKey: key(account))
        }
        publish(values, account: account)
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: SkygramChatLock.didChange, object: nil)
        }
    }

    /// Grace window after an unlock: minutes during which the chat opens without asking again.
    public static var graceMinutes: Int {
        get {
            return UserDefaults.standard.object(forKey: "skygram.chatLock.grace") as? Int ?? 1
        }
        set {
            lock.lock()
            unlockedAt.removeAll()
            UserDefaults.standard.set(max(0, min(60, newValue)), forKey: "skygram.chatLock.grace")
            lock.unlock()
            NotificationCenter.default.post(name: SkygramChatLock.didChange, object: nil)
        }
    }

    private static func overrideKey(peer: Int64, account: Int64) -> String {
        "skygram.chatLock.interval.v1." + graceKey(peer: peer, account: account)
    }

    public static let intervals = [0, 1, 5, 15, 30, 60]

    public static func interval(peer: Int64, account: Int64) -> Int? {
        guard let value = UserDefaults.standard.object(forKey: overrideKey(peer: peer, account: account)) as? Int,
              intervals.contains(value) else { return nil }
        return value
    }

    public static func setInterval(_ minutes: Int?, peer: Int64, account: Int64) {
        if let minutes, !intervals.contains(minutes) { return }
        lock.lock()
        guard read(account).contains(peer) else { lock.unlock(); return }
        let key = overrideKey(peer: peer, account: account)
        if let minutes { UserDefaults.standard.set(minutes, forKey: key) }
        else { UserDefaults.standard.removeObject(forKey: key) }
        unlockedAt.removeValue(forKey: graceKey(peer: peer, account: account))
        lock.unlock()
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    public static func markUnlocked(peer: Int64, account: Int64) {
        lock.lock()
        unlockedAt[graceKey(peer: peer, account: account)] = Date()
        lock.unlock()
    }

    public static func needsUnlock(peer: Int64, account: Int64) -> Bool {
        guard isLocked(peer: peer, account: account) else {
            return false
        }
        let global = graceMinutes
        let grace = global > 0 ? Double(interval(peer: peer, account: account) ?? global) * 60.0 : 0
        guard grace > 0 else {
            return true
        }
        lock.lock()
        let date = unlockedAt[graceKey(peer: peer, account: account)]
        lock.unlock()
        guard let date else {
            return true
        }
        let elapsed = Date().timeIntervalSince(date)
        return elapsed < 0 || elapsed >= grace
    }
}
