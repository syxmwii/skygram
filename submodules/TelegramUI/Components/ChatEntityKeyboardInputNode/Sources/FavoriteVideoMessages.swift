import SGSimpleSettings
import TelegramPresentationData

public enum FavoriteVideoMessageText {
    public static func localized(_ strings: PresentationStrings, _ russian: String, _ english: String) -> String {
        return strings.primaryComponent.languageCode.hasPrefix("ru") ? russian : english
    }
}

public enum FavoriteVideoPrivacy {
    public static func excludedPeers(account: Int64) -> Set<Int64> {
        return SkygramChatLock.lockedPeers(account: account)
            .union(SkygramLocalFolders.protectedPeers(account: account))
            .union(AyuGramHiddenChats.shared.hiddenPeerIds)
    }

    public static func canShow(peer: Int64, account: Int64) -> Bool {
        return !SkygramChatLock.isLocked(peer: peer, account: account)
            && !AyuGramHiddenChats.shared.isHidden(peer)
            && !SkygramLocalFolders.protectedPeers(account: account).contains(peer)
    }
}
