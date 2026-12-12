import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import AccountContext
import UndoUI
import SGSimpleSettings

extension ChatControllerImpl {
    /// The chat header "…": the same actions the chat list offers, reachable without leaving the chat.
    func presentSkygramMoreMenu() {
        guard let peerId = self.chatLocation.peerId else {
            return
        }
        let presentationData = self.presentationData
        let russian = presentationData.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        let sheet = ActionSheetController(presentationData: presentationData)
        var items: [ActionSheetItem] = []

        items.append(ActionSheetButtonItem(title: russian ? "Информация о чате" : "Chat info", color: .accent, action: { [weak self] in
            guard let self else { return }
            self.navigationButtonAction(.openChatInfo(expandAvatar: false, section: nil))
        }))
        items.append(ActionSheetButtonItem(title: russian ? "Поиск" : "Search", color: .accent, action: { [weak self] in
            self?.beginMessageSearch("")
        }))
        items.append(ActionSheetButtonItem(title: russian ? "Экспорт в изображение" : "Export to image", color: .accent, action: { [weak self] in
            guard let self else { return }
            SkygramChatExportHooks.imageExport?(self.context, peerId, { [weak self] controller in
                self?.present(controller, in: .window(.root))
            })
        }))
        items.append(ActionSheetButtonItem(title: russian ? "Экспорт истории" : "Export history", color: .accent, action: { [weak self] in
            guard let self else { return }
            SkygramChatExportHooks.historyExport?(self.context, peerId, nil, { [weak self] controller in
                self?.present(controller, in: .window(.root))
            })
        }))
        items.append(ActionSheetButtonItem(title: russian ? "Удалить свои сообщения за период…" : "Delete my messages for a period…", color: .destructive, action: { [weak self] in
            guard let self else { return }
            skygramDeleteOwnMessagesAlert(context: self.context, peerId: peerId, present: { [weak self] controller in
                self?.present(controller, in: .window(.root))
            })
        }))
        // Always reachable, including when streaks are disabled or no streak is earned yet.
        let streakEnabled = SkygramStreakSettings.enabled
        let streakToggleTitle = russian
            ? "Серии общений: \(streakEnabled ? "вкл." : "выкл.")"
            : "Message streaks: \(streakEnabled ? "On" : "Off")"
        items.append(ActionSheetButtonItem(title: streakToggleTitle, color: .accent, action: { [weak sheet] in
            sheet?.dismissAnimated()
            SkygramStreakSettings.enabled = !SkygramStreakSettings.enabled
        }))
        let streak = SkygramStreakStore.count(account: self.context.account.peerId.toInt64(), peer: peerId.toInt64())
        if streak > 0 {
            items.append(ActionSheetButtonItem(title: russian ? "🔥 Серия общений: \(streak) дн." : "🔥 Message streak: \(streak) d", color: .accent, action: { [weak self] in
                guard let self else { return }
                let data = self.context.sharedContext.currentPresentationData.with { $0 }
                self.present(UndoOverlayController(presentationData: data, content: .info(title: nil, text: russian ? "Дни считаются локально: оба участника писали в чате." : "Days are counted locally: both participants wrote in the chat.", timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return true }), in: .window(.root))
            }))
        }
        items.append(ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, action: { [weak sheet] in
            sheet?.dismissAnimated()
        }))
        sheet.setItemGroups([ActionSheetItemGroup(items: items)])
        self.present(sheet, in: .window(.root))
    }
}
