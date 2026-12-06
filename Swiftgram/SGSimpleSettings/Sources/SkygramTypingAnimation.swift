import Foundation

public enum SkygramTypingAnimation {
    private static let key = "skygram.typingAnimation.enabled"
    public static var enabled: Bool {
        get { return (UserDefaults.standard.object(forKey: key) as? Bool) ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}
