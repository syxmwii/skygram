import Foundation

public enum SkygramChatFeature: String, CaseIterable, Codable {
    case notes, smartFolders, wrapped, unifiedChats, localPins, localFolders, titlePortrait, businessPanel, businessAttribution

    private var key: String { "skygram.features." + rawValue }

    public var enabled: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

public enum SkygramContactNotes {
    private static func key(_ account: Int64, _ peer: Int64) -> String {
        "skygram.contactNote.v1.\(account).\(peer)"
    }

    public static func note(account: Int64, peer: Int64) -> String? {
        guard SkygramChatFeature.notes.enabled else { return nil }
        return UserDefaults.standard.string(forKey: key(account, peer))
    }

    public static func save(_ text: String, account: Int64, peer: Int64) {
        guard SkygramChatFeature.notes.enabled else { return }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = key(account, peer)
        if value.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(String(value.prefix(1000)), forKey: key)
        }
    }
}

public enum SkygramSmartFolder: Int, CaseIterable {
    case unread, mentions, unanswered

    public func matches(person: Bool, unread: Bool, mention: Bool, lastFromPeer: Bool) -> Bool {
        switch self {
        case .unread: return person && unread
        case .mentions: return mention
        case .unanswered: return person && lastFromPeer
        }
    }
}
