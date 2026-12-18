import Foundation
import AccountContext
import Display
import PresentationDataUtils
import TelegramPresentationData
import SwiftSignalKit
import TelegramCore
import TextFormat

extension ChatControllerImpl {
    func confirmBotAction(_ action: NortGramBotAction, cancel: @escaping () -> Void = {}, proceed: @escaping () -> Void) {
        let location = self.chatLocation
        let alert = action.alert(context: self.context, updatedPresentationData: self.updatedPresentationData, cancel: cancel, proceed: { [weak self] in
            guard let self, self.chatLocation == location else { return }
            proceed()
        })
        if let alert { self.present(alert, in: .window(.root)) }
    }
}

extension ResolvedUrl {
    var nortGramOpensBot: Bool {
        switch self {
        case let .peer(peer, navigation):
            switch navigation {
            case .withBotStartPayload, .withAttachBot, .withBotApp:
                return true
            default:
                return (peer as? TelegramUser)?.botInfo != nil
            }
        case .botStart, .groupBotStart, .botInvite, .startAttach, .gameStart:
            return true
        default:
            return false
        }
    }
}

// Use Telegram's UTF-16 entity ranges. A username in a code example or a URL
// is not a request to a guest bot.
struct NortGramBotMentions {
    var names = Set<String>()
    var ids = Set<EnginePeer.Id>()

    func matchesKnownBot(in results: some Sequence<ChatPresentationInputQueryResult>, selected: [EnginePeer]) -> Bool {
        func matches(_ peer: EnginePeer) -> Bool {
            guard case let .user(user) = peer, user.botInfo != nil else { return false }
            if self.ids.contains(peer.id) { return true }
            guard let name = peer.addressName else { return false }
            return self.names.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
        }
        if selected.contains(where: matches) { return true }
        for result in results {
            switch result {
            case let .contextRequestResult(peer?, _):
                if matches(peer) { return true }
            case let .mentions(peers):
                if peers.contains(where: matches) { return true }
            default:
                break
            }
        }
        return false
    }

    init(input: NSAttributedString) {
        let text = input.string
        let protected = generateChatInputTextEntities(input).filter { entity in
            switch entity.type {
            case .Code, .Pre, .TextUrl, .TextMention: return true
            default: return false
            }
        }
        self.init(text: text, entities: generateTextEntities(text, enabledTypes: [.mention, .command, .allUrl], currentEntities: protected))
    }

    init(text: String, entities: [MessageTextEntity]) {
        let string = text as NSString
        for entity in entities {
            switch entity.type {
            case let .TextMention(peerId):
                self.ids.insert(peerId)
            case .Mention, .BotCommand:
                guard entity.range.lowerBound >= 0, entity.range.upperBound <= string.length else { continue }
                let token = string.substring(with: NSRange(entity.range))
                if let separator = token.firstIndex(of: "@") {
                    let name = token[token.index(after: separator)...]
                    if !name.isEmpty {
                        self.names.insert(String(name))
                    }
                }
            default:
                break
            }
        }
    }
}

extension NSAttributedString {
    var containsNortGramPeerMention: Bool {
        var found = false
        self.enumerateAttribute(ChatTextInputAttributes.textMention, in: NSRange(location: 0, length: self.length)) { value, _, stop in
            if value != nil {
                found = true
                stop.pointee = true
            }
        }
        return found
    }
}
