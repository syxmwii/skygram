import Foundation

public enum SkygramStreakSettings {
    private static let enabledKey = "skygram.streak.enabled"

    /// Keep existing installations enabled until the user explicitly opts out.
    public static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }
}

/// Local calendar days on which each participant sent at least one message.
public struct SkygramStreak: Codable, Equatable {
    private var days: [String: UInt8] = [:]

    public init() {}

    private static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.era, .year, .month, .day], from: date)
        return "\(components.era ?? 1)-\(components.year ?? 0)-\(components.month ?? 0)-\(components.day ?? 0)"
    }

    public mutating func record(date: Date, outgoing: Bool, calendar: Calendar = .current) {
        let key = Self.dayKey(date, calendar: calendar)
        days[key, default: 0] |= outgoing ? 1 : 2
    }

    /// Oldest first. The low bit means outgoing, the second bit means incoming.
    public func week(now: Date = Date(), calendar: Calendar = .current) -> [(date: Date, state: UInt8)] {
        let today = calendar.startOfDay(for: now)
        return (-6...0).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            return (date, days[Self.dayKey(date, calendar: calendar)] ?? 0)
        }
    }

    /// The first flame is earned after three consecutive days with both participants.
    /// A partially completed current day does not break yesterday's streak.
    public func count(now: Date = Date(), calendar: Calendar = .current) -> Int {
        var date = calendar.startOfDay(for: now)
        if days[Self.dayKey(date, calendar: calendar)] != 3 {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: date) else { return 0 }
            date = yesterday
        }
        var completed = 0
        while days[Self.dayKey(date, calendar: calendar)] == 3 {
            completed += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: date) else { break }
            date = previous
        }
        return max(0, completed - 2)
    }
}

public enum SkygramStreakStore {
    private static let lock = NSLock()
    private static var counts: [String: (day: Date, count: Int)] = [:]

    public static func snapshot(account: Int64, peer: Int64) -> SkygramStreak {
        guard SkygramStreakSettings.enabled else { return SkygramStreak() }
        return UserDefaults.standard.data(forKey: key(account: account, peer: peer)).flatMap {
            try? JSONDecoder().decode(SkygramStreak.self, from: $0)
        } ?? SkygramStreak()
    }

    public static func suffix(account: Int64, peer: Int64) -> String {
        let value = count(account: account, peer: peer)
        return value > 0 ? " 🔥" + String(value) : ""
    }

    private static func key(account: Int64, peer: Int64) -> String {
        return "skygram.streak.v1.\(account).\(peer)"
    }

    public static func record(account: Int64, peer: Int64, messages: [(date: Date, outgoing: Bool)]) {
        guard SkygramStreakSettings.enabled, !messages.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        let defaults = UserDefaults.standard
        let key = self.key(account: account, peer: peer)
        let previous = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(SkygramStreak.self, from: $0) } ?? SkygramStreak()
        var current = previous
        for message in messages { current.record(date: message.date, outgoing: message.outgoing) }
        if current != previous, let data = try? JSONEncoder().encode(current) {
            defaults.set(data, forKey: key)
            counts.removeValue(forKey: key)
        }
    }

    public static func count(account: Int64, peer: Int64) -> Int {
        guard SkygramStreakSettings.enabled else { return 0 }
        lock.lock()
        defer { lock.unlock() }
        let id = key(account: account, peer: peer)
        let now = Date()
        let today = Calendar.current.startOfDay(for: now)
        if let cached = counts[id], cached.day == today { return cached.count }
        let count = UserDefaults.standard.data(forKey: id).flatMap {
            try? JSONDecoder().decode(SkygramStreak.self, from: $0)
        }?.count(now: now) ?? 0
        if counts.count >= 1000 { counts.removeAll(keepingCapacity: true) }
        counts[id] = (today, count)
        return count
    }
}
