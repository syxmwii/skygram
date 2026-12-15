import Foundation
import UIKit
import AccountContext
import Display
import PresentationDataUtils
import SGSimpleSettings
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData

private func allowsProfile(_ id: EnginePeer.Id, in context: AccountContext) -> Bool {
    let account = context.account.id.int64
    let peer = id.toInt64()
    return !SkygramChatLock.isLocked(peer: peer, account: account)
        && AyuGramHiddenChats.shared.phraseId(for: peer) == nil
        && !SkygramLocalFolders.protectedPeers(account: account).contains(peer)
}

public func nortGramProfileAccountTitle(context: AccountContext, peer: EnginePeer) -> String? {
    guard NortGramMenuOption.profileAccount.visible, case let .user(user) = peer,
          user.botInfo == nil, !peer.isDeleted, peer.id != context.account.peerId,
          allowsProfile(peer.id, in: context) else { return nil }
    let ru = context.sharedContext.currentPresentationData.with { $0.strings.baseLanguageCode.hasPrefix("ru") }
    return ru ? "Открыть с другого аккаунта" : "Open with another account"
}

public func nortGramChooseProfileAccount(context: AccountContext, peer: EnginePeer, source: ViewController) {
    guard let title = nortGramProfileAccountTitle(context: context, peer: peer) else { return }
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let ru = data.strings.baseLanguageCode.hasPrefix("ru")
    let unavailable: () -> Void = { [weak source] in
        let text = ru ? "Профиль недоступен для этого аккаунта." : "This profile is unavailable for that account."
        source?.present(textAlertController(context: context, title: title, text: text, actions: [
            TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})
        ]), in: .window(.root))
    }

    let _ = (context.sharedContext.activeAccountsWithInfo |> take(1) |> deliverOnMainQueue).startStandalone(next: { [weak source] primary, accounts in
        guard let source, accounts.contains(where: { $0.account === context.account }) else { return }
        let choices = accounts.filter {
            $0.account.id != context.account.id && $0.account.testingEnvironment == context.account.testingEnvironment && !$0.peer.isDeleted
        }
        guard !choices.isEmpty else {
            let text = ru ? "Добавьте второй аккаунт Telegram в настройках." : "Add a second Telegram account in Settings."
            source.present(textAlertController(context: context, title: title, text: text, actions: [
                TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})
            ]), in: .window(.root))
            return
        }
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: title)]
        for choice in choices {
            let identifier = choice.peer.addressName.map { "@" + $0 } ?? String(choice.peer.id.toInt64())
            let label = choice.peer.compactDisplayTitle + " · " + identifier
            items.append(ActionSheetButtonItem(title: label, color: .accent, action: { [weak sheet, weak source] in
                sheet?.dismissAnimated()
                guard let source else { return }
                let _ = (context.sharedContext.activeAccountContexts |> take(1) |> deliverOnMainQueue).startStandalone(next: { [weak source] current, active, _ in
                    guard let source, current?.account.id == primary, active.contains(where: { $0.1 === context }),
                          let target = active.first(where: { $0.1.account === choice.account })?.1,
                          allowsProfile(peer.id, in: context), allowsProfile(peer.id, in: target) else {
                        unavailable()
                        return
                    }
                    // Resolve only in the chosen account. Never carry another login's access hash across.
                    let open: (EnginePeer?) -> Void = { [weak source] resolved in
                        guard let resolved, resolved.id == peer.id, !resolved.isDeleted else { unavailable(); return }
                        let _ = (context.sharedContext.activeAccountContexts |> take(1) |> deliverOnMainQueue).startStandalone(next: { [weak source] latest, sessions, _ in
                            guard latest?.account.id == primary, sessions.contains(where: { $0.1 === context }),
                                  sessions.contains(where: { $0.1 === target }) else { return }
                            Task { @MainActor [weak source] in
                                guard let source, source.isViewLoaded, source.view.window != nil,
                                      allowsProfile(peer.id, in: context), allowsProfile(peer.id, in: target) else { return }
                                target.sharedContext.pushPeerInfoController(context: target, peer: resolved, source: source, push: { [weak source] controller in
                                    guard let source, source.view.window != nil, allowsProfile(peer.id, in: target) else { return }
                                    source.push(controller)
                                })
                            }
                        })
                    }
                    if let name = peer.addressName, !name.isEmpty {
                        let _ = (target.engine.peers.resolvePeerByName(name: name, referrer: nil, ageLimit: 0)
                        |> deliverOnMainQueue).startStandalone(next: { result in
                            if case let .result(user) = result { open(user) }
                        })
                    } else {
                        let _ = (target.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peer.id))
                        |> deliverOnMainQueue).startStandalone(next: open)
                    }
                })
            }))
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })
        ])])
        source.present(sheet, in: .window(.root))
    })
}
