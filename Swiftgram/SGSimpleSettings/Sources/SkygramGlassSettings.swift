import Foundation

public enum SkygramGlassReplacement: Int, CaseIterable {
    case custom = 0
    case solid = 1
    case blur = 2
}

/// Settings that opt in to glass surfaces added by NortGram.
public enum SkygramGlassSettings {
    private static let inlineButtonsKey = "skygram.glass.inlineButtons"
    private static let systemGlassKey = "skygram.glass.systemInlineButtons"
    private static let tintKey = "skygram.glass.inlineButtonsTint"
    private static let profilePillsKey = "skygram.glass.profilePills"
    private static let giftProgressKey = "skygram.glass.giftProgress"
    private static let replacementKey = "skygram.glass.replacement"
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

    public static var profilePills: Bool {
        get { UserDefaults.standard.bool(forKey: profilePillsKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: profilePillsKey)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    public static var giftProgress: Bool {
        get { UserDefaults.standard.bool(forKey: giftProgressKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: giftProgressKey)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    public static var replacement: SkygramGlassReplacement {
        get { SkygramGlassReplacement(rawValue: UserDefaults.standard.integer(forKey: replacementKey)) ?? .custom }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: replacementKey)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

}
