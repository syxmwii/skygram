import Foundation

/// Seconds next to the minute in message timestamps.
public enum SkygramMessageTime {
    public static let didChange = Notification.Name("SkygramMessageTimeDidChange")

    public static var showSeconds: Bool {
        get {
            return UserDefaults.standard.object(forKey: "skygram.messageTime.showSeconds") as? Bool ?? SGSimpleSettings.shared.secondsInMessages
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "skygram.messageTime.showSeconds")
            NotificationCenter.default.post(name: SkygramMessageTime.didChange, object: nil)
        }
    }
}
