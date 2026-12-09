import Foundation

/// How often the media cache is swept in the background.
public enum SkygramCacheCleanupInterval: Int, CaseIterable {
    case off = 0
    case daily = 1
    case weekly = 7
    case monthly = 30

    public static func title(_ interval: SkygramCacheCleanupInterval, russian: Bool) -> String {
        switch interval {
        case .off:
            return russian ? "Выключено" : "Off"
        case .daily:
            return russian ? "Каждый день" : "Every day"
        case .weekly:
            return russian ? "Раз в неделю" : "Every week"
        case .monthly:
            return russian ? "Раз в месяц" : "Every month"
        }
    }
}

/// What the sweep removes. Names match the storage categories the engine reports.
public enum SkygramCacheCleanupCategory: String, CaseIterable {
    case photos
    case videos
    case files
    case music
    case stickers
    case avatars
    case stories
    case misc

    public static func title(_ category: SkygramCacheCleanupCategory, russian: Bool) -> String {
        switch category {
        case .photos:
            return russian ? "Фото" : "Photos"
        case .videos:
            return russian ? "Видео" : "Videos"
        case .files:
            return russian ? "Файлы" : "Files"
        case .music:
            return russian ? "Музыка" : "Music"
        case .stickers:
            return russian ? "Стикеры" : "Stickers"
        case .avatars:
            return russian ? "Аватарки" : "Avatars"
        case .stories:
            return russian ? "Истории" : "Stories"
        case .misc:
            return russian ? "Прочее" : "Other"
        }
    }
}

public enum SkygramCacheCleanupSettings {
    public static let didChange = Notification.Name("Skygram.CacheCleanup.didChange")

    private static let intervalKey = "skygram.cacheCleanup.interval"
    private static let categoriesKey = "skygram.cacheCleanup.categories"
    private static let lastRunKey = "skygram.cacheCleanup.lastRun"

    private static let defaultCategories: [SkygramCacheCleanupCategory] = [.photos, .videos, .files, .music]

    public static var interval: SkygramCacheCleanupInterval {
        get {
            guard UserDefaults.standard.object(forKey: self.intervalKey) != nil else {
                return .off
            }
            return SkygramCacheCleanupInterval(rawValue: UserDefaults.standard.integer(forKey: self.intervalKey)) ?? .off
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: self.intervalKey)
            self.post()
        }
    }

    public static var categories: [SkygramCacheCleanupCategory] {
        get {
            guard let raw = UserDefaults.standard.stringArray(forKey: self.categoriesKey) else {
                return self.defaultCategories
            }
            return raw.compactMap { SkygramCacheCleanupCategory(rawValue: $0) }
        }
        set {
            UserDefaults.standard.set(newValue.map { $0.rawValue }, forKey: self.categoriesKey)
            self.post()
        }
    }

    public static func isEnabled(_ category: SkygramCacheCleanupCategory) -> Bool {
        return self.categories.contains(category)
    }

    public static func setCategory(_ category: SkygramCacheCleanupCategory, enabled: Bool) {
        var current = self.categories
        if enabled {
            if !current.contains(category) {
                current.append(category)
            }
        } else {
            current.removeAll { $0 == category }
        }
        self.categories = current
    }

    public static var lastRun: Date {
        get {
            return UserDefaults.standard.object(forKey: self.lastRunKey) as? Date ?? Date.distantPast
        }
        set {
            UserDefaults.standard.set(newValue, forKey: self.lastRunKey)
        }
    }

    public static func markRun(at date: Date = Date()) {
        self.lastRun = date
    }

    public static var isActive: Bool {
        return self.interval != .off && !self.categories.isEmpty
    }

    public static func shouldRun(now: Date = Date()) -> Bool {
        guard self.isActive else {
            return false
        }
        let elapsed = now.timeIntervalSince(self.lastRun)
        return elapsed >= Double(self.interval.rawValue) * 86400.0 - 3600.0
    }

    private static func post() {
        NotificationCenter.default.post(name: self.didChange, object: nil)
    }
}
