import Foundation
import TelegramCore
import SGSimpleSettings

/// Feeds visible chat messages into the local streak store, once per message.
enum SkygramStreakRecorder {
    private static let lock = NSLock()
    private static var seen: [String] = []
    private static var seenSet = Set<String>()

    static func record(message: Message, accountPeerId: EnginePeer.Id) {
        guard !message.media.contains(where: { $0 is TelegramMediaAction }) else {
            return
        }
        let key = "\(accountPeerId.toInt64()).\(message.id.peerId.toInt64()).\(message.id.id)"
        lock.lock()
        if seenSet.contains(key) {
            lock.unlock()
            return
        }
        seenSet.insert(key)
        seen.append(key)
        if seen.count > 2000 {
            let dropped = seen.removeFirst(500)
            seenSet.subtract(dropped)
        }
        lock.unlock()

        let outgoing = !message.flags.contains(.Incoming)
        SkygramStreakStore.record(account: accountPeerId.toInt64(), peer: message.id.peerId.toInt64(), messages: [(date: Date(timeIntervalSince1970: TimeInterval(message.timestamp)), outgoing: outgoing)])
    }
}
