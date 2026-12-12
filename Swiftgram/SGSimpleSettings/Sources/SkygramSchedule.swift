import Foundation

/// Local wall-clock hours. An enabled schedule never changes per-component overrides.
public struct SkygramSchedule: Equatable, Codable {
    public static let changed = Notification.Name("Skygram.ScheduleChanged")
    private static let key = "skygram.schedule.v1"
    public var enabled = false
    public var dayHour = 8
    public var nightHour = 21
    public var day = DesignStyle.classic.rawValue
    public var night = DesignStyle.nothing.rawValue

    public static var current: Self {
        get {
            guard let data = UserDefaults.standard.data(forKey: key),
                  let value = try? JSONDecoder().decode(Self.self, from: data), value.valid else { return Self() }
            return value
        }
        set {
            guard newValue.valid, let data = try? JSONEncoder().encode(newValue) else { return }
            UserDefaults.standard.set(data, forKey: key)
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }

    public var valid: Bool {
        (0..<24).contains(dayHour) && (0..<24).contains(nightHour) && dayHour != nightHour &&
        DesignStyle(rawValue: day) != nil && DesignStyle(rawValue: night) != nil
    }

    public func style(at date: Date, calendar: Calendar = .current) -> DesignStyle? {
        guard enabled, valid else { return nil }
        let hour = calendar.component(.hour, from: date)
        let daytime = dayHour < nightHour ? (hour >= dayHour && hour < nightHour) : (hour >= dayHour || hour < nightHour)
        return DesignStyle(rawValue: daytime ? day : night)
    }

    public func nextChange(after date: Date, calendar: Calendar = .current) -> Date? {
        guard enabled, valid else { return nil }
        return [dayHour, nightHour].compactMap { hour in
            calendar.nextDate(after: date, matching: DateComponents(hour: hour, minute: 0, second: 0), matchingPolicy: .nextTime)
        }.min()
    }
}
