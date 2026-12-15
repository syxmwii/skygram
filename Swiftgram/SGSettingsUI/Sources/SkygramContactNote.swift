import Foundation
import TelegramPresentationData
import SwiftSignalKit
import AccountContext
import TelegramCore
import Display
import PromptUI
import SGSimpleSettings

public func skygramContactNoteTitle(context: AccountContext, peer: EnginePeer) -> String? {
    guard SkygramChatFeature.notes.enabled, case let .user(user) = peer, user.botInfo == nil,
          user.id != context.account.peerId,
          !SkygramChatLock.isLocked(peer: user.id.toInt64(), account: context.account.id.int64),
          !AyuGramHiddenChats.shared.isHidden(user.id.toInt64()) else { return nil }
    let ru = context.sharedContext.currentPresentationData.with { $0.strings.baseLanguageCode.hasPrefix("ru") }
    return ru ? "Личная заметка" : "Private note"
}

public func skygramContactNote(context: AccountContext, peer: EnginePeer, present: (ViewController) -> Void, updated: @escaping () -> Void = {}) {
    guard let title = skygramContactNoteTitle(context: context, peer: peer) else { return }
    let account = context.account.id.int64
    let id = peer.id.toInt64()
    let ru = context.sharedContext.currentPresentationData.with { $0.strings.baseLanguageCode.hasPrefix("ru") }
    let info = ru ? "Только на этом устройстве. Очистите поле и сохраните, чтобы удалить заметку." : "Only on this device. Clear and save to delete."
    present(promptController(context: context, text: title, subtitle: info, value: SkygramContactNotes.note(account: account, peer: id) ?? "", placeholder: title, characterLimit: 1000, apply: { value in
        guard let value, skygramContactNoteTitle(context: context, peer: peer) != nil else { return }
        SkygramContactNotes.save(value, account: account, peer: id)
        updated()
    }))
}
