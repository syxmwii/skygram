import Foundation

/// Accessed on the UI thread. The reminder covers both opening and sending through a bot.
public enum NortGramBotWarnings {
    private static var acknowledged = Set<Int64>()

    private static func key(_ account: Int64) -> String {
        return "nortgram.botWarnings.disabled.\(account)"
    }

    public static func enabled(account: Int64) -> Bool {
        return !UserDefaults.standard.bool(forKey: key(account))
    }

    public static func setEnabled(_ enabled: Bool, account: Int64) {
        acknowledged.remove(account)
        UserDefaults.standard.set(!enabled, forKey: key(account))
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    }

    public static func needsReminder(account: Int64) -> Bool {
        return !acknowledged.contains(account) && enabled(account: account)
    }

    public static func acknowledge(account: Int64) {
        acknowledged.insert(account)
    }
}
