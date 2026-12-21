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
    private let threadId: Int64?
    private let cutoff: Int32
    private let mediaOnly: Bool
    private let completion: (Int?) -> Void
    private let disposable = MetaDisposable()
    private var pending: [EngineMessage.Id] = []
    private var deleted = 0
    private var confirmed = false
    var count: Int { self.pending.count }
    private var finished = false

    init(context: AccountContext, peerId: EnginePeer.Id, threadId: Int64?, period: Int, mediaOnly: Bool, completion: @escaping (Int?) -> Void) {
        self.context = context
        self.peerId = peerId
        self.threadId = threadId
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
            guard let result else {
                self.finish(failed: true)
                return
            }
            guard !result.messages.isEmpty else {
                self.completion(self.count)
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
                guard message.id.peerId == self.peerId, message.id.namespace == Namespaces.Message.Cloud,
                      message.author?.id == self.context.account.peerId, !message.flags.contains(.Incoming),
                      self.threadId == nil || self.threadId == message.threadId else {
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
            if let oldestId, let oldestTimestamp, oldestTimestamp >= self.cutoff {
                guard oldestId > 0, offsetId == 0 || oldestId < offsetId else {
                    self.finish(failed: true)
                    return
                }
                self.fetch(offsetId: oldestId)
            } else {
                self.completion(self.count)
            }
        }))
    }

    func cancel() {
        self.finished = true
        self.disposable.dispose()
    }

    func confirm() {
        guard !self.finished, !self.confirmed else { return }
        self.confirmed = true
        self.beginDeleting()
    }

    private func beginDeleting() {
        if self.pending.isEmpty {
            self.finish()
            return
        }
        let batch = Array(self.pending.suffix(100))
        self.pending.removeLast(batch.count)
        self.disposable.set((self.context.engine.messages.deleteMessagesInteractively(messageIds: batch, type: .forEveryone)
        |> deliverOnMainQueue).start(completed: { [weak self] in
            guard let self else {
                return
            }
            self.deleted += batch.count
            self.beginDeleting()
        }))
    }

    private func finish(failed: Bool = false) {
        guard !self.finished else {
            return
        }
        self.finished = true
        self.completion(failed ? nil : self.deleted)
    }
}

private func skygramRunOwnMessageDeletion(context: AccountContext, peerId: EnginePeer.Id, threadId: Int64?, period: Int, mediaOnly: Bool, present: @escaping (ViewController) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    guard SkygramOwnMessageDeletionRegistry.current == nil else { return }
    let progress = OverlayStatusController(theme: data.theme, type: .loading(cancelled: {
        SkygramOwnMessageDeletionRegistry.current?.cancel()
        SkygramOwnMessageDeletionRegistry.current = nil
    }))
    present(progress)
    var deleting: OverlayStatusController?
    let deleter = SkygramOwnMessageDeleter(context: context, peerId: peerId, threadId: threadId, period: period, mediaOnly: mediaOnly) { count in
        guard let job = SkygramOwnMessageDeletionRegistry.current else { return }
        SkygramOwnMessageDeletionRegistry.current = nil
        if let deleting {
            deleting.dismiss()
        } else {
            progress.dismiss()
        }
        guard let count, count > 0 else {
            let error = count == nil ? (russian ? "Не удалось загрузить историю. Ничего не удалено." : "Could not load history. Nothing was deleted.") : (russian ? "Подходящих сообщений нет" : "No matching messages")
            present(textAlertController(context: context, title: nil, text: error, actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]))
            return
        }
        if deleting != nil {
            let text = russian ? "Отправлено на удаление: \(count)" : "Submitted for deletion: \(count)"
            present(UndoOverlayController(presentationData: data, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in false }))
            return
        }
        let scope = threadId == nil ? (russian ? "в этом чате" : "in this chat") : (russian ? "в этой теме" : "in this topic")
        let text = russian ? "Удалить ваши сообщения \(scope) (\(count)) для всех, где это разрешено? Действие нельзя отменить." : "Delete your messages \(scope) (\(count)) for everyone where permitted? This cannot be undone."
        present(textAlertController(context: context, title: data.strings.Common_Delete, text: text, actions: [
            TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: { job.cancel() }),
            TextAlertAction(type: .destructiveAction, title: data.strings.Common_Delete, action: {
                guard SkygramOwnMessageDeletionRegistry.current == nil else { return }
                let status = OverlayStatusController(theme: data.theme, type: .loading(cancelled: nil))
                deleting = status
                present(status)
                SkygramOwnMessageDeletionRegistry.current = job
                job.confirm()
            })
        ]))
    }
    SkygramOwnMessageDeletionRegistry.current = deleter
    deleter.start()
}

func skygramDeleteOwnMessagesAlert(context: AccountContext, peerId: EnginePeer.Id, threadId: Int64?, present: @escaping (ViewController) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    var actions: [TextAlertAction] = []
    let periods: [(String, Int)] = [
        (russian ? "За последние 24 часа" : "Last 24 hours", 86400),
        (russian ? "За последние 7 дней" : "Last 7 days", 7 * 86400),
        (russian ? "За последний месяц" : "Last month", 30 * 86400),
        (russian ? "За всё время" : "All time", 0)
    ]
    for (title, period) in periods {
        actions.append(TextAlertAction(type: .genericAction, title: title, action: {
            skygramRunOwnMessageDeletion(context: context, peerId: peerId, threadId: threadId, period: period, mediaOnly: false, present: present)
        }))
    }
    actions.append(TextAlertAction(type: .genericAction, title: russian ? "Только медиа за всё время" : "Media only, all time", action: {
        skygramRunOwnMessageDeletion(context: context, peerId: peerId, threadId: threadId, period: 0, mediaOnly: true, present: present)
    }))
    actions.append(TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}))
    let text = threadId == nil
        ? (russian ? "Выберите период для этого чата. Перед удалением покажем количество сообщений." : "Choose a period for this chat. Review the count before deleting.")
        : (russian ? "Поиск только в этой теме. Перед удалением покажем количество сообщений." : "Only this topic will be searched. Review the count before deleting.")
    present(textAlertController(context: context, title: russian ? "Удалить свои сообщения" : "Delete my messages", text: text, actions: actions, actionLayout: .vertical))
}
