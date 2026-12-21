import Foundation
import SGSimpleSettings
import Postbox
internal import TelegramApi
import SwiftSignalKit

public enum SavedStickerResult {
    case generic
    case limitExceeded(Int32, Int32)
}

func _internal_toggleStickerSaved(postbox: Postbox, network: Network, accountPeerId: PeerId, file: TelegramMediaFile, saved: Bool) -> Signal<SavedStickerResult, AddSavedStickerError> {
    if saved {
        return _internal_saveStickerWithResult(postbox: postbox, network: network, accountPeerId: accountPeerId, file: file)
        |> map { $0.result }
    } else {
        return removeSavedSticker(postbox: postbox, mediaId: file.fileId)
        |> map { _ -> SavedStickerResult in
            return .generic
        }
        |> castError(AddSavedStickerError.self)
    }
}

public struct SavedStickerUpdateResult {
    public let result: SavedStickerResult
    public let locallyApplied: Bool
}

func _internal_saveStickerWithResult(postbox: Postbox, network: Network, accountPeerId: PeerId, file: TelegramMediaFile) -> Signal<SavedStickerUpdateResult, AddSavedStickerError> {
    return postbox.transaction { transaction -> Signal<SavedStickerUpdateResult, AddSavedStickerError> in
        let isPremium = transaction.getPeer(accountPeerId)?.isPremium ?? false
        let items = transaction.getOrderedListItems(collectionId: Namespaces.OrderedItemList.CloudSavedStickers)

        let appConfiguration = transaction.getPreferencesEntry(key: PreferencesKeys.appConfiguration)?.get(AppConfiguration.self) ?? .defaultValue
        let limitsConfiguration = UserLimitsConfiguration(appConfiguration: appConfiguration, isPremium: false)
        let premiumLimitsConfiguration = UserLimitsConfiguration(appConfiguration: appConfiguration, isPremium: true)

        let result: SavedStickerResult
        if SkygramChatFeature.unlimitedStickers.enabled {
            result = .generic
        } else if isPremium && items.count >= premiumLimitsConfiguration.maxFavedStickerCount {
            result = .limitExceeded(premiumLimitsConfiguration.maxFavedStickerCount, premiumLimitsConfiguration.maxFavedStickerCount)
        } else if !isPremium && items.count >= limitsConfiguration.maxFavedStickerCount {
            result = .limitExceeded(limitsConfiguration.maxFavedStickerCount, premiumLimitsConfiguration.maxFavedStickerCount)
        } else {
            result = .generic
        }

        return addSavedStickerWithResult(postbox: postbox, network: network, file: file, limit: Int(isPremium ? premiumLimitsConfiguration.maxFavedStickerCount : limitsConfiguration.maxFavedStickerCount))
        |> map { locallyApplied in
            return SavedStickerUpdateResult(result: result, locallyApplied: locallyApplied)
        }
    }
    |> castError(AddSavedStickerError.self)
    |> switchToLatest
}

public extension TelegramEngine {
    func nortGramQuickStickers() -> Signal<[TelegramMediaFile], NoError> {
        return self.account.postbox.transaction { transaction in
            var result: [TelegramMediaFile] = []
            for collection in [Namespaces.OrderedItemList.CloudRecentStickers, Namespaces.OrderedItemList.CloudSavedStickers] {
                for entry in transaction.getOrderedListItems(collectionId: collection).prefix(24) {
                    let file: TelegramMediaFile?
                    if collection == Namespaces.OrderedItemList.CloudRecentStickers {
                        file = entry.contents.get(RecentMediaItem.self)?.media._parse()
                    } else {
                        file = entry.contents.get(SavedStickerItem.self)?.file._parse()
                    }
                    guard let file, !file.isPremiumSticker, !result.contains(where: { $0.fileId == file.fileId }) else { continue }
                    result.append(file)
                    if result.count == 4 { return result }
                }
            }
            return result
        }
    }
}
