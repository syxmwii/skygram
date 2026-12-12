import Foundation

public enum SkygramMusicPreferences {
    public static func uploadsLikes(account: Int64) -> Bool {
        UserDefaults.standard.object(forKey: "skygram.vmusic.automaticTelegramUpload.\(account)") as? Bool ?? true
    }

    public static func setUploadsLikes(_ value: Bool, account: Int64) {
        UserDefaults.standard.set(value, forKey: "skygram.vmusic.automaticTelegramUpload.\(account)")
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    }
}
