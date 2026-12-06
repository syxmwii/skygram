import Foundation

/// Settings that opt in to glass surfaces added by Skygram.
public enum SkygramGlassSettings {
    private static let inlineButtonsKey = "skygram.glass.inlineButtons"
    private static let systemGlassKey = "skygram.glass.systemInlineButtons"
    private static let tintKey = "skygram.glass.inlineButtonsTint"
    public static let didChange = Notification.Name("Skygram.GlassSettings.didChange")

    public static var inlineButtons: Bool {
        get { UserDefaults.standard.bool(forKey: inlineButtonsKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: inlineButtonsKey)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    public static var systemInlineButtons: Bool {
        get { UserDefaults.standard.bool(forKey: systemGlassKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: systemGlassKey)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    public static var inlineButtonsTint: Bool {
        get { UserDefaults.standard.bool(forKey: tintKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: tintKey)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

}
