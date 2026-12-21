import Foundation
import Postbox
import SGSimpleSettings
import SwiftSignalKit
internal import TelegramApi
import MtProtoKit

/// One page of a chat's history straight from the server, newest first: up to `limit` messages
/// older than `offsetId` (0 starts from the newest). `totalCount` is the server's count for the
/// whole chat. Nil when the request fails; an empty page means the start of the chat was reached.
/// Nothing is stored in the local history.
func _internal_ayuExportHistoryPage(account: Account, peerId: PeerId, offsetId: Int32, limit: Int32, reportUser: Peer? = nil) -> Signal<(messages: [Message], totalCount: Int)?, NoError> {
    let accountPeerId = account.peerId
    return account.postbox.transaction { transaction -> Peer? in
        if let reportUser, reportUser.id == peerId { return reportUser }
        return transaction.getPeer(peerId)
    }
    |> mapToSignal { peer -> Signal<(messages: [Message], totalCount: Int)?, NoError> in
        guard let peer = peer, let inputPeer = apiInputPeer(peer) else {
            return .single(nil)
        }
        return account.network.request(Api.functions.messages.getHistory(peer: inputPeer, offsetId: offsetId, offsetDate: 0, addOffset: 0, limit: limit, maxId: Int32.max - 1, minId: 0, hash: 0))
        |> map(Optional.init)
        |> `catch` { _ -> Signal<Api.messages.Messages?, NoError> in
            return .single(nil)
        }
        |> map { result -> (messages: [Message], totalCount: Int)? in
            guard let result = result else {
                return nil
            }
            let apiMessages: [Api.Message]
            let apiChats: [Api.Chat]
            let apiUsers: [Api.User]
            let totalCount: Int
            switch result {
            case let .channelMessages(channelMessagesData):
                apiMessages = channelMessagesData.messages
                apiChats = channelMessagesData.chats
                apiUsers = channelMessagesData.users
                totalCount = Int(channelMessagesData.count)
            case let .messages(messagesData):
                apiMessages = messagesData.messages
                apiChats = messagesData.chats
                apiUsers = messagesData.users
                totalCount = messagesData.messages.count
            case let .messagesSlice(messagesSliceData):
                apiMessages = messagesSliceData.messages
                apiChats = messagesSliceData.chats
                apiUsers = messagesSliceData.users
                totalCount = Int(messagesSliceData.count)
            case .messagesNotModified:
                apiMessages = []
                apiChats = []
                apiUsers = []
                totalCount = 0
            }

            var peers: [PeerId: Peer] = [:]
            peers[peer.id] = peer
            for chat in apiChats {
                if let groupOrChannel = parseTelegramGroupOrChannel(chat: chat) {
                    peers[groupOrChannel.id] = groupOrChannel
                }
            }
            for user in apiUsers {
                let telegramUser = TelegramUser(user: user)
                peers[telegramUser.id] = telegramUser
            }

            var messages: [Message] = []
            for apiMessage in apiMessages {
                if let storeMessage = StoreMessage(apiMessage: apiMessage, accountPeerId: accountPeerId, peerIsForum: peer.isForumOrMonoForum), let message = locallyRenderedMessage(message: storeMessage, peers: peers) {
                    messages.append(message)
                }
            }
            messages.sort(by: { $0.index > $1.index })
            return (messages: messages, totalCount: max(totalCount, messages.count))
        }
    }
}

public extension TelegramEngine {
    func ayuGramLocalChatMessages(peerId: EnginePeer.Id) -> Signal<[EngineMessage], NoError> {
        return self.account.postbox.transaction { transaction -> [EngineMessage] in
            var messages: [Message] = []
            transaction.withAllMessages(peerId: peerId, { message in
                messages.append(message)
                return true
            })
            messages.sort(by: { $0.index < $1.index })
            return messages.map(EngineMessage.init)
        }
    }
    func ayuGramOwnRecentTexts(chats: Int, perChat: Int) -> Signal<[String], NoError> {
        return self.account.postbox.transaction { transaction -> [String] in
            var result: [String] = []
            for rendered in transaction.getTopChatListEntries(groupId: .root, count: chats) {
                if let channel = rendered.peer as? TelegramChannel, case .broadcast = channel.info {
                    continue
                }
                if let user = rendered.peer as? TelegramUser, user.botInfo != nil {
                    continue
                }
                if rendered.peer is TelegramSecretChat || rendered.peerId.namespace == Namespaces.Peer.SecretChat || AyuGramHiddenChats.shared.phraseId(for: rendered.peerId.toInt64()) != nil {
                    continue
                }
                var found = 0
                var scanned = 0
                transaction.withAllMessages(peerId: rendered.peerId, namespace: Namespaces.Message.Cloud, reversed: true, { message in
                    scanned += 1
                    if !message.flags.contains(.Incoming) && message.forwardInfo == nil && !message.text.isEmpty && message.author?.id == self.account.peerId {
                        result.append(message.text)
                        found += 1
                    }
                    return found < perChat && scanned < perChat * 8
                })
            }
            return result
        }
    }
    func ayuGramRecentMessages(peerId: EnginePeer.Id, limit: Int) -> Signal<[EngineMessage], NoError> {
        return self.account.postbox.transaction { transaction -> [EngineMessage] in
            var messages: [Message] = []
            for namespace in [Namespaces.Message.Cloud, Namespaces.Message.Local, Namespaces.Message.SecretIncoming] {
                var count = 0
                transaction.withAllMessages(peerId: peerId, namespace: namespace, reversed: true, { message in
                    messages.append(message)
                    count += 1
                    return count < limit
                })
            }
            messages.sort(by: { $0.index < $1.index })
            return Array(messages.suffix(limit)).map(EngineMessage.init)
        }
    }
}


public extension TelegramEngine {
    /// Snapshot of the local topic only. Never fetch history to match a draft.
    func nortGramCachedMessages(location: EngineChatLocationInput, count: Int) -> Signal<[EngineMessage], NoError> {
        return self.account.postbox.aroundMessageHistoryViewForLocation(location, anchor: .upperBound, ignoreMessagesInTimestampRange: nil, ignoreMessageIds: Set(), count: min(1000, max(1, count)), trackHoles: false, ignoreRelatedChats: true, fixedCombinedReadStates: nil, topTaggedMessageIdNamespaces: Set(), tag: nil, appendMessagesFromTheSameGroup: false, namespaces: .not(Namespaces.Message.allNonRegular), orderStatistics: [])
        |> take(1)
        |> map { view, _, _ -> [EngineMessage] in
            view.entries.compactMap { entry -> EngineMessage? in
                let message = entry.message
                guard !message.flags.contains(.AyuLocallyDeleted), message.ayuHistory?.deletedAt == nil,
                      message.minAutoremoveOrClearTimeout == nil, !message.containsSecretMedia,
                      !message.attributes.contains(where: { attribute in
                          (attribute as? TextEntitiesMessageAttribute)?.entities.contains(where: { $0.type == .Spoiler }) == true
                      }) else { return nil }
                return EngineMessage(message)
            }
        }
        |> mapToSignal { [account = self.account] messages in
            return account.postbox.transaction { transaction -> [EngineMessage] in
                let authors = Set(messages.compactMap { $0.author?.id })
                let blocked = Set(authors.filter { (transaction.getPeerCachedData(peerId: $0) as? CachedUserData)?.isBlocked == true })
                return messages.filter { message in
                    guard let author = message.author else { return true }
                    return !blocked.contains(author.id)
                }
            }
        }
    }
}
