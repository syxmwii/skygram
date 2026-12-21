import Foundation
import UIKit
import SwiftSignalKit
import ContextUI
import AccountContext
import TelegramCore
import Display
import TelegramUIPreferences
import OverlayStatusController
import AlertUI
import AlertComponent
import PresentationDataUtils
import UndoUI
import PremiumUI
import TelegramPresentationData
import TelegramStringFormatting
import ChatTimerScreen
import NotificationPeerExceptionController
import SGSimpleSettings
import SGStrings
import PromptUI
import LocalAuth
import LocalAuthentication

private func skygramChatListMatch(_ query: String, _ text: String) -> Bool {
    query.split(whereSeparator: { $0.isWhitespace }).allSatisfy {
        text.range(of: String($0), options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}

func skygramShowLocalChats(context: AccountContext, host: ChatListMenuHost, peerIds: [Int64], title: String, protectedFolder: Bool = false, pins: Bool = false) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let locale = data.strings.baseLanguageCode
    let ru = locale.hasPrefix("ru")
    let account = context.account.id.int64
    // Snapshot once per refresh. Protected folders have already passed authentication.
    func visibilityFilter() -> (Int64) -> Bool {
        let protectedIds: Set<Int64> = protectedFolder ? [] : SkygramLocalFolders.protectedPeers(account: account)
        let locked = SkygramChatLock.lockedPeers(account: account)
        return { id in
            !locked.contains(id) && !protectedIds.contains(id) && !AyuGramHiddenChats.shared.isHidden(id)
        }
    }
    let ids = peerIds.filter(visibilityFilter()).map { EnginePeer.Id($0) }
    let empty = pins ? i18n("Skygram.LocalPins.Empty", locale) : (ru ? "В этой папке пока нет доступных чатов. Чтобы добавить чат, удерживайте его в списке и выберите «Локальные папки»." : "No available chats in this folder. Hold a chat in the chat list and choose Local folders to add it.")
    guard !ids.isEmpty else {
        host.present(textAlertController(context: context, title: title, text: empty, actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]), in: .window(.root))
        return
    }
    let _ = (context.engine.data.get(EngineDataMap(ids.map { TelegramEngine.EngineData.Item.Peer.Peer(id: $0) }))
    |> deliverOnMainQueue).startStandalone(next: { [weak host] peers in
        guard let host, let navigation = host.navigationController as? NavigationController else { return }
        var rows: [SkygramListRow] = []
        let allowed = visibilityFilter()
        for id in ids {
            guard let peer = peers[id] ?? nil, allowed(id.toInt64()) else { continue }
            rows.append(SkygramListRow(title: peer.debugDisplayTitle, peer: peer, open: { [weak navigation] in
                guard let navigation, visibilityFilter()(id.toInt64()) else { return }
                context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigation, context: context, chatLocation: .peer(peer)))
            }))
        }
        // Keep password-protected contents transient, off the navigation stack.
        if protectedFolder {
            let sheet = ActionSheetController(presentationData: data)
            var items: [ActionSheetItem] = [ActionSheetTextItem(title: rows.isEmpty ? empty : title)]
            for row in rows {
                items.append(ActionSheetButtonItem(title: row.title, action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    row.open()
                }))
            }
            sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, action: { [weak sheet] in sheet?.dismissAnimated() })])])
            host.present(sheet, in: .window(.root))
        } else {
            navigation.pushViewController(skygramSearchList(context: context, title: title, placeholder: ru ? "Поиск чатов" : "Search chats", rows: rows, empty: empty, noResults: ru ? "Чаты не найдены" : "No chats found", visibilityChanges: [AyuGramHiddenChats.didChangeNotification, SkygramChatLock.didChange, SkygramLocalFolders.didChange], makeVisibilityFilter: {
                let allowed = visibilityFilter()
                return { row in
                    guard let peer = row.peer else { return false }
                    return allowed(peer.id.toInt64())
                }
            }, matches: skygramChatListMatch))
        }
    })
}

private func skygramChooseLockInterval(context: AccountContext, host: ChatListMenuHost, peer: Int64) {
    let account = context.account.id.int64
    guard SkygramChatLock.isLocked(peer: peer, account: account) else { return }
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let ru = data.strings.baseLanguageCode.hasPrefix("ru")
    let sheet = ActionSheetController(presentationData: data)
    let selected = SkygramChatLock.interval(peer: peer, account: account)
    let note = ru ? "Когда снова запрашивать код при открытии чата. Если запоминание разблокировки выключено в настройках безопасности, код запрашивается каждый раз." : "When to request authentication on reopening. If Remember chat unlock is off in Security, authentication is always required."
    var items: [ActionSheetItem] = [ActionSheetTextItem(title: note)]
    let choices: [Int?] = [nil] + SkygramChatLock.intervals.map { Optional($0) }
    for minutes in choices {
        let title: String
        if let minutes {
            title = minutes == 0 ? (ru ? "При каждом открытии" : "Every time") : String(minutes) + (ru ? " мин" : " min")
        } else {
            title = ru ? "Как в приложении" : "App default"
        }
        items.append(ActionSheetButtonItem(title: (selected == minutes ? "✓ " : "") + title, color: .accent, action: { [weak sheet] in
            sheet?.dismissAnimated()
            SkygramChatLock.setInterval(minutes, peer: peer, account: account)
        }))
    }
    sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
        ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })
    ])])
    host.present(sheet, in: .window(.root))
}

private func skygramRequestLocalFolderCode(context: AccountContext, host: ChatListMenuHost, folder: SkygramLocalFolder, label: String, locale: String, onUnlocked: @escaping () -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let account = context.account.id.int64
    host.present(securePromptController(context: context, text: i18n("Skygram.LocalFolders.EnterCode", locale), subtitle: label, placeholder: i18n("Skygram.LocalFolders.CodePlaceholder", locale), characterLimit: 64, apply: { [weak host] value in
        guard let host, let value, !value.isEmpty else {
            return
        }
        if SkygramLocalFolders.verify(code: value, id: folder.id, account: account) {
            onUnlocked()
        } else {
            host.present(textAlertController(context: context, title: label, text: i18n("Skygram.LocalFolders.WrongCode", locale), actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]), in: .window(.root))
        }
    }), in: .window(.root))
}

private func skygramUnlockLocalFolder(context: AccountContext, host: ChatListMenuHost, folder: SkygramLocalFolder, label: String, locale: String, onUnlocked: @escaping () -> Void) {
    guard LocalAuth.biometricAuthentication != nil else {
        skygramRequestLocalFolderCode(context: context, host: host, folder: folder, label: label, locale: locale, onUnlocked: onUnlocked)
        return
    }
    let _ = (LocalAuth.auth(reason: i18n("Skygram.LocalFolders.FaceIDReason", locale))
    |> deliverOnMainQueue).startStandalone(next: { success, _ in
        if success {
            onUnlocked()
        } else {
            skygramRequestLocalFolderCode(context: context, host: host, folder: folder, label: label, locale: locale, onUnlocked: onUnlocked)
        }
    })
}

func skygramOpenFolder(context: AccountContext, host: ChatListMenuHost, folder: SkygramLocalFolder, locale: String) {
    let account = context.account.id.int64
    let open = { [weak host] in
        guard let host, SkygramLocalFolders.folders(account: account).contains(folder) else { return }
        skygramShowLocalChats(context: context, host: host, peerIds: folder.peers, title: folder.name, protectedFolder: folder.isProtected)
    }
    if folder.isProtected {
        skygramUnlockLocalFolder(context: context, host: host, folder: folder, label: folder.name, locale: locale, onUnlocked: open)
    } else {
        open()
    }
}

public func skygramBrowseFolders(context: AccountContext) {
    guard let navigation = context.sharedContext.mainWindow?.viewController as? NavigationController,
          let host = resolveChatListNavigationTarget(navigationController: navigation)?.chatListController as? ChatListMenuHost else { return }
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let locale = data.strings.baseLanguageCode
    let ru = locale.hasPrefix("ru")
    let colors = ["🔵", "🟣", "🟢", "🟠", "🔴", "⚫️"]
    let rows = SkygramLocalFolders.folders(account: context.account.id.int64).map { folder in
        let color = colors[max(0, min(colors.count - 1, folder.color))]
        let detail = folder.isProtected ? (ru ? "Защищено паролем" : "Password protected") : ""
        return SkygramListRow(title: color + " " + folder.name, detail: detail, open: { [weak host] in
            if let host { skygramOpenFolder(context: context, host: host, folder: folder, locale: locale) }
        })
    }
    navigation.pushViewController(skygramSearchList(context: context, title: i18n("Skygram.LocalFolders.Title", locale), placeholder: ru ? "Поиск папок" : "Search folders", rows: rows, empty: ru ? "Удерживайте чат, чтобы создать папку." : "Hold a chat to create a folder.", noResults: ru ? "Папки не найдены" : "No folders found", matches: skygramChatListMatch))
}

private func skygramShowLocalFolders(context: AccountContext, host: ChatListMenuHost, peerId: EnginePeer.Id) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let locale = data.strings.baseLanguageCode
    let account = context.account.id.int64
    let colors = ["🔵", "🟣", "🟢", "🟠", "🔴", "⚫️"]
    let sheet = ActionSheetController(presentationData: data)
    var items: [ActionSheetItem] = [ActionSheetTextItem(title: i18n("Skygram.LocalFolders.Info", locale))]
    items.append(ActionSheetButtonItem(title: i18n("Skygram.LocalFolders.Create", locale), color: .accent, action: { [weak host, weak sheet] in
        sheet?.dismissAnimated()
        guard let host else { return }
        host.present(promptController(context: context, text: i18n("Skygram.LocalFolders.Name", locale), value: "", placeholder: "", characterLimit: 50, apply: { [weak host] value in
            guard let host, let value else { return }
            let protection = ActionSheetController(presentationData: data)
            protection.setItemGroups([
                ActionSheetItemGroup(items: [
                    ActionSheetTextItem(title: i18n("Skygram.LocalFolders.ProtectPrompt", locale)),
                    ActionSheetButtonItem(title: i18n("Skygram.LocalFolders.NoPassword", locale), color: .accent, action: { [weak protection] in
                        protection?.dismissAnimated()
                        let _ = SkygramLocalFolders.create(name: value, account: account, peer: peerId.toInt64())
                    }),
                    ActionSheetButtonItem(title: i18n("Skygram.LocalFolders.WithPassword", locale), color: .accent, action: { [weak protection, weak host] in
                        protection?.dismissAnimated()
                        guard let host else { return }
                        host.present(securePromptController(context: context, text: i18n("Skygram.LocalFolders.CodePrompt", locale), placeholder: i18n("Skygram.LocalFolders.CodePlaceholder", locale), characterLimit: 64, apply: { code in
                            guard let code, code.count >= 4 else { return }
                            let _ = SkygramLocalFolders.create(name: value, account: account, peer: peerId.toInt64(), code: code)
                        }), in: .window(.root))
                    })
                ]),
                ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak protection] in protection?.dismissAnimated() })])
            ])
            host.present(protection, in: .window(.root))
        }), in: .window(.root))
    }))
    for folder in SkygramLocalFolders.folders(account: account) {
        let label = (folder.isProtected ? "🔒 " : "") + colors[max(0, min(colors.count - 1, folder.color))] + " " + folder.name
        items.append(ActionSheetButtonItem(title: label, color: .accent, action: { [weak host, weak sheet] in
            sheet?.dismissAnimated()
            guard let host else { return }
            let detail = ActionSheetController(presentationData: data)
            let isMember = folder.peers.contains(peerId.toInt64())
            var options: [ActionSheetItem] = [
                ActionSheetTextItem(title: label),
                ActionSheetButtonItem(title: i18n("Skygram.LocalFolders.Open", locale), color: .accent, action: { [weak host, weak detail] in
                    detail?.dismissAnimated()
                    guard let host else { return }
                    let open: () -> Void = {
                        skygramShowLocalChats(context: context, host: host, peerIds: folder.peers, title: label, protectedFolder: folder.isProtected)
                    }
                    if folder.isProtected {
                        skygramUnlockLocalFolder(context: context, host: host, folder: folder, label: label, locale: locale, onUnlocked: open)
                    } else {
                        open()
                    }
                }),
                ActionSheetButtonItem(title: i18n(isMember ? "Skygram.LocalFolders.RemoveChat" : "Skygram.LocalFolders.AddChat", locale), color: .accent, action: { [weak detail] in
                    SkygramLocalFolders.toggle(peer: peerId.toInt64(), id: folder.id, account: account)
                    detail?.dismissAnimated()
                }),
                ActionSheetButtonItem(title: i18n("Skygram.LocalFolders.First", locale), color: .accent, action: { [weak detail] in
                    SkygramLocalFolders.moveFirst(id: folder.id, account: account)
                    detail?.dismissAnimated()
                }),
                ActionSheetButtonItem(title: i18n("Skygram.LocalFolders.Color", locale), color: .accent, action: { [weak host, weak detail] in
                    detail?.dismissAnimated()
                    guard let host else { return }
                    let picker = ActionSheetController(presentationData: data)
                    let choices: [ActionSheetItem] = colors.enumerated().map { index, color in
                        ActionSheetButtonItem(title: color, color: .accent, action: { [weak picker] in
                            SkygramLocalFolders.setColor(index, id: folder.id, account: account)
                            picker?.dismissAnimated()
                        })
                    }
                    picker.setItemGroups([ActionSheetItemGroup(items: choices), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak picker] in picker?.dismissAnimated() })])])
                    host.present(picker, in: .window(.root))
                }),
                ActionSheetButtonItem(title: i18n(folder.isProtected ? "Skygram.LocalFolders.RemovePassword" : "Skygram.LocalFolders.SetPassword", locale), color: .accent, action: { [weak host, weak detail] in
                    detail?.dismissAnimated()
                    guard let host else { return }
                    if folder.isProtected {
                        skygramRequestLocalFolderCode(context: context, host: host, folder: folder, label: label, locale: locale, onUnlocked: {
                            SkygramLocalFolders.setPassword(nil, id: folder.id, account: account)
                        })
                    } else {
                        host.present(securePromptController(context: context, text: i18n("Skygram.LocalFolders.CodePrompt", locale), placeholder: i18n("Skygram.LocalFolders.CodePlaceholder", locale), characterLimit: 64, apply: { code in
                            guard let code, code.count >= 4 else { return }
                            SkygramLocalFolders.setPassword(code, id: folder.id, account: account)
                        }), in: .window(.root))
                    }
                })
            ]
            let deleteItem = ActionSheetButtonItem(title: i18n("Skygram.LocalFolders.Delete", locale), color: .destructive, action: { [weak host, weak detail] in
                detail?.dismissAnimated()
                guard let host else { return }
                host.present(textAlertController(context: context, title: label, text: i18n("Skygram.LocalFolders.DeleteConfirm", locale), actions: [
                    TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
                    TextAlertAction(type: .destructiveAction, title: i18n("Skygram.LocalFolders.Delete", locale), action: { SkygramLocalFolders.remove(id: folder.id, account: account) })
                ]), in: .window(.root))
            })
            options.append(deleteItem)
            detail.setItemGroups([ActionSheetItemGroup(items: options), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak detail] in detail?.dismissAnimated() })])])
            host.present(detail, in: .window(.root))
        }))
    }
    sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])])
    host.present(sheet, in: .window(.root))
}

public func archiveContextMenuItems(context: AccountContext, group: EngineChatList.Group, chatListController: ChatListMenuHost?) -> Signal<[ContextMenuItem], NoError> {
    let presentationData = context.sharedContext.currentPresentationData.with({ $0 })
    let strings = presentationData.strings
    return combineLatest(
        context.engine.messages.unreadChatListPeerIds(groupId: group, filterPredicate: nil),
        context.engine.data.get(
            TelegramEngine.EngineData.Item.Configuration.ApplicationSpecificPreference(key: ApplicationSpecificPreferencesKeys.chatArchiveSettings)
        )
    )
    |> map { [weak chatListController] unreadChatListPeerIds, chatArchiveSettingsPreference -> [ContextMenuItem] in
        var items: [ContextMenuItem] = []
        
        if !unreadChatListPeerIds.isEmpty {
            items.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_MarkAllAsRead, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/MarkAsRead"), color: theme.contextMenu.primaryColor) }, action: { _, f in
                let _ = (context.engine.messages.markAllChatsAsReadInteractively(items: [(groupId: group, filterPredicate: nil)])
                |> deliverOnMainQueue).startStandalone(completed: {
                    f(.default)
                })
            })))
        }
        
        let settings = chatArchiveSettingsPreference?.get(ChatArchiveSettings.self) ?? ChatArchiveSettings.default
        let isPinned = !settings.isHiddenByDefault
        items.append(.action(ContextMenuActionItem(text: isPinned ? strings.ChatList_Context_HideArchive : strings.ChatList_Context_UnhideArchive, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: isPinned ? "Chat/Context Menu/Unpin": "Chat/Context Menu/Pin"), color: theme.contextMenu.primaryColor) }, action: { [weak chatListController] _, f in
            chatListController?.toggleArchivedFolderHiddenByDefault()
            f(.default)
        })))
        
        return items
    }
}

public enum ChatContextMenuSource {
    case chatList(filter: ChatListFilter?)
    case search(ChatListSearchContextActionSource)
}

private func chatContextMenuPeerIsMuted(peer: EnginePeer, notificationSettings: EnginePeer.NotificationSettings, globalNotificationSettings: EngineGlobalNotificationSettings) -> Bool {
    switch notificationSettings.muteState {
    case let .muted(until):
        return until >= Int32(CFAbsoluteTimeGetCurrent() + NSTimeIntervalSince1970)
    case .unmuted:
        return false
    case .default:
        switch peer {
        case .user:
            return !globalNotificationSettings.privateChats.enabled
        case .legacyGroup:
            return !globalNotificationSettings.groupChats.enabled
        case let .channel(channel):
            switch channel.info {
            case .group:
                return !globalNotificationSettings.groupChats.enabled
            case .broadcast:
                return !globalNotificationSettings.channels.enabled
            }
        case .community:
            return true
        case .secretChat:
            return false
        }
    }
}

public func chatContextMenuItems(context: AccountContext, peerId: EnginePeer.Id, promoInfo: ChatListNodeEntryPromoInfo?, source: ChatContextMenuSource, chatListController: ChatListMenuHost?, joined: Bool) -> Signal<[ContextMenuItem], NoError> {
    let presentationData = context.sharedContext.currentPresentationData.with({ $0 })
    let strings = presentationData.strings

    return combineLatest(
        context.engine.data.get(TelegramEngine.EngineData.Item.Messages.ChatListGroup(id: peerId)),
        context.engine.peers.recentlySearchedPeers() |> take(1),
        context.engine.data.get(
            TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId),
            TelegramEngine.EngineData.Item.Configuration.UserLimits(isPremium: false),
            TelegramEngine.EngineData.Item.Configuration.UserLimits(isPremium: true)
        )
    )
    |> mapToSignal { peerGroup, recentlySearchedPeers, limitsData -> Signal<[ContextMenuItem], NoError> in
        let location: TogglePeerChatPinnedLocation
        if case let .chatList(filter) = source, let chatFilter = filter {
            location = .filter(chatFilter.id)
        } else {
            if let peerGroup = peerGroup {
                location = .group(peerGroup._asGroup())
            } else {
                location = .group(.root)
            }
        }

        return combineLatest(
            context.engine.peers.updatedChatListFilters()
            |> take(1),
            context.engine.peers.getPinnedItemIds(location: location)
        )
        |> mapToSignal { filters, pinnedItemIds -> Signal<[ContextMenuItem], NoError> in
            let isPinned = pinnedItemIds.contains(.peer(peerId))
            
            let renderedPeer = context.engine.data.get(TelegramEngine.EngineData.Item.Peer.RenderedPeer(id: peerId))
            
            return renderedPeer
            |> mapToSignal { [chatListController] renderedPeer -> Signal<[ContextMenuItem], NoError> in
                guard let renderedPeer = renderedPeer else {
                    return .single([])
                }
                guard let peer = renderedPeer.chatMainPeer else {
                    return .single([])
                }
                
                return context.engine.data.get(
                    TelegramEngine.EngineData.Item.Peer.IsContact(id: peer.id),
                    TelegramEngine.EngineData.Item.Peer.NotificationSettings(id: peer.id),
                    TelegramEngine.EngineData.Item.NotificationSettings.Global(),
                    TelegramEngine.EngineData.Item.Messages.PeerReadCounters(id: peer.id)
                )
                |> map { [weak chatListController] isContact, notificationSettings, globalNotificationSettings, readCounters -> [ContextMenuItem] in
                    if promoInfo != nil {
                        return []
                    }

                    var items: [ContextMenuItem] = []

                    if case let .search(search) = source {
                        switch search {
                        case .recentPeers:
                            break
                        case .recentSearch:
                            items.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_RemoveFromRecents, textColor: .destructive, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Clear"), color: theme.contextMenu.destructiveColor) }, action: { _, f in
                                let _ = (context.engine.peers.removeRecentlySearchedPeer(peerId: peerId)
                                |> deliverOnMainQueue).startStandalone(completed: {
                                    f(.default)
                                })
                            })))
                            items.append(.separator)
                        case .search:
                            if recentlySearchedPeers.contains(where: { $0.peer.peerId == peerId }) {
                                items.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_RemoveFromRecents, textColor: .destructive, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Clear"), color: theme.contextMenu.destructiveColor) }, action: { _, f in
                                    let _ = (context.engine.peers.removeRecentlySearchedPeer(peerId: peerId)
                                    |> deliverOnMainQueue).startStandalone(completed: {
                                        f(.default)
                                    })
                                })))
                                items.append(.separator)
                            }
                        case .recentApps:
                            items.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_RemoveFromRecents, textColor: .destructive, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Clear"), color: theme.contextMenu.destructiveColor) }, action: { _, f in
                                let _ = (context.engine.peers.removeRecentlyUsedApp(peerId: peerId)
                                |> deliverOnMainQueue).startStandalone(completed: {
                                    f(.default)
                                })
                            })))
                            items.append(.separator)
                        case .popularApps:
                            break
                        }
                    }

                    if case .search(.recentApps) = source {
                    } else if case .search(.popularApps) = source {
                    } else {
                        let isSavedMessages = peerId == context.account.peerId
                        
                        if !isSavedMessages, case let .user(peer) = peer, !peer.flags.contains(.isSupport), peer.botInfo == nil && !peer.isDeleted {
                            if !isContact {
                                items.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_AddToContacts, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/AddUser"), color: theme.contextMenu.primaryColor) }, action: { _, f in
                                    context.sharedContext.openAddPersonContact(context: context, peerId: peerId, pushController: { controller in
                                        if let navigationController = chatListController?.navigationController as? NavigationController {
                                            navigationController.pushViewController(controller)
                                        }
                                    }, present: { c, a in
                                        if let chatListController = chatListController {
                                            chatListController.present(c, in: .window(.root), with: a)
                                        }
                                    })
                                    f(.default)
                                })))
                                items.append(.separator)
                            }
                        }
                        
                        let isMuted = chatContextMenuPeerIsMuted(peer: peer, notificationSettings: notificationSettings, globalNotificationSettings: globalNotificationSettings)
                        
                        var isUnread = false
                        if readCounters.isUnread {
                            isUnread = true
                        }
                        
                        var isForum = false
                        if case let .channel(channel) = peer, channel.isForumOrMonoForum {
                            isForum = true
                        }
                        let isCommunity: Bool
                        if case .community = peer {
                            isCommunity = true
                        } else {
                            isCommunity = false
                        }
                        
                        // A folder's include/exclude lists are matched against a peer's identity-overriding
                        // associated peer (ChatListFilterPredicate.includes), so a secret chat's own id can
                        // never match one: adding or removing it would write an entry that changes nothing
                        // and then report success. Pinning is unaffected, since pinnedPeerIds is matched
                        // against the raw peer id.
                        let canEditFolderMembership = peerId.namespace != Namespaces.Peer.SecretChat

                        var hasRemoveFromFolder = false
                        if canEditFolderMembership, case let .chatList(currentFilter) = source {
                            if let currentFilter = currentFilter, case let .filter(id, title, emoticon, data) = currentFilter {
                                items.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_RemoveFromFolder, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/RemoveFromFolder"), color: theme.contextMenu.primaryColor) }, action: { c, _ in
                                    let _ = (context.engine.peers.updateChatListFiltersInteractively { filters in
                                        var filters = filters
                                        for i in 0 ..< filters.count {
                                            if filters[i].id == currentFilter.id {
                                                var updatedData = data
                                                let _ = updatedData.addExcludePeer(peerId: peer.id)
                                                filters[i] = .filter(id: id, title: title, emoticon: emoticon, data: updatedData)
                                                break
                                            }
                                        }
                                        return filters
                                    }
                                    |> deliverOnMainQueue).startStandalone(completed: {
                                        c?.dismiss(completion: {
                                            chatListController?.present(UndoOverlayController(presentationData: presentationData, content: .chatRemovedFromFolder(context: context, chatTitle: peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder), folderTitle: title.rawAttributedString), elevatedLayout: false, animateInAsReplacement: true, action: { _ in
                                                return false
                                            }), in: .current)
                                        })
                                    })
                                })))
                                hasRemoveFromFolder = true
                            }
                        }
                        
                        if canEditFolderMembership && !hasRemoveFromFolder && peerGroup != nil {
                            var hasFolders = false
                            
                            for case let .filter(_, _, _, data) in filters {
                                let predicate = chatListFilterPredicate(filter: data, accountPeerId: context.account.peerId)
                                if predicate.includes(peer: peer._asPeer(), groupId: .root, isRemovedFromTotalUnreadCount: isMuted, isUnread: isUnread, isContact: isContact, messageCounterResult: false) {
                                    continue
                                }
                                
                                var data = data
                                if data.addIncludePeer(peerId: peer.id) {
                                    hasFolders = true
                                    break
                                }
                            }
                            
                            if hasFolders {
                                items.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_AddToFolder, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Folder"), color: theme.contextMenu.primaryColor) }, action: { c, _ in
                                    var updatedItems: [ContextMenuItem] = []
                                    
                                    updatedItems.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_Back, icon: { theme in
                                        return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Back"), color: theme.contextMenu.primaryColor)
                                    }, iconPosition: .left, action: { c, _ in
                                        c?.setItems(chatContextMenuItems(context: context, peerId: peerId, promoInfo: promoInfo, source: source, chatListController: chatListController, joined: joined) |> map { ContextController.Items(content: .list($0)) }, minHeight: nil, animated: true)
                                    })))
                                    updatedItems.append(.separator)
                                    
                                    for filter in filters {
                                        if case let .filter(_, title, _, data) = filter {
                                            let predicate = chatListFilterPredicate(filter: data, accountPeerId: context.account.peerId)
                                            if predicate.includes(peer: peer._asPeer(), groupId: .root, isRemovedFromTotalUnreadCount: isMuted, isUnread: isUnread, isContact: isContact, messageCounterResult: false) {
                                                continue
                                            }
                                            
                                            var data = data
                                            if !data.addIncludePeer(peerId: peer.id) {
                                                continue
                                            }
                                            
                                            let filterType = chatListFilterType(data)
                                            updatedItems.append(.action(ContextMenuActionItem(text: title.text, entities: title.entities, enableEntityAnimations: title.enableAnimations, icon: { theme in
                                                let imageName: String
                                                switch filterType {
                                                case .generic:
                                                    imageName = "Chat/Context Menu/List"
                                                case .unmuted:
                                                    imageName = "Chat/Context Menu/Unmute"
                                                case .unread:
                                                    imageName = "Chat/Context Menu/MarkAsUnread"
                                                case .channels:
                                                    imageName = "Chat/Context Menu/Channels"
                                                case .groups:
                                                    imageName = "Chat/Context Menu/Groups"
                                                case .bots:
                                                    imageName = "Chat/Context Menu/Bots"
                                                case .contacts:
                                                    imageName = "Chat/Context Menu/User"
                                                case .nonContacts:
                                                    imageName = "Chat/Context Menu/UnknownUser"
                                                }
                                                return generateTintedImage(image: UIImage(bundleImageName: imageName), color: theme.contextMenu.primaryColor)
                                            }, action: { c, f in
                                                c?.dismiss(completion: {
                                                    let isPremium = limitsData.0?.isPremium ?? false
                                                    let (_, limits, premiumLimits) = limitsData
                                                    
                                                    let limit = limits.maxFolderChatsCount
                                                    let premiumLimit = premiumLimits.maxFolderChatsCount
                                                    
                                                    let count = data.includePeers.peers.count - 1
                                                    if count >= premiumLimit {
                                                        let controller = PremiumLimitScreen(context: context, subject: .chatsPerFolder, count: Int32(count), action: {
                                                            return true
                                                        })
                                                        chatListController?.push(controller)
                                                        return
                                                    } else if count >= limit && !isPremium {
                                                        var replaceImpl: ((ViewController) -> Void)?
                                                        let controller = PremiumLimitScreen(context: context, subject: .chatsPerFolder, count: Int32(count), action: {
                                                            let controller = PremiumIntroScreen(context: context, source: .chatsPerFolder)
                                                            replaceImpl?(controller)
                                                            return true
                                                        })
                                                        replaceImpl = { [weak controller] c in
                                                            controller?.replace(with: c)
                                                        }
                                                        chatListController?.push(controller)
                                                        return
                                                    }
                                                    
                                                    let _ = (context.engine.peers.updateChatListFiltersInteractively { filters in
                                                        var filters = filters
                                                        for i in 0 ..< filters.count {
                                                            if filters[i].id == filter.id {
                                                                if case let .filter(id, title, emoticon, data) = filter {
                                                                    var updatedData = data
                                                                    let _ = updatedData.addIncludePeer(peerId: peer.id)
                                                                    filters[i] = .filter(id: id, title: title, emoticon: emoticon, data: updatedData)
                                                                }
                                                                break
                                                            }
                                                        }
                                                        return filters
                                                    }).startStandalone()
                                                    chatListController?.present(UndoOverlayController(presentationData: presentationData, content: .chatAddedToFolder(context: context, chatTitle: peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder), folderTitle: title.rawAttributedString), elevatedLayout: false, animateInAsReplacement: true, action: { _ in
                                                        return false
                                                    }), in: .current)
                                                })
                                            })))
                                        }
                                    }
                                                                        
                                    c?.setItems(.single(ContextController.Items(content: .list(updatedItems), context: context)), minHeight: nil, animated: true)
                                })))
                                items.append(.separator)
                            }
                        }
                        
                        if !isCommunity {
                            if isUnread {
                                items.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_MarkAsRead, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/MarkAsRead"), color: theme.contextMenu.primaryColor) }, action: { _, f in
                                    let _ = context.engine.messages.togglePeersUnreadMarkInteractively(peerIds: [peerId], setToValue: nil).startStandalone()
                                    f(.default)
                                })))
                            } else if !isForum {
                                var canMarkAsUnread = true
                                if peerId.namespace == Namespaces.Peer.CloudChannel && joined {
                                    canMarkAsUnread = false
                                }
                                if canMarkAsUnread {
                                    items.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_MarkAsUnread, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/MarkAsUnread"), color: theme.contextMenu.primaryColor) }, action: { _, f in
                                        let _ = context.engine.messages.togglePeersUnreadMarkInteractively(peerIds: [peerId], setToValue: nil).startStandalone()
                                        f(.default)
                                    })))
                                }
                            }
                        }
                        
                        if !isSavedMessages, case .chatList = source {
                            let ayuLocale = presentationData.strings.baseLanguageCode
                            var nortgramItems: [ContextMenuItem] = []
                            if NortGramMenuOption.listPin.visible && SkygramChatFeature.localPins.enabled {
                                let pins = SkygramLocalPins.peers(account: context.account.id.int64)
                                let localPinned = pins.contains(peerId.toInt64())
                                nortgramItems.append(.action(ContextMenuActionItem(text: i18n(localPinned ? "Skygram.LocalPins.Remove" : "Skygram.LocalPins.Add", ayuLocale), icon: { theme in generateTintedImage(image: UIImage(systemName: localPinned ? "pin.slash" : "pin"), color: theme.contextMenu.primaryColor) }, action: { _, f in
                                    SkygramLocalPins.setPinned(!localPinned, account: context.account.id.int64, peer: peerId.toInt64())
                                    f(.default)
                                })))
                            }
                            if NortGramMenuOption.listFolders.visible && SkygramChatFeature.localFolders.enabled {
                                nortgramItems.append(.action(ContextMenuActionItem(text: i18n("Skygram.LocalFolders.Title", ayuLocale), icon: { theme in generateTintedImage(image: UIImage(systemName: "folder"), color: theme.contextMenu.primaryColor) }, action: { _, f in
                                    f(.default)
                                    guard let chatListController else { return }
                                    skygramShowLocalFolders(context: context, host: chatListController, peerId: peerId)
                                })))
                            }
                            let isBot: Bool
                            if case let .user(user) = peer { isBot = user.botInfo != nil } else { isBot = false }
                            if NortGramMenuOption.listQuick.visible && !isBot && SkygramSnippets.enabled {
                            nortgramItems.append(.action(ContextMenuActionItem(text: i18n("Skygram.Snippets.QuickSetup", ayuLocale), icon: { theme in generateTintedImage(image: UIImage(systemName: "text.bubble"), color: theme.contextMenu.primaryColor) }, action: { _, f in
                                f(.default)
                                let accountId = context.account.id.int64
                                let current = SkygramSnippets.quickReply(account: accountId, peer: peerId.toInt64()) ?? ""
                                chatListController?.present(promptController(context: context, text: i18n("Skygram.Snippets.QuickSetup", ayuLocale), subtitle: i18n("Skygram.Snippets.QuickInfo", ayuLocale), value: current, placeholder: "", characterLimit: 4096, apply: { value in
                                    guard let value else { return }
                                    SkygramSnippets.setQuickReply(value, account: accountId, peer: peerId.toInt64())
                                }), in: .window(.root))
                            })))
                            }
                            if NortGramMenuOption.listStreak.visible, SkygramStreakSettings.enabled, !isBot, peerId != context.account.peerId, peerId.namespace == Namespaces.Peer.CloudUser {
                                let streak = SkygramStreakStore.count(account: context.account.id.int64, peer: peerId.toInt64())
                                if !peerId.isRepliesOrVerificationCodes && !peerId.isTelegramNotifications {
                                    nortgramItems.append(.action(ContextMenuActionItem(text: ayuLocale.hasPrefix("ru") ? "🔥 Огоньки · \(streak)" : "🔥 Streak · \(streak)", icon: { _ in nil }, action: { [weak chatListController] _, f in
                                        f(.default)
                                        guard let screen = skygramStreakScreen(context: context, peerId: peerId) else { return }
                                        chatListController?.push(screen)
                                    })))
                                }
                            }
                            let ayuIsHidden = AyuGramHiddenChats.shared.phraseId(for: peerId.toInt64()) != nil
                            var ayuWasMuted = false
                            if case .muted = notificationSettings.muteState {
                                ayuWasMuted = true
                            }
                            let ayuMuted = ayuWasMuted
                            nortgramItems.append(.action(ContextMenuActionItem(text: i18n(ayuIsHidden ? "Ayu.Hidden.Unhide" : "Ayu.Hidden.Hide", ayuLocale), icon: { theme in generateTintedImage(image: UIImage(systemName: ayuIsHidden ? "eye" : "eye.slash"), color: theme.contextMenu.primaryColor) }, action: { _, f in
                                f(.default)
                                let present: (ViewController) -> Void = { controller in
                                    chatListController?.present(controller, in: .window(.root))
                                }
                                if ayuIsHidden {
                                    ayuGramUnhideChat(context: context, peerId: peerId, present: present)
                                } else {
                                    ayuGramHideChat(context: context, peerId: peerId, wasMuted: ayuMuted, present: present)
                                }
                            })))
                            let skygramIsLocked = SkygramChatLock.isLocked(peer: peerId.toInt64(), account: context.account.id.int64)
                            if skygramIsLocked, let host = chatListController {
                                let title = ayuLocale.hasPrefix("ru") ? "Повторная блокировка" : "Relock interval"
                                nortgramItems.append(.action(ContextMenuActionItem(text: title, icon: { theme in
                                    generateTintedImage(image: UIImage(systemName: "lock.rotation"), color: theme.contextMenu.primaryColor)
                                }, action: { [weak host] _, finish in
                                    finish(.default)
                                    let auth = LAContext()
                                    auth.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: title) { success, _ in
                                        guard success else { return }
                                        DispatchQueue.main.async {
                                            guard let host else { return }
                                            skygramChooseLockInterval(context: context, host: host, peer: peerId.toInt64())
                                        }
                                    }
                                })))
                            }
                            let skygramLockTitle: String = ayuLocale.lowercased().hasPrefix("ru") ? (skygramIsLocked ? "Снять блокировку" : "Заблокировать чат") : (skygramIsLocked ? "Remove lock" : "Lock chat")
                            nortgramItems.append(.action(ContextMenuActionItem(text: skygramLockTitle, icon: { theme in generateTintedImage(image: UIImage(systemName: skygramIsLocked ? "lock.open" : "lock"), color: theme.contextMenu.primaryColor) }, action: { _, f in
                                f(.default)
                                let account = context.account.id.int64
                                guard skygramIsLocked else {
                                    SkygramChatLock.setLocked(true, peer: peerId.toInt64(), account: account)
                                    return
                                }
                                // Removing the lock is as sensitive as opening the chat: ask the device owner first.
                                let authContext = LAContext()
                                var authError: NSError?
                                guard authContext.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authError) else {
                                    // Without a device passcode the lock can never be opened; let the owner remove it.
                                    if authError?.code == LAError.passcodeNotSet.rawValue {
                                        SkygramChatLock.setLocked(false, peer: peerId.toInt64(), account: account)
                                    }
                                    return
                                }
                                authContext.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: skygramLockTitle, reply: { success, _ in
                                    guard success else { return }
                                    DispatchQueue.main.async {
                                        SkygramChatLock.setLocked(false, peer: peerId.toInt64(), account: account)
                                    }
                                })
                            })))
                            if !nortgramItems.isEmpty {
                                let title = "NortGram"
                                items.append(.action(ContextMenuActionItem(text: title, icon: { theme in
                                    generateTintedImage(image: UIImage(systemName: "sparkles"), color: theme.contextMenu.primaryColor)
                                }, action: { c, _ in
                                    var expanded: [ContextMenuItem] = []
                                    expanded.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_Back, icon: { theme in
                                        generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Back"), color: theme.contextMenu.primaryColor)
                                    }, iconPosition: .left, action: { c, _ in
                                        c?.setItems(chatContextMenuItems(context: context, peerId: peerId, promoInfo: promoInfo, source: source, chatListController: chatListController, joined: joined) |> map { ContextController.Items(content: .list($0), context: context) }, minHeight: nil, animated: true)
                                    })))
                                    expanded.append(.separator)
                                    expanded.append(contentsOf: nortgramItems)
                                    c?.setItems(.single(ContextController.Items(content: .list(expanded), context: context)), minHeight: nil, animated: true)
                                })))
                            }
                        }

                        let archiveEnabled = !isSavedMessages && peerId != EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(777000)) /* && peerId == context.account.peerId // MARK: Swiftgram */
                        if let group = peerGroup {
                            if archiveEnabled {
                                let isArchived = group == .archive
                                items.append(.action(ContextMenuActionItem(text: isArchived ? strings.ChatList_Context_Unarchive : strings.ChatList_Context_Archive, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: isArchived ? "Chat/Context Menu/Unarchive" : "Chat/Context Menu/Archive"), color: theme.contextMenu.primaryColor) }, action: { _, f in
                                    if isArchived {
                                        let _ = (context.engine.peers.updatePeersGroupIdInteractively(peerIds: [peerId], groupId: .root)
                                                 |> deliverOnMainQueue).startStandalone(completed: {
                                            f(.default)
                                        })
                                    } else {
                                        if let chatListController = chatListController {
                                            chatListController.archiveChats(peerIds: [peerId])
                                            f(.default)
                                        } else {
                                            let _ = (context.engine.peers.updatePeersGroupIdInteractively(peerIds: [peerId], groupId: .archive)
                                                     |> deliverOnMainQueue).startStandalone(completed: {
                                                f(.default)
                                            })
                                        }
                                    }
                                })))
                            }
                            
                            items.append(.action(ContextMenuActionItem(text: isPinned ? strings.ChatList_Context_Unpin : strings.ChatList_Context_Pin, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: isPinned ? "Chat/Context Menu/Unpin" : "Chat/Context Menu/Pin"), color: theme.contextMenu.primaryColor) }, action: { c, f in
                                let _ = (context.engine.peers.toggleItemPinned(location: location, itemId: .peer(peerId))
                                         |> deliverOnMainQueue).startStandalone(next: { result in
                                    switch result {
                                    case .done:
                                        f(.default)
                                    case let .limitExceeded(count, limit):
                                        f(.default)
                                        if case .group(.root) = location, limit > 10 {
                                            chatListController?.present(textAlertController(context: context, title: nil, text: strings.DialogList_PinLimitError(String(limit)).string, actions: [TextAlertAction(type: .defaultAction, title: strings.Common_OK, action: {})]), in: .window(.root))
                                            return
                                        }
                                        
                                        let isPremium = limitsData.0?.isPremium ?? false
                                        if isPremium {
                                            if case .filter = location {
                                                let controller = PremiumLimitScreen(context: context, subject: .chatsPerFolder, count: Int32(count), action: {
                                                    return true
                                                })
                                                chatListController?.push(controller)
                                            } else {
                                                let controller = PremiumLimitScreen(context: context, subject: .pins, count: Int32(count), action: {
                                                    return true
                                                })
                                                chatListController?.push(controller)
                                            }
                                        } else {
                                            if case .filter = location {
                                                var replaceImpl: ((ViewController) -> Void)?
                                                let controller = PremiumLimitScreen(context: context, subject: .chatsPerFolder, count: Int32(count), action: {
                                                    let premiumScreen = PremiumIntroScreen(context: context, source: .pinnedChats)
                                                    replaceImpl?(premiumScreen)
                                                    return true
                                                })
                                                chatListController?.push(controller)
                                                replaceImpl = { [weak controller] c in
                                                    controller?.replace(with: c)
                                                }
                                            } else {
                                                var replaceImpl: ((ViewController) -> Void)?
                                                let controller = PremiumLimitScreen(context: context, subject: .pins, count: Int32(count), action: {
                                                    let premiumScreen = PremiumIntroScreen(context: context, source: .pinnedChats)
                                                    replaceImpl?(premiumScreen)
                                                    return true
                                                })
                                                chatListController?.push(controller)
                                                replaceImpl = { [weak controller] c in
                                                    controller?.replace(with: c)
                                                }
                                            }
                                        }
                                    }
                                })
                            })))
                            
                            if !isSavedMessages {
                                let isMuted = chatContextMenuPeerIsMuted(peer: peer, notificationSettings: notificationSettings, globalNotificationSettings: globalNotificationSettings)
                                items.append(.action(ContextMenuActionItem(text: isMuted ? strings.ChatList_Context_Unmute : strings.ChatList_Context_Mute, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: isMuted ? "Chat/Context Menu/Unmute" : "Chat/Context Menu/Muted"), color: theme.contextMenu.primaryColor) }, action: { _, f in
                                    let _ = (context.engine.peers.togglePeerMuted(peerId: peerId, threadId: nil)
                                             |> deliverOnMainQueue).startStandalone(completed: {
                                        f(.default)
                                    })
                                })))
                            }
                        } else {
                            if case .search = source {
                                if case let .channel(peer) = peer {
                                    let text: String
                                    if case .broadcast = peer.info {
                                        text = strings.ChatList_Context_JoinChannel
                                    } else {
                                        text = strings.ChatList_Context_JoinChat
                                    }
                                    items.append(.action(ContextMenuActionItem(text: text, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Add"), color: theme.contextMenu.primaryColor) }, action: { _, f in
                                        var createSignal = context.peerChannelMemberCategoriesContextsManager.join(engine: context.engine, peerId: peerId, hash: nil)
                                        var cancelImpl: (() -> Void)?
                                        let progressSignal = Signal<Never, NoError> { subscriber in
                                            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                                            let controller = OverlayStatusController(theme: presentationData.theme, type: .loading(cancelled: {
                                                cancelImpl?()
                                            }))
                                            chatListController?.present(controller, in: .window(.root))
                                            return ActionDisposable { [weak controller] in
                                                Queue.mainQueue().async() {
                                                    controller?.dismiss()
                                                }
                                            }
                                        }
                                        |> runOn(Queue.mainQueue())
                                        |> delay(0.15, queue: Queue.mainQueue())
                                        let progressDisposable = progressSignal.start()
                                        
                                        createSignal = createSignal
                                        |> afterDisposed {
                                            Queue.mainQueue().async {
                                                progressDisposable.dispose()
                                            }
                                        }
                                        let joinChannelDisposable = MetaDisposable()
                                        cancelImpl = {
                                            joinChannelDisposable.set(nil)
                                        }
                                        
                                        var didJoin = false
                                        joinChannelDisposable.set((createSignal
                                        |> deliverOnMainQueue).start(next: { result in
                                            switch result {
                                            case .joined:
                                                didJoin = true
                                            case let .webView(webView):
                                                if let chatListController = chatListController {
                                                    context.sharedContext.openJoinChatWebView(context: context, parentController: chatListController, updatedPresentationData: nil, webView: webView, chatTitle: EnginePeer(peer).compactDisplayTitle)
                                                }
                                            }
                                        }, error: { _ in
                                            if let chatListController = chatListController {
                                                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                                                chatListController.present(textAlertController(context: context, title: nil, text: presentationData.strings.Login_UnknownError, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]), in: .window(.root))
                                            }
                                        }, completed: {
                                            if !didJoin {
                                                return
                                            }
                                            let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
                                                     |> deliverOnMainQueue).startStandalone(next: { peer in
                                                guard let peer = peer else {
                                                    return
                                                }
                                                if let navigationController = (chatListController?.navigationController as? NavigationController) {
                                                    context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer)))
                                                }
                                            })
                                        }))
                                        f(.default)
                                    })))
                                }
                            }
                        }
                        
                        let appendDeleteOrUngroupItem = {
                            if case .community = peer {
                                items.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_Ungroup, textColor: .destructive, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Ungroup"), color: theme.contextMenu.destructiveColor) }, action: { _, f in
                                    chatListController?.ungroupCommunity(communityId: peerId)
                                    f(.default)
                                })))
                            } else {
                                items.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_Delete, textColor: .destructive, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Delete"), color: theme.contextMenu.destructiveColor) }, action: { _, f in
                                    if let chatListController = chatListController {
                                        chatListController.deletePeerChat(peerId: peerId, joined: joined)
                                    }
                                    f(.default)
                                })))
                            }
                        }

                        if case .chatList = source, peerGroup != nil {
                            appendDeleteOrUngroupItem()
                        } else if case let .search(search) = source {
                            switch search {
                            case .recentPeers, .search:
                                var addedSeparator = false
                                if case let .recentPeers(isTopPeer) = search {
                                    if isTopPeer {
                                        if !items.isEmpty {
                                            if !addedSeparator {
                                                items.append(.separator)
                                                addedSeparator = true
                                            }
                                        }
                                        items.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_RemoveFromRecents, textColor: .destructive, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Clear"), color: theme.contextMenu.destructiveColor) }, action: { _, f in
                                            let _ = (context.engine.peers.removeRecentPeer(peerId: peerId)
                                            |> deliverOnMainQueue).startStandalone(completed: {
                                                f(.default)
                                            })
                                        })))
                                    }
                                }
                                
                                if peerGroup != nil {
                                    if !items.isEmpty {
                                        if !addedSeparator {
                                            items.append(.separator)
                                            addedSeparator = true
                                        }
                                    }
                                    appendDeleteOrUngroupItem()
                                }
                            default:
                                 break
                            }
                        }
                    }

                    if let item = items.last, case .separator = item {
                        items.removeLast()
                    }

                    return items
                }
            }
        }
    }
}

public func chatForumTopicMenuItems(context: AccountContext, peerId: EnginePeer.Id, threadId: Int64, isPinned: Bool?, isClosed: Bool?, chatListController: ViewController?, joined: Bool, canSelect: Bool, customEdit: ((ContextController) -> Void)? = nil, customPinUnpin: ((ContextController) -> Void)? = nil, reorder: (() -> Void)? = nil, onDeleted: (() -> Void)? = nil) -> Signal<[ContextMenuItem], NoError> {
    let presentationData = context.sharedContext.currentPresentationData.with({ $0 })
    let strings = presentationData.strings

    return context.engine.data.get(
        TelegramEngine.EngineData.Item.Peer.Peer(id: peerId),
        TelegramEngine.EngineData.Item.Peer.NotificationSettings(id: peerId),
        TelegramEngine.EngineData.Item.Peer.ThreadData(id: peerId, threadId: threadId),
        TelegramEngine.EngineData.Item.NotificationSettings.Global()
    )
    |> mapToSignal { [chatListController] peer, peerNotificationSettings, threadData, globalNotificationSettings -> Signal<[ContextMenuItem], NoError> in
        guard let peer else {
            return .single([])
        }
        guard let threadData else {
            return .single([])
        }
        
        var items: [ContextMenuItem] = []
        
        var isCreator = false
        var canManageTopics = false
        var canDeleteMessages = false
        if case let .channel(channel) = peer {
            isCreator = channel.flags.contains(.isCreator)
            canManageTopics = channel.hasPermission(.manageTopics)
            canDeleteMessages = channel.hasPermission(.deleteAllMessages)
        } else if case .user = peer {
            isCreator = true
            canManageTopics = true
            canDeleteMessages = true
        }
        
        if let isClosed, isClosed && threadId != 1 {
        } else {
            if let isPinned, canManageTopics {
                items.append(.action(ContextMenuActionItem(text: isPinned ? presentationData.strings.ChatList_Context_Unpin : presentationData.strings.ChatList_Context_Pin, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: isPinned ? "Chat/Context Menu/Unpin": "Chat/Context Menu/Pin"), color: theme.contextMenu.primaryColor) }, action: { c, f in
                    if let customPinUnpin {
                        if let c = c as? ContextController {
                            customPinUnpin(c)
                        } else {
                            f(.default)
                        }
                        return
                    }
                    
                    f(.default)
                    
                    let _ = (context.engine.peers.toggleForumChannelTopicPinned(id: peerId, threadId: threadId)
                    |> deliverOnMainQueue).startStandalone(error: { error in
                        switch error {
                        case let .limitReached(count):
                            if let chatListController = chatListController {
                                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                                let text = presentationData.strings.ChatList_MaxThreadPinsFinalText(Int32(count))
                                chatListController.present(textAlertController(context: context, title: presentationData.strings.Premium_LimitReached, text: text, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})], parseMarkdown: true), in: .window(.root))
                            }
                        default:
                            break
                        }
                    })
                })))
                
                if isPinned, let reorder {
                    items.append(.action(ContextMenuActionItem(text: presentationData.strings.Chat_InlineTopicMenu_Reorder, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/ReorderItems"), color: theme.contextMenu.primaryColor) }, action: { c, _ in
                        c?.dismiss(completion: {
                        })
                        reorder()
                    })))
                }
            }
        }
        
        var isUnread = false
        if threadData.incomingUnreadCount != 0 {
            isUnread = true
        }
        
        if isUnread {
            items.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_MarkAsRead, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/MarkAsRead"), color: theme.contextMenu.primaryColor) }, action: { _, f in
                let _ = context.engine.messages.markForumThreadAsRead(peerId: peerId, threadId: threadId).startStandalone()
                f(.default)
            })))
        }
        
        var canOpenClose = false
        if case .channel = peer {
            if isCreator {
                canOpenClose = true
            } else if canManageTopics {
                canOpenClose = true
            } else if threadData.isOwnedByMe {
                canOpenClose = true
            }
        }
        
        if threadId != 1, canOpenClose, let customEdit {
            items.append(.action(ContextMenuActionItem(text: presentationData.strings.Chat_InlineTopicMenu_Edit, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Edit"), color: theme.contextMenu.primaryColor) }, action: { c, f in
                if let c = c as? ContextController {
                    customEdit(c)
                } else {
                    f(.default)
                }
                return
            })))
        }
        
        var isMuted = false
        switch threadData.notificationSettings.muteState {
        case .muted:
            isMuted = true
        case .unmuted:
            isMuted = false
        case .default:
            var peerIsMuted = false
            if case let .muted(until) = peerNotificationSettings.muteState, until >= Int32(CFAbsoluteTimeGetCurrent() + NSTimeIntervalSince1970) {
                peerIsMuted = true
            } else if case .default = peerNotificationSettings.muteState {
                if case let .channel(channel) = peer, case .group = channel.info {
                    peerIsMuted = !globalNotificationSettings.groupChats.enabled
                }
            }
            isMuted = peerIsMuted
        }
        items.append(.action(ContextMenuActionItem(text: isMuted ? strings.ChatList_Context_Unmute : strings.ChatList_Context_Mute, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: isMuted ? "Chat/Context Menu/Unmute" : "Chat/Context Menu/Muted"), color: theme.contextMenu.primaryColor) }, action: { [weak chatListController] c, f in
            if isMuted {
                let _ = (context.engine.peers.updatePeerMuteSetting(peerId: peerId, threadId: threadId, muteInterval: 0)
                |> deliverOnMainQueue).startStandalone(completed: {
                    f(.default)
                })
            } else {
                var items: [ContextMenuItem] = []
                
                items.append(.action(ContextMenuActionItem(text: presentationData.strings.PeerInfo_MuteFor, icon: { theme in
                    return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Mute2d"), color: theme.contextMenu.primaryColor)
                }, action: { c, _ in
                    var subItems: [ContextMenuItem] = []
                    
                    /*subItems.append(.action(ContextMenuActionItem(text: presentationData.strings.Common_Back, icon: { theme in
                        return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Back"), color: theme.contextMenu.primaryColor)
                    }, action: { c, _ in
                        c?.popItems()
                    })))
                    subItems.append(.separator)*/
                    
                    let presetValues: [Int32] = [
                        1 * 60 * 60,
                        8 * 60 * 60,
                        1 * 24 * 60 * 60,
                        7 * 24 * 60 * 60
                    ]
                    
                    for value in presetValues {
                        subItems.append(.action(ContextMenuActionItem(text: muteForIntervalString(strings: presentationData.strings, value: value), icon: { _ in
                            return nil
                        }, action: { _, f in
                            f(.default)
                            
                            let _ = context.engine.peers.updatePeerMuteSetting(peerId: peerId, threadId: threadId, muteInterval: value).startStandalone()
                            
                            chatListController?.present(UndoOverlayController(presentationData: presentationData, content: .universal(animation: "anim_mute_for", scale: 0.066, colors: [:], title: nil, text: presentationData.strings.PeerInfo_TooltipMutedFor(mutedForTimeIntervalString(strings: presentationData.strings, value: value)).string, customUndoText: nil, timeout: nil), elevatedLayout: false, animateInAsReplacement: true, action: { _ in return false }), in: .current)
                        })))
                    }
                    
                    subItems.append(.action(ContextMenuActionItem(text: presentationData.strings.PeerInfo_MuteForCustom, icon: { _ in
                        return nil
                    }, action: { _, f in
                        f(.default)
                        
                        if let chatListController = chatListController {
                            openCustomMute(context: context, peerId: peerId, threadId: threadId, baseController: chatListController)
                        }
                    })))
                    
                    c?.setItems(.single(ContextController.Items(content: .list(subItems))), minHeight: nil, animated: true)
                })))
                
                items.append(.separator)
                
                var isSoundEnabled = true
                switch threadData.notificationSettings.messageSound {
                case .none:
                    isSoundEnabled = false
                default:
                    break
                }
                
                if case .muted = threadData.notificationSettings.muteState {
                    items.append(.action(ContextMenuActionItem(text: presentationData.strings.PeerInfo_ButtonUnmute, icon: { theme in
                        return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/SoundOn"), color: theme.contextMenu.primaryColor)
                    }, action: { _, f in
                        f(.default)
                        
                        let _ = context.engine.peers.updatePeerMuteSetting(peerId: peerId, threadId: threadId, muteInterval: nil).startStandalone()
                        
                        let iconColor: UIColor = .white
                        chatListController?.present(UndoOverlayController(presentationData: presentationData, content: .universal(animation: "anim_profileunmute", scale: 0.075, colors: [
                                "Middle.Group 1.Fill 1": iconColor,
                                "Top.Group 1.Fill 1": iconColor,
                                "Bottom.Group 1.Fill 1": iconColor,
                                "EXAMPLE.Group 1.Fill 1": iconColor,
                                "Line.Group 1.Stroke 1": iconColor
                        ], title: nil, text: presentationData.strings.PeerInfo_TooltipUnmuted, customUndoText: nil, timeout: nil), elevatedLayout: false, animateInAsReplacement: true, action: { _ in return false }), in: .current)
                    })))
                } else if !isSoundEnabled {
                    items.append(.action(ContextMenuActionItem(text: presentationData.strings.PeerInfo_EnableSound, icon: { theme in
                        return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/SoundOn"), color: theme.contextMenu.primaryColor)
                    }, action: { _, f in
                        f(.default)
                        
                        let _ = context.engine.peers.updatePeerNotificationSoundInteractive(peerId: peerId, threadId: threadId, sound: .default).startStandalone()
                        
                        chatListController?.present(UndoOverlayController(presentationData: presentationData, content: .universal(animation: "anim_sound_on", scale: 0.056, colors: [:], title: nil, text: presentationData.strings.PeerInfo_TooltipSoundEnabled, customUndoText: nil, timeout: nil), elevatedLayout: false, animateInAsReplacement: true, action: { _ in return false }), in: .current)
                    })))
                } else {
                    items.append(.action(ContextMenuActionItem(text: presentationData.strings.PeerInfo_DisableSound, icon: { theme in
                        return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/SoundOff"), color: theme.contextMenu.primaryColor)
                    }, action: { _, f in
                        f(.default)
                        
                        let _ = context.engine.peers.updatePeerNotificationSoundInteractive(peerId: peerId, threadId: threadId, sound: .none).startStandalone()
                        
                        chatListController?.present(UndoOverlayController(presentationData: presentationData, content: .universal(animation: "anim_sound_off", scale: 0.056, colors: [:], title: nil, text: presentationData.strings.PeerInfo_TooltipSoundDisabled, customUndoText: nil, timeout: nil), elevatedLayout: false, animateInAsReplacement: true, action: { _ in return false }), in: .current)
                    })))
                }
                
                items.append(.action(ContextMenuActionItem(text: presentationData.strings.PeerInfo_NotificationsCustomize, icon: { theme in
                    return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Customize"), color: theme.contextMenu.primaryColor)
                }, action: { _, f in
                    f(.dismissWithoutContent)
                    
                    let _ = (context.engine.data.get(
                        TelegramEngine.EngineData.Item.NotificationSettings.Global()
                    )
                    |> deliverOnMainQueue).startStandalone(next: { globalSettings in
                        let updatePeerSound: (EnginePeer.Id, PeerMessageSound) -> Signal<Void, NoError> = { peerId, sound in
                            return context.engine.peers.updatePeerNotificationSoundInteractive(peerId: peerId, threadId: threadId, sound: sound) |> deliverOnMainQueue
                        }
                        
                        let updatePeerNotificationInterval: (EnginePeer.Id, Int32?) -> Signal<Void, NoError> = { peerId, muteInterval in
                            return context.engine.peers.updatePeerMuteSetting(peerId: peerId, threadId: threadId, muteInterval: muteInterval) |> deliverOnMainQueue
                        }
                        
                        let updatePeerDisplayPreviews: (EnginePeer.Id, PeerNotificationDisplayPreviews) -> Signal<Void, NoError> = {
                            peerId, displayPreviews in
                            return context.engine.peers.updatePeerDisplayPreviewsSetting(peerId: peerId, threadId: threadId, displayPreviews: displayPreviews) |> deliverOnMainQueue
                        }
                        
                        let updatePeerStoriesMuted: (EnginePeer.Id, PeerStoryNotificationSettings.Mute) -> Signal<Void, NoError> = {
                            peerId, mute in
                            return context.engine.peers.updatePeerStoriesMutedSetting(peerId: peerId, mute: mute) |> deliverOnMainQueue
                        }
                        
                        let updatePeerStoriesHideSender: (EnginePeer.Id, PeerStoryNotificationSettings.HideSender) -> Signal<Void, NoError> = {
                            peerId, hideSender in
                            return context.engine.peers.updatePeerStoriesHideSenderSetting(peerId: peerId, hideSender: hideSender) |> deliverOnMainQueue
                        }
                        
                        let updatePeerStorySound: (EnginePeer.Id, PeerMessageSound) -> Signal<Void, NoError> = { peerId, sound in
                            return context.engine.peers.updatePeerStorySoundInteractive(peerId: peerId, sound: sound) |> deliverOnMainQueue
                        }
                        
                        let defaultSound: PeerMessageSound
                        
                        if case let .channel(channel) = peer, case .broadcast = channel.info {
                            defaultSound = globalSettings.channels.sound._asMessageSound()
                        } else {
                            defaultSound = globalSettings.groupChats.sound._asMessageSound()
                        }
                        
                        let canRemove = false
                        
                        let exceptionController = notificationPeerExceptionController(context: context, updatedPresentationData: nil, peer: peer, threadId: threadId, isStories: nil, canRemove: canRemove, defaultSound: defaultSound, defaultStoriesSound: defaultSound, edit: true, updatePeerSound: { peerId, sound in
                            let _ = (updatePeerSound(peerId, sound)
                            |> deliverOnMainQueue).startStandalone(next: { _ in
                            })
                        }, updatePeerNotificationInterval: { peerId, muteInterval in
                            let _ = (updatePeerNotificationInterval(peerId, muteInterval)
                            |> deliverOnMainQueue).startStandalone(next: { _ in
                                if let muteInterval = muteInterval, muteInterval == Int32.max {
                                    let iconColor: UIColor = .white
                                    chatListController?.present(UndoOverlayController(presentationData: presentationData, content: .universal(animation: "anim_profilemute", scale: 0.075, colors: [
                                        "Middle.Group 1.Fill 1": iconColor,
                                        "Top.Group 1.Fill 1": iconColor,
                                        "Bottom.Group 1.Fill 1": iconColor,
                                        "EXAMPLE.Group 1.Fill 1": iconColor,
                                        "Line.Group 1.Stroke 1": iconColor
                                    ], title: nil, text: presentationData.strings.PeerInfo_TooltipMutedForever, customUndoText: nil, timeout: nil), elevatedLayout: false, animateInAsReplacement: true, action: { _ in return false }), in: .current)
                                }
                            })
                        }, updatePeerDisplayPreviews: { peerId, displayPreviews in
                            let _ = (updatePeerDisplayPreviews(peerId, displayPreviews)
                            |> deliverOnMainQueue).startStandalone(next: { _ in
                                
                            })
                        }, updatePeerStoriesMuted: { peerId, mute in
                            let _ = (updatePeerStoriesMuted(peerId, mute)
                            |> deliverOnMainQueue).startStandalone()
                        }, updatePeerStoriesHideSender: { peerId, hideSender in
                            let _ = (updatePeerStoriesHideSender(peerId, hideSender)
                            |> deliverOnMainQueue).startStandalone()
                        }, updatePeerStorySound: { peerId, sound in
                            let _ = (updatePeerStorySound(peerId, sound)
                            |> deliverOnMainQueue).startStandalone()
                        }, removePeerFromExceptions: {
                        }, modifiedPeer: {
                        })
                        exceptionController.navigationPresentation = .modal
                        chatListController?.push(exceptionController)
                    })
                })))
                
                items.append(.action(ContextMenuActionItem(text: presentationData.strings.PeerInfo_MuteForever, textColor: .destructive, icon: { theme in
                    return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Muted"), color: theme.contextMenu.destructiveColor)
                }, action: { _, f in
                    f(.default)
                    
                    let _ = context.engine.peers.updatePeerMuteSetting(peerId: peerId, threadId: threadId, muteInterval: Int32.max).startStandalone()
                    
                    let iconColor: UIColor = .white
                    chatListController?.present(UndoOverlayController(presentationData: presentationData, content: .universal(animation: "anim_profilemute", scale: 0.075, colors: [
                        "Middle.Group 1.Fill 1": iconColor,
                        "Top.Group 1.Fill 1": iconColor,
                        "Bottom.Group 1.Fill 1": iconColor,
                        "EXAMPLE.Group 1.Fill 1": iconColor,
                        "Line.Group 1.Stroke 1": iconColor
                ], title: nil, text: presentationData.strings.PeerInfo_TooltipMutedForever, customUndoText: nil, timeout: nil), elevatedLayout: false, animateInAsReplacement: true, action: { _ in return false }), in: .current)
                })))
                
                c?.setItems(.single(ContextController.Items(content: .list(items))), minHeight: nil, animated: true)
            }
        })))
        
        if threadId != 1 {
            if canOpenClose {
                items.append(.action(ContextMenuActionItem(text: threadData.isClosed ? presentationData.strings.ChatList_Context_ReopenTopic : presentationData.strings.ChatList_Context_CloseTopic, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: threadData.isClosed ? "Chat/Context Menu/Play": "Chat/Context Menu/Pause"), color: theme.contextMenu.primaryColor) }, action: { _, f in
                    f(.default)
                    
                    let _ = context.engine.peers.setForumChannelTopicClosed(id: peerId, threadId: threadId, isClosed: !threadData.isClosed).startStandalone()
                })))
            }
            if canDeleteMessages {
                items.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_Delete, textColor: .destructive, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Delete"), color: theme.contextMenu.destructiveColor) }, action: { [weak chatListController] c, _ in
                    c?.dismiss(completion: {
                        if let chatListController = chatListController as? ChatListMenuHost {
                            chatListController.deletePeerThread(peerId: peerId, threadId: threadId)
                        } else if let chatListController {
                            let alertScreen = AlertScreen(
                                context: context,
                                text: presentationData.strings.ChatList_DeleteTopicConfirmationText,
                                actions: [
                                    AlertScreen.Action(title: presentationData.strings.Common_Cancel),
                                    AlertScreen.Action(title: presentationData.strings.ChatList_DeleteTopicConfirmationAction, type: .defaultDestructive, action: {
                                        onDeleted?()
                                        let _ = context.engine.peers.removeForumChannelThread(id: peerId, threadId: threadId).startStandalone(completed: {
                                        })
                                    })
                                ]
                            )
                            chatListController.view.endEditing(true)
                            chatListController.present(alertScreen, in: .window(.root))
                        }
                    })
                })))
            }
        }
        
        if canSelect, let chatListController = chatListController as? ChatListMenuHost {
            items.append(.separator)
            items.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_Select, textColor: .primary, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Select"), color: theme.contextMenu.primaryColor) }, action: { [weak chatListController] _, f in
                f(.default)
                chatListController?.selectPeerThread(peerId: peerId, threadId: threadId)
            })))
        }
        
        return .single(items)
    }
}

public func savedMessagesPeerMenuItems(context: AccountContext, threadId: Int64, parentController: ViewController, deletePeerChat: @escaping (EnginePeer.Id) -> Void) -> Signal<[ContextMenuItem], NoError> {
    let presentationData = context.sharedContext.currentPresentationData.with({ $0 })
    let strings = presentationData.strings

    return combineLatest(
        context.engine.data.get(
            TelegramEngine.EngineData.Item.Peer.Peer(id: EnginePeer.Id(threadId))
        ),
        context.engine.peers.getForumChannelPinnedTopics(id: context.account.peerId)
    )
    |> mapToSignal { [weak parentController] peer, pinnedThreadIds -> Signal<[ContextMenuItem], NoError> in
        var items: [ContextMenuItem] = []
        
        let isPinned = pinnedThreadIds.contains(threadId)
        
        items.append(.action(ContextMenuActionItem(text: isPinned ? strings.ChatList_Context_Unpin : strings.ChatList_Context_Pin, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: isPinned ? "Chat/Context Menu/Unpin": "Chat/Context Menu/Pin"), color: theme.contextMenu.primaryColor) }, action: { _, f in
            f(.default)
            
            let _ = (context.engine.peers.toggleForumChannelTopicPinned(id: context.account.peerId, threadId: threadId)
            |> deliverOnMainQueue).startStandalone(error: { error in
                switch error {
                case let .limitReached(count):
                    var replaceImpl: ((ViewController) -> Void)?
                    let controller = PremiumLimitScreen(context: context, subject: .pinnedSavedPeers, count: Int32(count), action: {
                        let controller = PremiumIntroScreen(context: context, source: .pinnedChats)
                        replaceImpl?(controller)
                        return true
                    })
                    replaceImpl = { [weak controller] c in
                        controller?.replace(with: c)
                    }
                    parentController?.push(controller)
                default:
                    break
                }
            })
        })))
        
        items.append(.action(ContextMenuActionItem(text: strings.ChatList_Context_Delete, textColor: .destructive, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Delete"), color: theme.contextMenu.destructiveColor) }, action: { _, f in
                deletePeerChat(EnginePeer.Id(threadId))
            f(.default)
        })))
        
        return .single(items)
    }
}

/// The long-press menu of a row of a sub-chat list (`chatListSubChatActions`): every item acts on `parentPeerId`'s
/// thread with `peerId`, never on `peerId`'s own chat.
public func chatListSubChatMenuItems(context: AccountContext, parentPeerId: EnginePeer.Id, peerId: EnginePeer.Id, actions: [ChatListSubChatAction], chatListController: ChatListMenuHost) -> [ContextMenuItem] {
    let strings = context.sharedContext.currentPresentationData.with({ $0 }).strings
    let threadId = peerId.toInt64()

    return actions.map { action -> ContextMenuItem in
        switch action {
        case .pin, .unpin:
            let isPinned = action == .unpin
            return .action(ContextMenuActionItem(text: isPinned ? strings.ChatList_Context_Unpin : strings.ChatList_Context_Pin, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: isPinned ? "Chat/Context Menu/Unpin": "Chat/Context Menu/Pin"), color: theme.contextMenu.primaryColor) }, action: { [weak chatListController] _, f in
                f(.default)

                let _ = (context.engine.peers.toggleForumChannelTopicPinned(id: parentPeerId, threadId: threadId)
                |> deliverOnMainQueue).startStandalone(error: { error in
                    switch error {
                    case let .limitReached(count):
                        var replaceImpl: ((ViewController) -> Void)?
                        let controller = PremiumLimitScreen(context: context, subject: .pinnedSavedPeers, count: Int32(count), action: {
                            let controller = PremiumIntroScreen(context: context, source: .pinnedChats)
                            replaceImpl?(controller)
                            return true
                        })
                        replaceImpl = { [weak controller] c in
                            controller?.replace(with: c)
                        }
                        chatListController?.push(controller)
                    default:
                        break
                    }
                })
            }))
        case .markAsRead, .markAsUnread:
            let markAsUnread = action == .markAsUnread
            return .action(ContextMenuActionItem(text: markAsUnread ? strings.ChatList_Context_MarkAsUnread : strings.ChatList_Context_MarkAsRead, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: markAsUnread ? "Chat/Context Menu/MarkAsUnread" : "Chat/Context Menu/MarkAsRead"), color: theme.contextMenu.primaryColor) }, action: { _, f in
                let _ = context.engine.messages.togglePeerUnreadMarkInteractively(peerId: parentPeerId, threadId: threadId, setToValue: markAsUnread).startStandalone()
                f(.default)
            }))
        case .delete:
            return .action(ContextMenuActionItem(text: strings.ChatList_Context_Delete, textColor: .destructive, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Delete"), color: theme.contextMenu.destructiveColor) }, action: { [weak chatListController] _, f in
                f(.default)
                chatListController?.deletePeerChat(peerId: peerId, joined: false)
            }))
        }
    }
}

private func openCustomMute(context: AccountContext, peerId: EnginePeer.Id, threadId: Int64, baseController: ViewController) {
    let controller = ChatTimerScreen(context: context, updatedPresentationData: nil, style: .default, mode: .mute, currentTime: nil, completion: { [weak baseController] value in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        
        if value <= 0 {
            let _ = context.engine.peers.updatePeerMuteSetting(peerId: peerId, threadId: threadId, muteInterval: nil).startStandalone()
        } else {
            let _ = context.engine.peers.updatePeerMuteSetting(peerId: peerId, threadId: threadId, muteInterval: value).startStandalone()
            
            let timeString = stringForPreciseRelativeTimestamp(strings: presentationData.strings, relativeTimestamp: Int32(Date().timeIntervalSince1970) + value, relativeTo: Int32(Date().timeIntervalSince1970), dateTimeFormat: presentationData.dateTimeFormat)
            
            baseController?.present(UndoOverlayController(presentationData: presentationData, content: .universal(animation: "anim_mute_for", scale: 0.056, colors: [:], title: nil, text: presentationData.strings.PeerInfo_TooltipMutedUntil(timeString).string, customUndoText: nil, timeout: nil), elevatedLayout: false, animateInAsReplacement: true, action: { _ in return false }), in: .current)
        }
    })
    baseController.view.endEditing(true)
    baseController.present(controller, in: .window(.root))
}
