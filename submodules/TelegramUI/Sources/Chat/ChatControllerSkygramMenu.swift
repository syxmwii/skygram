import ActionSheetPeerItem
import ContextUI
import PeerInfoCommon
import Foundation
import PhoneNumberFormat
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
import ChatInterfaceState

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
        let choices = SkygramSettingsProfiles.reactionChoices
        var selected = prefs.favorites.filter { choices.contains($0) }
        func summary() -> ActionSheetTextItem {
            let help = selected.count == 6
                ? (ru ? "Чтобы выбрать другую реакцию, снимите одну отметку." : "Deselect a reaction to choose another.")
                : (ru ? "Отметьте до шести реакций в нужном порядке. Доступность зависит от чата." : "Select up to six in order. Availability depends on this chat.")
            return ActionSheetTextItem(title: selected.isEmpty ? help : selected.joined(separator: " ") + "\n" + help)
        }
        var items: [ActionSheetItem] = [summary()]
        for (index, emoji) in choices.enumerated() {
            items.append(ActionSheetCheckboxItem(title: emoji, label: "", value: selected.contains(emoji), style: .alignRight, action: { [weak sheet] enabled in
                guard let sheet else { return }
                if enabled {
                    guard selected.count < 6, !selected.contains(emoji) else { return }
                    selected.append(emoji)
                } else {
                    selected.removeAll { $0 == emoji }
                }
                sheet.updateItem(groupIndex: 0, itemIndex: 0) { _ in summary() }
                sheet.updateItem(groupIndex: 0, itemIndex: index + 1) { previous in
                    guard let checkbox = previous as? ActionSheetCheckboxItem else { return previous }
                    return ActionSheetCheckboxItem(title: emoji, label: "", value: enabled, style: .alignRight, action: checkbox.action)
                }
            }))
        }
        func replaceSelection(_ values: [String], in sheet: ActionSheetController?) {
            selected = values
            sheet?.updateItem(groupIndex: 0, itemIndex: 0) { _ in summary() }
            for i in choices.indices {
                sheet?.updateItem(groupIndex: 0, itemIndex: i + 1) { previous in
                    guard let checkbox = previous as? ActionSheetCheckboxItem else { return previous }
                    return ActionSheetCheckboxItem(title: checkbox.title, label: "", value: values.contains(choices[i]), style: .alignRight, action: checkbox.action)
                }
            }
        }
        let template = SkygramSettingsProfiles.reactionTemplate
        if !template.isEmpty {
            items.append(ActionSheetButtonItem(title: (ru ? "Мой набор · " : "My set · ") + template.joined(), action: { [weak sheet] in
                replaceSelection(template, in: sheet)
            }))
        }
        items.append(ActionSheetButtonItem(title: ru ? "Снять все отметки" : "Clear selection", color: .destructive, action: { [weak sheet] in
            replaceSelection([], in: sheet)
        }))
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: ru ? "Сохранить для чата и как набор" : "Save for chat and as my set", action: { [weak sheet] in
                SkygramSettingsProfiles.reactionTemplate = selected
                prefs.favorites = selected
                sheet?.dismissAnimated()
            }),
            ActionSheetButtonItem(title: ru ? "Сохранить" : "Save", action: { [weak sheet] in
                prefs.favorites = selected
                sheet?.dismissAnimated()
            }),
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
        if let user = presentationInterfaceState.renderedPeer?.peer as? TelegramUser, user.botInfo == nil, peer != context.account.peerId {
            let title = self.nortGramCooldownUntil.map { (ru ? "Пауза до " : "Cooldown until ") + DateFormatter.localizedString(from: $0, dateStyle: .none, timeStyle: .short) }
            items.append(ActionSheetButtonItem(title: title ?? (ru ? "Ночная пауза отправки" : "Night cooldown"), color: .accent, action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                self?.nortGramChooseCooldown()
            }))
        } else if peer.namespace == Namespaces.Peer.CloudGroup || self.nortGramIsGroup {
            items.append(ActionSheetButtonItem(title: ru ? "Вечеринка" : "Party mode", color: .accent, action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                self?.nortGramStartParty()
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

        if let title = self.skygramGroupPickerTitle {
            add(title, "person.2") { [weak self] in self?.chooseSkygramGroupAccount() }
        }
        if NortGramMenuOption.chatPin.visible && SkygramChatFeature.localPins.enabled && peerId != self.context.account.peerId {
            let account = self.context.account.id.int64
            let pinned = SkygramLocalPins.peers(account: account).contains(peerId.toInt64())
            add(pinned ? (russian ? "Открепить локально" : "Unpin locally") : (russian ? "Закрепить локально" : "Pin locally"), pinned ? "pin.slash" : "pin") {
                SkygramLocalPins.setPinned(!pinned, account: account, peer: peerId.toInt64())
            }
        }
        if NortGramMenuOption.chatQuick.visible && self.skygramQuickReply != nil {
            add(russian ? "Вставить быстрый ответ" : "Insert quick reply", "text.bubble") { [weak self] in
                self?.insertSkygramReply()
            }
        }
        if NortGramMenuOption.chatDesign.visible {
            add(russian ? "Настроить этот чат" : "Customize this chat", "slider.horizontal.3") { [weak self] in
                self?.showSkygramDialogOptions()
            }
        }
        let country = (self.presentationInterfaceState.renderedPeer?.chatMainPeer as? TelegramUser)?.phone.flatMap { nortGramNumberCountry($0, context: self.context) }
        let info = (russian ? "Информация о чате" : "Chat info") + (country.map { (russian ? " · номер: " : " · number: ") + $0 } ?? "")
        add(info, "info.circle") { [weak self] in
            guard let self else { return }
            self.navigationButtonAction(.openChatInfo(expandAvatar: false, section: nil))
        }
        add(russian ? "Поиск" : "Search", "magnifyingglass") { [weak self] in
            self?.beginMessageSearch("")
        }
        if NortGramMenuOption.chatReport.visible, SkygramChatFeature.wrapped.enabled, peerId.namespace == Namespaces.Peer.CloudUser,
           peerId != context.account.peerId, !peerId.isRepliesOrVerificationCodes, !peerId.isTelegramNotifications,
           let user = presentationInterfaceState.renderedPeer?.chatMainPeer as? TelegramUser, user.botInfo == nil,
           let report = SkygramChatExportHooks.report {
            add(russian ? "Итоги общения" : "Chat highlights", "chart.bar.fill") { [weak self] in
                guard let self else { return }
                self.push(report(self.context, peerId, EnginePeer(user).compactDisplayTitle))
            }
        }
        if NortGramMenuOption.chatPhoto.visible || NortGramMenuOption.chatExport.visible || NortGramMenuOption.chatDelete.visible { items.append(.separator) }
        if NortGramMenuOption.chatPhoto.visible {
            add(russian ? "Экспорт в изображение" : "Export to image", "photo") { [weak self] in
                guard let self else { return }
                self.nortGramBeginPhotoSelection()
            }
        }
        if NortGramMenuOption.chatExport.visible {
            add(russian ? "Экспорт истории" : "Export history", "square.and.arrow.up") { [weak self] in
                guard let self else { return }
                SkygramChatExportHooks.historyExport?(self.context, peerId, nil, { [weak self] controller in
                    self?.present(controller, in: .window(.root))
                })
            }
        }
        if NortGramMenuOption.chatDelete.visible {
            add(russian ? "Удалить свои сообщения за период…" : "Delete my messages for a period…", "trash", destructive: true) { [weak self] in
                guard let self else { return }
                skygramDeleteOwnMessagesAlert(context: self.context, peerId: peerId, threadId: self.chatLocation.threadId, present: { [weak self] controller in
                    self?.present(controller, in: .window(.root))
                })
            }
        }
        let streak = SkygramStreakStore.count(account: self.context.account.id.int64, peer: peerId.toInt64())
        if NortGramMenuOption.chatStreak.visible, SkygramStreakSettings.enabled, let user = presentationInterfaceState.renderedPeer?.chatMainPeer as? TelegramUser,
           user.botInfo == nil, peerId.namespace == Namespaces.Peer.CloudUser, peerId != context.account.peerId,
           !peerId.isRepliesOrVerificationCodes, !peerId.isTelegramNotifications {
            add(russian ? "Огоньки за неделю · \(streak)" : "Weekly streak · \(streak)", "flame.fill") { [weak self] in
                guard let self, let screen = skygramStreakScreen(context: self.context, peerId: peerId) else { return }
                self.push(screen)
            }
        }
        let source = HeaderContextReferenceContentSource(controller: self, sourceView: sourceView)
        let menu = makeContextController(presentationData: presentationData, source: .reference(source), items: .single(ContextController.Items(content: .list(items), usesClearGlass: false)), gesture: gesture)
        presentInGlobalOverlay(menu)
    }
}

// Telegram's sendAs list belongs to one account. A different login needs its
// own engine, message history, drafts and composer, including its own sendAs.
extension ChatControllerImpl {
    private static func groupIsAccessible(_ id: EnginePeer.Id, in context: AccountContext) -> Bool {
        let account = context.account.id.int64
        let peer = id.toInt64()
        return !SkygramChatLock.isLocked(peer: peer, account: account)
            && AyuGramHiddenChats.shared.phraseId(for: peer) == nil
            && !SkygramLocalFolders.protectedPeers(account: account).contains(peer)
    }

    private static func writableGroup(_ peer: EnginePeer) -> Bool {
        guard canSendMessagesToPeer(peer) else { return false }
        switch peer {
        case let .legacyGroup(group):
            return group.membership == .Member && group.migrationReference == nil && !group.hasBannedPermission(.banSendText)
        case let .channel(channel):
            guard case .group = channel.info else { return false }
            return !channel.isForumOrMonoForum && channel.participationStatus == .member && channel.hasBannedPermission(.banSendText) == nil
        default:
            return false
        }
    }

    func observeSkygramGroupAccounts() {
        guard case let .peer(id) = self.chatLocation,
              self.skygramGroupAccountLabel != nil || (SkygramChatFeature.groupAccounts.enabled &&
                  (id.namespace == Namespaces.Peer.CloudGroup || id.namespace == Namespaces.Peer.CloudChannel)) else { return }
        self.skygramGroupAccountsObserver.set((self.context.sharedContext.activeAccountContexts
        |> deliverOnMainQueue).start(next: { [weak self] _, accounts, _ in
            guard let self else { return }
            self.skygramHasOtherAccounts = accounts.contains {
                $0.1.account.testingEnvironment == self.context.account.testingEnvironment && $0.1.account.id != self.context.account.id
            }
            if self.skygramGroupAccountLabel != nil && !accounts.contains(where: { $0.1 === self.context }) {
                self.dismiss()
            }
        }))
    }

    var skygramGroupPickerTitle: String? {
        switch self.subject {
        case nil, .message?: break
        default: return nil
        }
        guard self.skygramHasOtherAccounts, SkygramChatFeature.groupAccounts.enabled, self.skygramCanChooseAccount,
              case let .peer(id) = self.chatLocation,
              self.presentationInterfaceState.inputTextPanelState.mediaRecordingState == nil,
              let peer = self.presentationInterfaceState.renderedPeer?.chatMainPeer,
              peer.id == id, Self.writableGroup(EnginePeer(peer)), Self.groupIsAccessible(id, in: self.context) else { return nil }
        return self.presentationData.strings.baseLanguageCode.lowercased().hasPrefix("ru") ? "Выбрать аккаунт для группы" : "Choose account for group"
    }

    private typealias GroupLogin = (context: AccountContext, user: EnginePeer)

    private func groupLogins(_ id: EnginePeer.Id) -> Signal<[GroupLogin], NoError> {
        let source = self.context
        return source.sharedContext.activeAccountContexts
        |> take(1)
        |> mapToSignal { _, accounts, _ -> Signal<[GroupLogin], NoError> in
            let candidates = accounts.filter { $0.1.account.testingEnvironment == source.account.testingEnvironment }
            guard candidates.contains(where: { $0.1 === source }) else { return .single([]) }
            return combineLatest(candidates.map { _, context, _ -> Signal<GroupLogin?, NoError> in
                return context.engine.data.get(
                    TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId),
                    TelegramEngine.EngineData.Item.Peer.Peer(id: id)
                ) |> map { user, group -> GroupLogin? in
                    guard let user, !user.isDeleted, let group, ChatControllerImpl.writableGroup(group) else { return nil }
                    return (context, user)
                }
            }) |> map { $0.compactMap { $0 } }
        }
        |> deliverOnMainQueue
        |> map { logins in logins.filter { ChatControllerImpl.groupIsAccessible(id, in: $0.context) } }
    }

    func chooseSkygramGroupAccount() {
        guard let id = self.chatLocation.peerId, self.skygramGroupPickerTitle != nil else { return }
        self.chatDisplayNode.dismissTextInput()
        self.skygramGroupAccountsRequest.set(self.groupLogins(id).start(next: { [weak self] logins in
            guard let self, self.chatLocation.peerId == id, self.skygramGroupPickerTitle != nil, logins.contains(where: { $0.context === self.context }) else { return }
            let data = self.presentationData
            let ru = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
            let sheet = ActionSheetController(presentationData: data)
            let help = logins.count > 1
                ? (ru ? "Открыть группу с другого аккаунта. У каждого аккаунта свой черновик." : "Open this group with another account. Each account keeps its own draft.")
                : (ru ? "Нет других аккаунтов с доступом к отправке сообщений в этой группе." : "No other accounts can send messages in this group.")
            var items: [ActionSheetItem] = [ActionSheetTextItem(title: help)]
            for login in logins {
                let current = login.context === self.context
                let name = login.user.compactDisplayTitle
                let suffix = login.user.addressName.map { " · @" + $0 } ?? " · " + String(login.user.id.toInt64())
                let label = name + suffix
                items.append(ActionSheetPeerItem(context: login.context, peer: login.user, title: label, isSelected: current, strings: data.strings, theme: data.theme, action: { [weak sheet, weak self] in
                    sheet?.dismissAnimated()
                    guard let self, !current, self.skygramGroupPickerTitle != nil else { return }
                    self.openSkygramGroup(id, as: login.context, label: label)
                }))
            }
            sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })
            ])])
            self.present(sheet, in: .window(.root))
        }))
    }

    private func openSkygramGroup(_ id: EnginePeer.Id, as target: AccountContext, label: String) {
        self.skygramGroupAccountsRequest.set(self.groupLogins(id).start(next: { [weak self] logins in
            guard let self, self.skygramGroupPickerTitle != nil, self.chatLocation.peerId == id,
                  let navigation = self.navigationController as? NavigationController, navigation.viewControllers.last === self else { return }
            let ru = self.presentationData.strings.baseLanguageCode.lowercased().hasPrefix("ru")
            guard logins.contains(where: { $0.context === self.context }), logins.contains(where: { $0.context === target }) else {
                self.present(UndoOverlayController(presentationData: self.presentationData, content: .info(title: nil, text: ru ? "Аккаунт или группа больше недоступны" : "Account or group no longer available", timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in true }), in: .current)
                return
            }
            if self.skygramGroupAccountLabel != nil, let previous = navigation.viewControllers.dropLast().last as? ChatControllerImpl,
               previous.context === target, previous.chatLocation.peerId == id {
                let _ = navigation.popToViewController(previous, animated: true)
                return
            }
            let chat = ChatControllerImpl(context: target, chatLocation: .peer(id: id))
            chat.skygramGroupAccountLabel = (ru ? "Аккаунт · " : "Account · ") + label
            if self.skygramGroupAccountLabel == nil {
                self.push(chat)
            } else {
                navigation.replaceController(self, with: chat, animated: true)
            }
        }))
    }
}

extension ChatControllerImpl {
    private var nortGramAllowsImageExport: Bool {
        guard let id = self.chatLocation.peerId, id.namespace != Namespaces.Peer.SecretChat,
              self.skygramCanChooseAccount, self.presentationInterfaceState.reportReason == nil,
              !self.presentationInterfaceState.copyProtectionEnabled, !self.presentationInterfaceState.myCopyProtectionEnabled,
              self.presentationInterfaceState.renderedPeer?.peer?.isCopyProtectionEnabled != true else { return false }
        return true
    }

    func nortGramBeginPhotoSelection() {
        let ru = self.presentationData.strings.baseLanguageCode.hasPrefix("ru")
        let allowed = self.nortGramAllowsImageExport
        if allowed {
            self.nortGramSelectingForExport = true
            self.chatDisplayNode.dismissTextInput()
            self.updateChatPresentationInterfaceState(animated: true, interactive: true, {
                $0.updatedInterfaceState { $0.withUpdatedSelectedMessages([]) }.updatedShowCommands(false)
            })
        }
        let text = allowed
            ? (ru ? "Выберите сообщения и нажмите на значок фото вверху." : "Select messages and tap the photo icon above.")
            : (ru ? "Экспорт этого чата недоступен." : "This chat cannot be exported.")
        self.present(UndoOverlayController(presentationData: self.presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in true }), in: .current)
    }

    @objc func nortGramExportSelection() {
        guard !self.nortGramExportRequestInFlight, self.nortGramSelectingForExport, self.nortGramAllowsImageExport, let peerId = self.chatLocation.peerId,
              let ids = self.selectedMessageIds, !ids.isEmpty else { return }
        self.nortGramExportRequestInFlight = true
        let _ = (self.context.engine.data.get(EngineDataMap(ids.map(TelegramEngine.EngineData.Item.Messages.Message.init)))
        |> deliverOnMainQueue).startStandalone(next: { [weak self] result in
            guard let self else { return }
            self.nortGramExportRequestInFlight = false
            guard self.nortGramSelectingForExport, self.nortGramAllowsImageExport, self.selectedMessageIds == ids, self.chatLocation.peerId == peerId else { return }
            let messages: [EngineMessage] = result.values.compactMap { $0 }
            guard messages.count == ids.count, messages.allSatisfy({ message in
                message.id.peerId == peerId && !message.containsSecretMedia && !message.flags.contains(.CopyProtected) && !message._asMessage().isCopyProtected()
                    && !message.media.contains(where: { $0 is TelegramMediaAction })
            }) else {
                let ru = self.presentationData.strings.baseLanguageCode.hasPrefix("ru")
                self.present(UndoOverlayController(presentationData: self.presentationData, content: .info(title: nil, text: ru ? "Снимите выделение с защищённых, служебных или недоступных сообщений." : "Deselect protected, service or unavailable messages.", timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in true }), in: .current)
                return
            }
            let started = self.chatDisplayNode.historyNode.exportChatImage(messages: messages.sorted { $0.index < $1.index }, present: { [weak self] controller in
                self?.push(controller)
            })
            if !started {
                let ru = self.presentationData.strings.baseLanguageCode.hasPrefix("ru")
                let text = ru ? "Не удалось открыть экспорт. Дождитесь загрузки чата и повторите попытку." : "Couldn't start export. Wait for the chat to load and try again."
                self.present(UndoOverlayController(presentationData: self.presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in true }), in: .current)
            }
        })
    }
}
