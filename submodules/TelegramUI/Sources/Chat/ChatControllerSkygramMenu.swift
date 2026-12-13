import ContextUI
import PeerInfoCommon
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

    var favorites: [String] {
        get { Array((UserDefaults.standard.stringArray(forKey: key + ".favorites") ?? []).prefix(6)) }
        nonmutating set { UserDefaults.standard.set(Array(newValue.prefix(6)), forKey: key + ".favorites") }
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

    var design: String? {
        get { UserDefaults.standard.string(forKey: key + ".design") }
        nonmutating set {
            UserDefaults.standard.set(newValue, forKey: key + ".design")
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

    private func chooseDialogDesign(_ prefs: SkygramDialogPreferences) {
        let data = self.presentationData
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        let sheet = ActionSheetController(presentationData: data)
        var choices: [ActionSheetItem] = [ActionSheetTextItem(title: ru ? "Цвет и форма сообщений только в этом чате" : "Message colours and shape in this chat only")]
        let styles: [DesignStyle?] = [nil, .materialExpressive, .nothing, .iMessage]
        for style in styles {
            let name = style?.title ?? (ru ? "Как в приложении" : "App default")
            choices.append(ActionSheetButtonItem(title: (prefs.design == style?.rawValue ? "✓ " : "") + name, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                prefs.design = style?.rawValue
            }))
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: choices), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })
        ])])
        self.present(sheet, in: .window(.root))
    }

    private func chooseFavoriteReactions(_ prefs: SkygramDialogPreferences) {
        let data = self.presentationData
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: ru ? "До 6 реакций в начале списка, если они доступны в чате" : "Pin up to 6 reactions when available in this chat")]
        for emoji in ["👍", "❤", "🔥", "🥰", "👏", "😁", "🤔", "🤯", "😢", "🎉", "🤩", "🙏", "👌", "😍", "🤣", "💯", "👎"] {
            let selected = prefs.favorites.contains(emoji)
            items.append(ActionSheetButtonItem(title: (selected ? "✓ " : "") + emoji, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                prefs.favorites = selected ? prefs.favorites.filter { $0 != emoji } : [emoji] + prefs.favorites
            }))
        }
        items.append(ActionSheetButtonItem(title: ru ? "Сбросить" : "Reset", color: .destructive, action: { [weak sheet] in
            sheet?.dismissAnimated()
            prefs.favorites = []
        }))
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: data.strings.Common_Cancel, action: { [weak sheet] in sheet?.dismissAnimated() })
        ])])
        self.present(sheet, in: .window(.root))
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
            ActionSheetButtonItem(title: ru ? "Стиль сообщений" : "Message style", color: .accent, action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                self?.chooseDialogDesign(prefs)
            }),
            ActionSheetButtonItem(title: (ru ? "Избранные реакции " : "Favorite reactions ") + prefs.favorites.joined(), color: .accent, action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                self?.chooseFavoriteReactions(prefs)
            }),
            ActionSheetButtonItem(title: media, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                prefs.manual = !prefs.manual
            }),
            ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })
        ])])
        self.present(sheet, in: .window(.root))
    }

    /// The chat header "…": the same actions the chat list offers, reachable without leaving the chat.
    func presentSkygramMoreMenu(sourceView: UIView, gesture: ContextGesture?) {
        guard let peerId = self.chatLocation.peerId else {
            return
        }
        let presentationData = self.presentationData
        let russian = presentationData.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        var items: [ContextMenuItem] = []
        func add(_ title: String, _ symbol: String, destructive: Bool = false, action: @escaping () -> Void) {
            items.append(.action(ContextMenuActionItem(text: title, textColor: destructive ? .destructive : .primary, icon: { theme in
                generateTintedImage(image: skygramMenuSymbol(symbol), color: destructive ? theme.contextMenu.destructiveColor : theme.contextMenu.primaryColor)
            }, action: { _, finish in
                finish(.default)
                action()
            })))
        }

        if self.skygramQuickReply != nil {
            add(russian ? "Вставить быстрый ответ" : "Insert quick reply", "text.bubble") { [weak self] in
                self?.insertSkygramReply()
            }
        }
        add(russian ? "Настроить этот чат" : "Customize this chat", "slider.horizontal.3") { [weak self] in
            self?.showSkygramDialogOptions()
        }
        add(russian ? "Информация о чате" : "Chat info", "info.circle") { [weak self] in
            guard let self else { return }
            self.navigationButtonAction(.openChatInfo(expandAvatar: false, section: nil))
        }
        add(russian ? "Поиск" : "Search", "magnifyingglass") { [weak self] in
            self?.beginMessageSearch("")
        }
        if SkygramChatFeature.wrapped.enabled, peerId.namespace == Namespaces.Peer.CloudUser,
           peerId != context.account.peerId, !peerId.isRepliesOrVerificationCodes, !peerId.isTelegramNotifications,
           let user = presentationInterfaceState.renderedPeer?.chatMainPeer as? TelegramUser, user.botInfo == nil,
           let report = SkygramChatExportHooks.report {
            add(russian ? "Итоги общения" : "Chat highlights", "chart.bar.fill") { [weak self] in
                guard let self else { return }
                self.push(report(self.context, peerId, EnginePeer(user).compactDisplayTitle))
            }
        }
        items.append(.separator)
        add(russian ? "Экспорт в изображение" : "Export to image", "photo") { [weak self] in
            guard let self else { return }
            SkygramChatExportHooks.imageExport?(self.context, peerId, { [weak self] controller in
                self?.present(controller, in: .window(.root))
            })
        }
        add(russian ? "Экспорт истории" : "Export history", "square.and.arrow.up") { [weak self] in
            guard let self else { return }
            SkygramChatExportHooks.historyExport?(self.context, peerId, nil, { [weak self] controller in
                self?.present(controller, in: .window(.root))
            })
        }
        add(russian ? "Удалить свои сообщения за период…" : "Delete my messages for a period…", "trash", destructive: true) { [weak self] in
            guard let self else { return }
            skygramDeleteOwnMessagesAlert(context: self.context, peerId: peerId, present: { [weak self] controller in
                self?.present(controller, in: .window(.root))
            })
        }
        // Always reachable, including when streaks are disabled or no streak is earned yet.
        let streakEnabled = SkygramStreakSettings.enabled
        let streakToggleTitle = russian
            ? "Серии общений: \(streakEnabled ? "вкл." : "выкл.")"
            : "Message streaks: \(streakEnabled ? "On" : "Off")"
        add(streakToggleTitle, "flame") {
            SkygramStreakSettings.enabled = !SkygramStreakSettings.enabled
        }
        let streak = SkygramStreakStore.count(account: self.context.account.id.int64, peer: peerId.toInt64())
        if streakEnabled, let user = presentationInterfaceState.renderedPeer?.chatMainPeer as? TelegramUser,
           user.botInfo == nil, peerId.namespace == Namespaces.Peer.CloudUser, peerId != context.account.peerId,
           !peerId.isRepliesOrVerificationCodes, !peerId.isTelegramNotifications {
            add(russian ? "Огоньки за неделю · \(streak)" : "Weekly streak · \(streak)", "flame.fill") { [weak self] in
                guard let self, let screen = skygramStreakScreen(context: self.context, peerId: peerId) else { return }
                self.push(screen)
            }
        }
        let source = HeaderContextReferenceContentSource(controller: self, sourceView: sourceView)
        let menu = makeContextController(presentationData: presentationData, source: .reference(source), items: .single(ContextController.Items(content: .list(items), usesClearGlass: true)), gesture: gesture)
        presentInGlobalOverlay(menu)
    }
}
