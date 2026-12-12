import Foundation

/// Feeds visible chat messages into the local streak store, once per message.
/// Primitives only: the bubble component and the settings store live in different modules.
public enum SkygramStreakRecorder {
    private static let lock = NSLock()
    private static var seen: [String] = []
    private static var seenSet = Set<String>()

    public static func record(account: Int64, peer: Int64, messageId: Int32, timestamp: Int32, outgoing: Bool, isService: Bool) {
        guard SkygramStreakSettings.enabled, !isService else {
            return
        }
        let key = "\(account).\(peer).\(messageId)"
        lock.lock()
        if seenSet.contains(key) {
            lock.unlock()
            return
        }
        seenSet.insert(key)
        seen.append(key)
        if seen.count > 2000 {
            let dropped = Array(seen.prefix(500))
            seen.removeFirst(500)
            seenSet.subtract(dropped)
        }
        lock.unlock()

        SkygramStreakStore.record(account: account, peer: peer, messages: [(date: Date(timeIntervalSince1970: TimeInterval(timestamp)), outgoing: outgoing)])
    }
}
