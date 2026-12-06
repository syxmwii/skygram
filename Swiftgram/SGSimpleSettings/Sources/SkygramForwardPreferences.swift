import Foundation

/// Local preferences; forwarding still uses Telegram's existing preview and restrictions.
public enum SkygramForwardPreferences {
    private static let rememberKey = "skygram.forward.remember"
    private static let namesKey = "skygram.forward.hideNames"
    private static let captionsKey = "skygram.forward.hideCaptions"

    public static var remember: Bool {
        get { UserDefaults.standard.bool(forKey: rememberKey) }
        set { UserDefaults.standard.set(newValue, forKey: rememberKey) }
    }

    public static var hideNames: Bool { return remember && UserDefaults.standard.bool(forKey: namesKey) }
    public static var hideCaptions: Bool { return remember && UserDefaults.standard.bool(forKey: captionsKey) }

    public static func save(hideNames: Bool, hideCaptions: Bool) {
        guard remember else { return }
        UserDefaults.standard.set(hideNames, forKey: namesKey)
        UserDefaults.standard.set(hideCaptions, forKey: captionsKey)
    }
}
