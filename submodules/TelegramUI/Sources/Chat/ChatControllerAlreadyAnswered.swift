import Foundation
import AppBundle
import TelegramPresentationData
import PresentationDataUtils
import UIKit
import SwiftSignalKit
import Display
import TelegramCore
import ContextUI
import AccountContext
import ChatPresentationInterfaceState
import ChatControllerInteraction
import TemporaryCachedPeerDataManager
import AlreadyAnsweredMatcher

/// What "Already answered" keeps between drafts, in memory only: the pending search and whether the user has hidden
/// the suggestion for the current draft.
final class ChatAlreadyAnsweredContext {
    /// The draft text the pending (or last) search was started for.
    var location: ChatLocation?
    var queryText: String?
    let searchDisposable = MetaDisposable()
    /// The draft text at the moment the close button or an opened answer hid the suggestion. It stays hidden while
    /// the user keeps typing on; deleting any of that text (or sending / clearing the draft) brings it back.
    var dismissedText: String?

    var isDismissedForDraft: Bool {
        return self.dismissedText != nil
    }

    /// After a tap with several answers: the ones not viewed yet, in rank order, behind the floating button. Cleared
    /// when the draft is sent or cleared.
    var remainingAnswers: [ChatAlreadyAnsweredState.Answer] = []
    /// Answers opened for the current draft: never suggested again until the draft is sent or cleared.
    var viewedAnswerIds = Set<EngineMessage.Id>()

    deinit {
        self.searchDisposable.dispose()
    }
}

private let alreadyAnsweredDebounce: Double = 0.6
private let alreadyAnsweredMessageCount = 1000
/// Serial, so that a result is delivered before the completion that follows it.
private let alreadyAnsweredQueue = Queue(name: "org.telegram.alreadyAnswered")

extension ChatControllerImpl {
    /// Personal chats, groups and threads, only while composing a normal message.
    private func alreadyAnsweredIsAvailable(_ state: ChatPresentationInterfaceState) -> Bool {
        guard UserDefaults.standard.object(forKey: "nortgram.alreadyAnswered") as? Bool ?? true, case .standard(.default) = state.mode else {
            return false
        }
        if state.subject != nil || state.peerIsBlocked {
            return false
        }
        switch state.chatLocation {
        case .peer:
            break
        case .replyThread:
            break
        case .customChatContents:
            return false
        }
        guard let peer = state.renderedPeer?.peer else {
            return false
        }
        if let channel = peer as? TelegramChannel {
            if case .broadcast = channel.info, case .peer = state.chatLocation { return false }
        } else if let user = peer as? TelegramUser {
            guard user.botInfo == nil, user.id != self.context.account.peerId else { return false }
        } else if !(peer is TelegramGroup) {
            return false
        }
        let interfaceState = state.interfaceState
        if interfaceState.editMessage != nil || interfaceState.replyMessageSubject != nil || interfaceState.forwardMessageIds != nil || interfaceState.mediaDraftState != nil || interfaceState.postSuggestionState != nil || interfaceState.selectionState != nil {
            return false
        }
        if let urlPreview = state.urlPreview, !interfaceState.composeDisableUrlPreviews.contains(urlPreview.url) {
            return false
        }
        if state.search != nil {
            return false
        }
        return true
    }

    /// Called for every interface state update, before it is applied: hides the suggestion when it no longer
    /// applies, and starts a debounced search when the draft text changes.
    func updateAlreadyAnswered(_ state: ChatPresentationInterfaceState) -> ChatPresentationInterfaceState {
        let alreadyAnsweredContext = self.alreadyAnsweredContext
        if alreadyAnsweredContext.location != state.chatLocation {
            alreadyAnsweredContext.location = state.chatLocation
            alreadyAnsweredContext.searchDisposable.set(nil)
            alreadyAnsweredContext.queryText = nil
            alreadyAnsweredContext.dismissedText = nil
            alreadyAnsweredContext.remainingAnswers.removeAll()
            alreadyAnsweredContext.viewedAnswerIds.removeAll()
            if self.isNodeLoaded { self.updateAlreadyAnsweredButton() }
            if state.alreadyAnswered != nil { return state.updatedAlreadyAnswered(nil) }
        }
        let text = state.interfaceState.composeInputState.inputText.string
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if let dismissedText = alreadyAnsweredContext.dismissedText, trimmed.isEmpty || !text.hasPrefix(dismissedText) {
            alreadyAnsweredContext.dismissedText = nil
        }
        if trimmed.isEmpty {
            alreadyAnsweredContext.viewedAnswerIds.removeAll()
            if !alreadyAnsweredContext.remainingAnswers.isEmpty {
                alreadyAnsweredContext.remainingAnswers = []
                self.updateAlreadyAnsweredButton()
            }
        }

        guard self.alreadyAnsweredIsAvailable(state), !alreadyAnsweredContext.isDismissedForDraft, AlreadyAnsweredMatcher.draftQualifies(text) else {
            alreadyAnsweredContext.queryText = nil
            alreadyAnsweredContext.searchDisposable.set(nil)
            if state.alreadyAnswered != nil {
                return state.updatedAlreadyAnswered(nil)
            }
            return state
        }

        if alreadyAnsweredContext.queryText != text {
            let location = state.chatLocation
            alreadyAnsweredContext.queryText = text
            // The panel keeps the previous answers until the new search finishes.
            alreadyAnsweredContext.searchDisposable.set((Signal<Void, NoError>.single(Void())
            |> delay(alreadyAnsweredDebounce, queue: Queue.mainQueue())
            |> mapToSignal { [weak self] _ -> Signal<[ChatAlreadyAnsweredState.Answer], NoError> in
                guard let self else {
                    return .single([])
                }
                return self.alreadyAnsweredSearch(text: text)
            }
            |> deliverOnMainQueue).startStrict(next: { [weak self] answers in
                guard let self, self.chatLocation == location, self.alreadyAnsweredContext.queryText == text else {
                    return
                }
                let viewedAnswerIds = self.alreadyAnsweredContext.viewedAnswerIds
                let answers = answers.filter { !viewedAnswerIds.contains($0.messageId) }
                self.updateChatPresentationInterfaceState(animated: true, interactive: false, { state in
                    if answers.isEmpty || self.alreadyAnsweredContext.isDismissedForDraft || !self.alreadyAnsweredIsAvailable(state) {
                        return state.updatedAlreadyAnswered(nil)
                    }
                    return state.updatedAlreadyAnswered(ChatAlreadyAnsweredState(answers: answers))
                })
            }))
        }
        return state
    }

    private func alreadyAnsweredAdminIds() -> Signal<Set<EnginePeer.Id>, NoError> {
        guard let peerId = self.chatLocation.peerId else {
            return .single(Set())
        }
        if peerId.namespace == Namespaces.Peer.CloudChannel {
            return self.context.engine.data.get(TelegramEngine.EngineData.Item.ItemCache.Item(collectionId: cachedChannelAdminRanksEntryId(peerId: peerId).collectionId, id: CachedChannelAdminRanks.cacheKey(peerId: peerId)))
            |> map { entry -> Set<EnginePeer.Id> in
                guard let ranks = entry?.get(CachedChannelAdminRanks.self)?.ranks else {
                    return Set()
                }
                var result = Set<EnginePeer.Id>()
                for (id, rank) in ranks {
                    switch rank {
                    case .creator, .admin:
                        result.insert(id)
                    case .member:
                        break
                    }
                }
                return result
            }
        } else if peerId.namespace == Namespaces.Peer.CloudGroup {
            return self.context.engine.data.get(TelegramEngine.EngineData.Item.Peer.LegacyGroupParticipants(id: peerId))
            |> map { participants -> Set<EnginePeer.Id> in
                var result = Set<EnginePeer.Id>()
                for participant in participants.knownValue ?? [] {
                    switch participant {
                    case let .creator(id, _), let .admin(id, _, _, _):
                        result.insert(id)
                    case .member:
                        break
                    }
                }
                return result
            }
        } else {
            return .single(Set())
        }
    }

    /// Local only: the cached messages of this chat or topic, matched on a background queue.
    private func alreadyAnsweredSearch(text: String) -> Signal<[ChatAlreadyAnsweredState.Answer], NoError> {
        let chatPeer = self.presentationInterfaceState.renderedPeer?.peer.flatMap(EnginePeer.init)
        let strings = self.presentationData.strings
        return combineLatest(
            self.context.engine.nortGramCachedMessages(location: self.context.chatLocationInput(for: self.chatLocation, contextHolder: self.chatLocationContextHolder), count: alreadyAnsweredMessageCount),
            self.alreadyAnsweredAdminIds()
        )
        |> take(1)
        |> deliverOn(alreadyAnsweredQueue)
        |> map { messages, adminIds -> [ChatAlreadyAnsweredState.Answer] in
            var messagesById: [EngineMessage.Id: EngineMessage] = [:]
            var candidates: [AlreadyAnsweredCandidate<EngineMessage.Id>] = []
            for message in messages {
                messagesById[message.id] = message
                var replyToId: EngineMessage.Id?
                var reactionCount = 0
                for attribute in message.attributes {
                    if let attribute = attribute as? ReplyMessageAttribute, attribute.messageId.peerId == message.id.peerId {
                        replyToId = attribute.messageId
                    } else if let attribute = attribute as? ReactionsMessageAttribute {
                        reactionCount = attribute.reactions.reduce(0, { $0 + Int($1.count) })
                    }
                }
                let isService = message.media.contains(where: { $0 is TelegramMediaAction })
                candidates.append(AlreadyAnsweredCandidate(
                    id: message.id,
                    text: message.text,
                    timestamp: message.timestamp,
                    replyToId: replyToId,
                    isPinned: message.tags.contains(.pinned),
                    isFromAdmin: message.author.flatMap { adminIds.contains($0.id) } ?? false,
                    isService: isService,
                    isFromBlockedPeer: false,
                    reactionCount: reactionCount
                ))
            }

            let matches = AlreadyAnsweredMatcher.findAnswers(draft: text, candidates: candidates, now: Int32(Date().timeIntervalSince1970))
            return matches.compactMap { match -> ChatAlreadyAnsweredState.Answer? in
                guard let message = messagesById[match.id] else {
                    return nil
                }
                var peer = message.author
                var customName: String?
                // A pinned message posted as the group (anonymous admin) has no meaningful author.
                if message.tags.contains(.pinned), peer == nil || peer?.id == chatPeer?.id {
                    peer = chatPeer
                    customName = strings.Chat_AlreadyAnswered_Pinned
                }
                return ChatAlreadyAnsweredState.Answer(
                    messageId: message.id,
                    peer: peer,
                    customName: customName,
                    text: message.text,
                    timestamp: message.timestamp
                )
            }
        }
    }

    func handleAlreadyAnsweredAction(_ action: ChatAlreadyAnsweredAction) {
        switch action {
        case let .open(messageId):
            // The user has seen the answer: the suggestion stays hidden for this draft, which is kept.
            self.alreadyAnsweredContext.dismissedText = self.presentationInterfaceState.interfaceState.composeInputState.inputText.string
            self.alreadyAnsweredContext.searchDisposable.set(nil)
            self.alreadyAnsweredContext.viewedAnswerIds.insert(messageId)
            self.updateChatPresentationInterfaceState(animated: true, interactive: true, { $0.updatedAlreadyAnswered(nil) })
            self.chatDisplayNode.dismissInput()
            self.navigateToMessage(from: nil, to: .id(messageId, NavigateToMessageParams(timestamp: nil, quote: nil)), forceInCurrentChat: true)
        case let .openSeveral(messageIds):
            guard let firstId = messageIds.first else {
                return
            }
            self.alreadyAnsweredContext.dismissedText = self.presentationInterfaceState.interfaceState.composeInputState.inputText.string
            self.alreadyAnsweredContext.searchDisposable.set(nil)
            let answers = self.presentationInterfaceState.alreadyAnswered?.answers ?? []
            self.alreadyAnsweredContext.remainingAnswers = messageIds.dropFirst().compactMap { id in
                return answers.first(where: { $0.messageId == id })
            }
            self.alreadyAnsweredContext.viewedAnswerIds.insert(firstId)
            self.updateChatPresentationInterfaceState(animated: true, interactive: true, { $0.updatedAlreadyAnswered(nil) })
            self.chatDisplayNode.dismissInput()
            // The floating button appears as the suggestion finishes shrinking away.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: { [weak self] in
                self?.updateAlreadyAnsweredButton()
            })
            self.navigateToMessage(from: nil, to: .id(firstId, NavigateToMessageParams(timestamp: nil, quote: nil)), forceInCurrentChat: true)
        case .dismiss:
            self.alreadyAnsweredContext.dismissedText = self.presentationInterfaceState.interfaceState.composeInputState.inputText.string
            self.alreadyAnsweredContext.searchDisposable.set(nil)
            self.updateChatPresentationInterfaceState(animated: true, interactive: true, { $0.updatedAlreadyAnswered(nil) })
        }
    }

    private func updateAlreadyAnsweredButton() {
        self.chatDisplayNode.navigateButtons.alreadyAnsweredCount = Int32(self.alreadyAnsweredContext.remainingAnswers.count)
    }

    /// The user went back down instead of stepping through the rest: the floating button turns back into the
    /// suggestion, with only the answers not viewed yet.
    func alreadyAnsweredRestoreSuggestion() {
        let alreadyAnsweredContext = self.alreadyAnsweredContext
        guard !alreadyAnsweredContext.remainingAnswers.isEmpty, self.alreadyAnsweredIsAvailable(self.presentationInterfaceState) else {
            return
        }
        let answers = alreadyAnsweredContext.remainingAnswers
        alreadyAnsweredContext.remainingAnswers = []
        alreadyAnsweredContext.dismissedText = nil
        // The answers are current for this draft: no new search until the user types on.
        alreadyAnsweredContext.queryText = self.presentationInterfaceState.interfaceState.composeInputState.inputText.string
        self.updateAlreadyAnsweredButton()
        self.updateChatPresentationInterfaceState(animated: true, interactive: true, { $0.updatedAlreadyAnswered(ChatAlreadyAnsweredState(answers: answers)) })
    }

    /// The floating button: go to the next answer not viewed yet.
    func alreadyAnsweredButtonPressed() {
        guard !self.alreadyAnsweredContext.remainingAnswers.isEmpty else {
            return
        }
        let messageId = self.alreadyAnsweredContext.remainingAnswers.removeFirst().messageId
        self.alreadyAnsweredContext.viewedAnswerIds.insert(messageId)
        self.updateAlreadyAnsweredButton()
        self.navigateToMessage(from: nil, to: .id(messageId, NavigateToMessageParams(timestamp: nil, quote: nil)), forceInCurrentChat: true)
    }

    /// Long press on the floating button: "Clear", as for the mentions and reactions buttons.
    func alreadyAnsweredButtonActivated(gesture: ContextGesture) {
        var menuItems: [ContextMenuItem] = []
        menuItems.append(.action(ContextMenuActionItem(
            id: nil,
            text: self.presentationData.strings.Chat_AlreadyAnswered_Clear,
            textColor: .primary,
            textLayout: .singleLine,
            icon: { theme in
                return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Read"), color: theme.contextMenu.primaryColor)
            },
            action: { [weak self] _, f in
                f(.dismissWithoutContent)
                guard let self else {
                    return
                }
                self.alreadyAnsweredContext.remainingAnswers = []
                self.updateAlreadyAnsweredButton()
            }
        )))
        let items = ContextController.Items(content: .list(menuItems))
        let controller = makeContextController(presentationData: self.presentationData, source: .extracted(ChatMessageNavigationButtonContextExtractedContentSource(chatNode: self.chatDisplayNode, contentNode: self.chatDisplayNode.navigateButtons.alreadyAnsweredButton.containerNode)), items: .single(items), recognizer: nil, gesture: gesture)
        self.window?.presentInGlobalOverlay(controller)
    }
}
