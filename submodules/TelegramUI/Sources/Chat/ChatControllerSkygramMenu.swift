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
import TelegramUIPreferences
import ChatPresentationInterfaceState

struct SkygramDialogPreferences {
    private let key: String
    init(account: Int64, peer: Int64?) {
        self.key = "skygram.dialog.\(account).\(peer.map { String($0) } ?? "none")"
    }

    var font: PresentationFontSize? {
        get {
            guard let raw = UserDefaults.standard.object(forKey: key + ".font") as? NSNumber else { return nil }
            return PresentationFontSize(rawValue: raw.int32Value)
        }
        nonmutating set {
            UserDefaults.standard.set(newValue?.rawValue, forKey: key + ".font")
            NotificationCenter.default.post(name: Self.changed, object: key)
        }
    }

    var manual: Bool {
        get { UserDefaults.standard.bool(forKey: key + ".manual") }
        nonmutating set {
            UserDefaults.standard.set(newValue, forKey: key + ".manual")
            NotificationCenter.default.post(name: Self.changed, object: key)
        }
    }

    func media(_ defaults: MediaAutoDownloadSettings) -> MediaAutoDownloadSettings {
        guard manual else { return defaults }
        var result = defaults
        result.wifi.enabled = false
        result.cellular.enabled = false
        result.energyUsageSettings.autoplayVideo = false
        result.energyUsageSettings.autoplayGif = false
        return result
    }

    private static let changed = Notification.Name("SkygramDialogPreferencesChanged")
    var updates: Signal<Void, NoError> {
        Signal { subscriber in
            let token = NotificationCenter.default.addObserver(forName: Self.changed, object: nil, queue: .main) { notification in
                if notification.object as? String == self.key { subscriber.putNext(()) }
            }
            subscriber.putNext(())
            return ActionDisposable { NotificationCenter.default.removeObserver(token) }
        }
    }
}

extension ChatControllerImpl {
    var skygramQuickReply: String? {
        guard let peer = self.chatLocation.peerId, SkygramSnippets.enabled,
              self.presentationInterfaceState.interfaceState.editMessage == nil else { return nil }
        return SkygramSnippets.quickReply(account: self.context.account.id.int64, peer: peer.toInt64())
    }

    func insertSkygramReply() {
        guard let reply = self.skygramQuickReply else { return }
        self.interfaceInteraction?.updateTextInputStateAndMode { input, mode in
            let text = input.inputText
            let insertion = text.length == 0 ? reply : "\n" + reply
            return (input.replacingFlatRange(NSRange(location: text.length, length: 0), with: insertion), mode)
        }
    }

    func showSkygramDialogOptions() {
        guard let peer = self.chatLocation.peerId else { return }
        let prefs = SkygramDialogPreferences(account: self.context.account.id.int64, peer: peer.toInt64())
        let data = self.presentationData
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        let sheet = ActionSheetController(presentationData: data)
        let sizes: [(PresentationFontSize?, String)] = [
            (nil, ru ? "Как в приложении" : "App default"),
            (.small, ru ? "Мелкий" : "Small"),
            (.regular, ru ? "Обычный" : "Regular"),
            (.large, ru ? "Крупный" : "Large"),
            (.extraLarge, ru ? "Очень крупный" : "Extra large")
        ]
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: ru ? "Размер сообщений в этом чате" : "Message size in this chat")]
        for (size, name) in sizes {
            items.append(ActionSheetButtonItem(title: (size == prefs.font ? "✓ " : "") + name, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                prefs.font = size
            }))
        }
        let media = prefs.manual ? (ru ? "Вернуть автозагрузку из настроек" : "Restore app media settings") : (ru ? "Загружать медиа вручную" : "Load media manually")
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: media, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                prefs.manual = !prefs.manual
            }),
            ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })
        ])])
        self.present(sheet, in: .window(.root))
    }

    /// The chat header "…": the same actions the chat list offers, reachable without leaving the chat.
    func presentSkygramMoreMenu() {
        guard let peerId = self.chatLocation.peerId else {
            return
        }
        let presentationData = self.presentationData
        let russian = presentationData.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        let sheet = ActionSheetController(presentationData: presentationData)
        var items: [ActionSheetItem] = []

        if self.skygramQuickReply != nil {
            items.append(ActionSheetButtonItem(title: russian ? "Вставить быстрый ответ" : "Insert quick reply", color: .accent, action: { [weak sheet, weak self] in
                sheet?.dismissAnimated()
                self?.insertSkygramReply()
            }))
        }
        items.append(ActionSheetButtonItem(title: russian ? "Настроить этот чат" : "Customize this chat", color: .accent, action: { [weak self, weak sheet] in
            sheet?.dismissAnimated()
            self?.showSkygramDialogOptions()
        }))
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
        let streak = SkygramStreakStore.count(account: self.context.account.id.int64, peer: peerId.toInt64())
        if streakEnabled && streak > 0 {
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
