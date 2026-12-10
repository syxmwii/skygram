import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import AccountContext
import OverlayStatusController
import UndoUI

private enum SkygramOwnMessageDeletionRegistry {
    static var current: SkygramOwnMessageDeleter?
}

private final class SkygramOwnMessageDeleter {
    private let context: AccountContext
    private let peerId: EnginePeer.Id
    private let cutoff: Int32
    private let mediaOnly: Bool
    private let completion: (Int) -> Void
    private let disposable = MetaDisposable()
    private var pending: [EngineMessage.Id] = []
    private var deleted = 0
    private var finished = false

    init(context: AccountContext, peerId: EnginePeer.Id, period: Int, mediaOnly: Bool, completion: @escaping (Int) -> Void) {
        self.context = context
        self.peerId = peerId
        self.cutoff = period > 0 ? Int32(Date().timeIntervalSince1970) - Int32(period) : 0
        self.mediaOnly = mediaOnly
        self.completion = completion
    }

    func start() {
        self.fetch(offsetId: 0)
    }

    private func fetch(offsetId: Int32) {
        self.disposable.set((self.context.engine.messages.ayuExportHistoryPage(peerId: self.peerId, offsetId: offsetId)
        |> deliverOnMainQueue).start(next: { [weak self] result in
            guard let self else {
                return
            }
            guard let result, !result.messages.isEmpty else {
                self.beginDeleting()
                return
            }
            var oldestId: Int32?
            var oldestTimestamp: Int32?
            for message in result.messages {
                if let current = oldestTimestamp {
                    oldestTimestamp = min(current, message.timestamp)
                } else {
                    oldestTimestamp = message.timestamp
                }
                if oldestId == nil || message.id.id < oldestId! {
                    oldestId = message.id.id
                }
                guard message.timestamp >= self.cutoff else {
                    continue
                }
                guard !message.flags.contains(.Incoming) else {
                    continue
                }
                guard !message.media.contains(where: { $0 is TelegramMediaAction }) else {
                    continue
                }
                if self.mediaOnly && message.media.isEmpty {
                    continue
                }
                self.pending.append(message.id)
            }
            if let oldestId, let oldestTimestamp, oldestTimestamp >= self.cutoff, result.messages.count >= 100 {
                self.fetch(offsetId: oldestId)
            } else {
                self.beginDeleting()
            }
        }))
    }

    private func beginDeleting() {
        if self.pending.isEmpty {
            self.finish()
            return
        }
        let batch = Array(self.pending.prefix(100))
        self.pending.removeFirst(batch.count)
        self.disposable.set((self.context.engine.messages.deleteMessagesInteractively(messageIds: batch, type: .forEveryone)
        |> deliverOnMainQueue).start(completed: { [weak self] in
            guard let self else {
                return
            }
            self.deleted += batch.count
            self.beginDeleting()
        }))
    }

    private func finish() {
        guard !self.finished else {
            return
        }
        self.finished = true
        self.completion(self.deleted)
    }
}

private func skygramRunOwnMessageDeletion(context: AccountContext, peerId: EnginePeer.Id, period: Int, mediaOnly: Bool, present: @escaping (ViewController) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    let statusController = OverlayStatusController(theme: data.theme, type: .loading(cancelled: nil))
    present(statusController)

    let deleter = SkygramOwnMessageDeleter(context: context, peerId: peerId, period: period, mediaOnly: mediaOnly, completion: { deleted in
        SkygramOwnMessageDeletionRegistry.current = nil
        statusController.dismiss()
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let text: String
        if deleted > 0 {
            text = russian ? "Удалено сообщений: \(deleted)" : "Deleted messages: \(deleted)"
        } else {
            text = russian ? "Подходящих сообщений не нашлось" : "No matching messages found"
        }
        present(UndoOverlayController(presentationData: presentationData, content: .succeed(text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return false }))
    })
    SkygramOwnMessageDeletionRegistry.current = deleter
    deleter.start()
}

func skygramDeleteOwnMessagesAlert(context: AccountContext, peerId: EnginePeer.Id, present: @escaping (ViewController) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    var actions: [TextAlertAction] = []
    let periods: [(String, Int)] = [
        (russian ? "За сегодня" : "Today", 86400),
        (russian ? "За последние 7 дней" : "Last 7 days", 7 * 86400),
        (russian ? "За последний месяц" : "Last month", 30 * 86400),
        (russian ? "За всё время" : "All time", 0)
    ]
    for (title, period) in periods {
        actions.append(TextAlertAction(type: .genericAction, title: title, action: {
            skygramRunOwnMessageDeletion(context: context, peerId: peerId, period: period, mediaOnly: false, present: present)
        }))
    }
    actions.append(TextAlertAction(type: .genericAction, title: russian ? "Только медиа за всё время" : "Media only, all time", action: {
        skygramRunOwnMessageDeletion(context: context, peerId: peerId, period: 0, mediaOnly: true, present: present)
    }))
    actions.append(TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}))
    let text = russian
        ? "Будут удалены только ваши сообщения. В группах и каналах старше 48 часов сервер удалит их только у вас."
        : "Only your own messages are removed. In groups and channels older than 48 hours the server removes them for you only."
    present(textAlertController(context: context, title: russian ? "Удалить свои сообщения" : "Delete my messages", text: text, actions: actions, actionLayout: .vertical))
}
