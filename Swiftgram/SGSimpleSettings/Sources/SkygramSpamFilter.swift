import Foundation

/// Local stop-word filter: an incoming message that mentions one of these words mutes its chat.
public enum SkygramSpamFilter {
    public static let didChange = Notification.Name("Skygram.SpamFilter.didChange")

    private static let enabledKey = "skygram.spam.enabled"
    private static let wordsKey = "skygram.spam.words"

    public static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: self.enabledKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: self.enabledKey)
            NotificationCenter.default.post(name: self.didChange, object: nil)
        }
    }

    public static var words: [String] {
        get { UserDefaults.standard.stringArray(forKey: self.wordsKey) ?? [] }
        set {
            UserDefaults.standard.set(newValue, forKey: self.wordsKey)
            NotificationCenter.default.post(name: self.didChange, object: nil)
        }
    }

    public static func add(_ word: String) {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else {
            return
        }
        var current = self.words
        guard !current.contains(trimmed) else {
            return
        }
        current.append(trimmed)
        self.words = current
    }

    public static func remove(_ word: String) {
        self.words = self.words.filter { $0 != word }
    }

    private static let lock = NSLock()
    private static var mutedPeers = Set<Int64>()

    /// The same chat is muted at most once per launch.
    public static func shouldMute(peerId: Int64) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        if self.mutedPeers.contains(peerId) {
            return false
        }
        self.mutedPeers.insert(peerId)
        return true
    }

    public static func matches(_ text: String) -> Bool {
        guard self.enabled else {
            return false
        }
        let words = self.words
        guard !words.isEmpty else {
            return false
        }
        let lowercased = text.lowercased()
        return words.contains { lowercased.contains($0) }
    }
}
