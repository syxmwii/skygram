import Foundation

public enum SkygramMusicPreferences {
    public static var showTab: Bool {
        get { UserDefaults.standard.object(forKey: "nortgram.music.tab") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "nortgram.music.tab")
            AyuGramTabBarLayout.notifyChanged()
            NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
        }
    }

    public static func uploadsLikes(account: Int64) -> Bool {
        UserDefaults.standard.object(forKey: "skygram.vmusic.automaticTelegramUpload.\(account)") as? Bool ?? true
    }

    public static func setUploadsLikes(_ value: Bool, account: Int64) {
        UserDefaults.standard.set(value, forKey: "skygram.vmusic.automaticTelegramUpload.\(account)")
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    }
}
