import AyuGramProfileExtras
import SGSimpleSettings
import SGSettingsUI
import FetchManagerImpl
import TelegramUIPreferences
import Foundation
import UIKit
import Display
import AsyncDisplayKit
import TelegramCore
import SwiftSignalKit
import TelegramPresentationData
import AccountContext
import ProfileScreen
import ContactListUI
import CallListUI
import ChatListUI
import SettingsUI
import AppBundle
import DatePickerNode
import DebugSettingsUI
import TabBarUI
import WallpaperBackgroundNode
import ChatPresentationInterfaceState
import CameraScreen
import MediaEditorScreen
import LegacyComponents
import LegacyMediaPickerUI
import LegacyCamera
import ChatMediaSend
import AvatarNode
import LocalMediaResources
import ImageCompression
import TextFormat
import MediaEditor
import MediaEditorBottomControls
import PeerInfoScreen
import PeerInfoStoryGridScreen
import ShareWithPeersScreen
import ChatEmptyNode
import NewsScreen

private class DetailsChatPlaceholderNode: ASDisplayNode, NavigationDetailsPlaceholderNode {
    private var presentationData: PresentationData
    private var presentationInterfaceState: ChatPresentationInterfaceState
    
    let wallpaperBackgroundNode: WallpaperBackgroundNode
    let emptyNode: ChatEmptyNode
    
    init(context: AccountContext) {
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.presentationInterfaceState = ChatPresentationInterfaceState(chatWallpaper: self.presentationData.chatWallpaper, theme: self.presentationData.theme, preferredGlassType: .default, strings: self.presentationData.strings, dateTimeFormat: self.presentationData.dateTimeFormat, nameDisplayOrder: self.presentationData.nameDisplayOrder, limitsConfiguration: context.currentLimitsConfiguration.with { $0 }, fontSize: self.presentationData.chatFontSize, bubbleCorners: self.presentationData.chatBubbleCorners, accountPeerId: context.account.peerId, mode: .standard(.default), chatLocation: .peer(id: context.account.peerId), subject: nil, greetingData: nil, pendingUnpinnedAllMessages: false, activeGroupCallInfo: nil, hasActiveGroupCall: false, threadData: nil, isGeneralThreadClosed: nil, replyMessage: nil, accountPeerColor: nil, businessIntro: nil)
        
        self.wallpaperBackgroundNode = createWallpaperBackgroundNode(context: context, forChatDisplay: true, useSharedAnimationPhase: true)
        self.emptyNode = ChatEmptyNode(context: context, interaction: nil)
        
        super.init()
        
        self.addSubnode(self.wallpaperBackgroundNode)
        self.addSubnode(self.emptyNode)
    }
    
    func updatePresentationData(_ presentationData: PresentationData) {
        self.presentationData = presentationData
        let preferredGlassType = self.presentationInterfaceState.preferredGlassType
        self.presentationInterfaceState = ChatPresentationInterfaceState(chatWallpaper: self.presentationData.chatWallpaper, theme: self.presentationData.theme, preferredGlassType: preferredGlassType, strings: self.presentationData.strings, dateTimeFormat: self.presentationData.dateTimeFormat, nameDisplayOrder: self.presentationData.nameDisplayOrder, limitsConfiguration: self.presentationInterfaceState.limitsConfiguration, fontSize: self.presentationData.chatFontSize, bubbleCorners: self.presentationData.chatBubbleCorners, accountPeerId: self.presentationInterfaceState.accountPeerId, mode: .standard(.default), chatLocation: self.presentationInterfaceState.chatLocation, subject: nil, greetingData: nil, pendingUnpinnedAllMessages: false, activeGroupCallInfo: nil, hasActiveGroupCall: false, threadData: nil, isGeneralThreadClosed: nil, replyMessage: nil, accountPeerColor: nil, businessIntro: nil)
        
        self.wallpaperBackgroundNode.update(wallpaper: presentationData.chatWallpaper, animated: false)
    }
    
    func updateLayout(size: CGSize, needsTiling: Bool, transition: ContainedViewLayoutTransition) {
        let contentBounds = CGRect(origin: .zero, size: size)
        self.wallpaperBackgroundNode.updateLayout(size: size, displayMode: needsTiling ? .aspectFit : .aspectFill, transition: transition)
        transition.updateFrame(node: self.wallpaperBackgroundNode, frame: contentBounds)
        
        self.emptyNode.updateLayout(interfaceState: self.presentationInterfaceState, subject: .detailsPlaceholder, loadingNode: nil, backgroundNode: self.wallpaperBackgroundNode, size: contentBounds.size, insets: .zero, leftInset: 0.0, rightInset: 0.0, transition: transition)
        transition.updateFrame(node: self.emptyNode, frame: CGRect(origin: .zero, size: size))
        self.emptyNode.update(rect: contentBounds, within: contentBounds.size, transition: transition)
    }
}

public final class TelegramRootController: NavigationController, TelegramRootControllerInterface {
    private let context: AccountContext
    
    public var rootTabController: TabBarController?
    private var ayuLastTabFlags: (contacts: Bool, calls: Bool, news: Bool) = (true, true, false)
    
    public var contactsController: ContactsController?
    private weak var pushedContactsController: ContactsController?
    public var callListController: CallListController?
    public var chatListController: ChatListController?
    public var accountSettingsController: PeerInfoScreen?
    public var newsController: ViewController?
    private lazy var liveIsland = SkygramActivityCapsule(context: self.context)
    private var liquidTabBar: SkygramLiquidTabBar?

    var liquidSearchTarget: ViewController? {
        guard SGSimpleSettings.shared.tabBarSearchEnabled, let current = rootTabController?.currentController else { return nil }
        if current is SkygramMusicController || current is NewsScreen || current is SkygramLocalNewsScreen || current.ayuSupportsTabBarSearch || current.tabBarSearchState != nil {
            return current
        }
        return nil
    }

    func openLiquidSettings() {
        handleAyuAndroidDrawerAction(.ayuGram)
    }

    private func configureLiquidBar(_ controller: TabBarControllerImpl) {
        if AyuGramTabBarLayout.settings.liquidTabBar && !SGSimpleSettings.shared.hideTabBar && !AyuAndroidUI.isEnabled {
            if liquidTabBar == nil {
                liquidTabBar = SkygramLiquidTabBar(context: context, root: self)
            }
            controller.floatingBarUpdated = { [weak self] bar, frame, item in
                self?.liquidTabBar?.update(bar: bar, frame: frame, item: item)
            }
        } else {
            controller.floatingBarUpdated = nil
            liquidTabBar?.detach()
            liquidTabBar = nil
        }
    }

    private var nortGramAssistantTab: ViewController?

    private func appendAssistantTab(to controllers: inout [ViewController]) {
        guard NortGramAssistantPreferences.showTab else {
            self.nortGramAssistantTab = nil
            return
        }
        if let current = self.nortGramAssistantTab {
            controllers.append(current)
            return
        }
        let controller = ayuGramAssistantController(context: self.context)
        let icon = UIImage(systemName: "sparkles", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .medium))
        controller.tabBarItem.title = "AI"
        controller.tabBarItem.image = icon
        controller.tabBarItem.selectedImage = icon
        AyuGramTabBarLayout.tag(controller.tabBarItem, id: "ai")
        self.nortGramAssistantTab = controller
        controllers.append(controller)
    }

    func openAssistantTab(context: AccountContext, query: String? = nil) -> Bool {
        guard self.context === context, let assistant = self.nortGramAssistantTab, let tabs = self.rootTabController,
              let index = tabs.controllers.firstIndex(where: { $0 === assistant }) else { return false }
        if let query {
            nortGramQueueAssistantDraft(query, on: assistant)
            self.chatListController?.deactivateSearch(animated: false)
        }
        self.popToRoot(animated: false)
        tabs.selectedIndex = index
        return true
    }

    private var skygramMusicController: SkygramMusicController?
    private var scheduleTimer: Foundation.Timer?
    private var scheduleObservers: [NSObjectProtocol] = []

    private func refreshSchedule() {
        self.scheduleTimer?.invalidate()
        self.scheduleTimer = nil
        let now = Date()
        let schedule = SkygramSchedule.current
        guard let style = schedule.style(at: now), let next = schedule.nextChange(after: now) else { return }
        if style != DesignStyle.current { DesignStyle.select(style) }
        let timer = Foundation.Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            self?.refreshSchedule()
        }
        self.scheduleTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    
    private var permissionsDisposable: Disposable?
    private var presentationDataDisposable: Disposable?
    private var presentationData: PresentationData
    
    private var detailsPlaceholderNode: DetailsChatPlaceholderNode?
    
    private var applicationInFocusDisposable: Disposable?
    private var storyUploadEventsDisposable: Disposable?
    private weak var ayuAndroidDrawerView: AyuAndroidDrawerOverlayView?
    private var ayuAndroidDrawerObserver: NSObjectProtocol?
    private var ayuAndroidEdgePanRecognizer: UIScreenEdgePanGestureRecognizer?
    
    override public var minimizedContainer: MinimizedContainer? {
        didSet {
            self.minimizedContainer?.navigationController = self
            self.minimizedContainerUpdated(self.minimizedContainer)
        }
    }
    
    public var minimizedContainerUpdated: (MinimizedContainer?) -> Void = { _ in }
        
    public init(context: AccountContext) {
        self.context = context
        
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        
        super.init(mode: .automaticMasterDetail, theme: NavigationControllerTheme(presentationTheme: self.presentationData.theme))
        for name in [SkygramSchedule.changed, UIApplication.significantTimeChangeNotification, UIApplication.didBecomeActiveNotification] {
            scheduleObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refreshSchedule()
            })
        }
        self.refreshSchedule()
        for name in [AyuGramSettings.didChange, UIApplication.didBecomeActiveNotification] {
            scheduleObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                nortGramRefreshPublishedProfile(context: self.context)
            })
        }
        nortGramRefreshPublishedProfile(context: context)
        AyuGramNowPlayingPublisher.shared.attach(context: context)
        AyuGramFakeStatusSync.shared.attach(engine: context.engine, accountPeerId: context.account.peerId)
        
        self.presentationDataDisposable = (context.sharedContext.presentationData
        |> deliverOnMainQueue).startStrict(next: { [weak self] presentationData in
            if let strongSelf = self {
                strongSelf.detailsPlaceholderNode?.updatePresentationData(presentationData)
                
                let previousTheme = strongSelf.presentationData.theme
                strongSelf.presentationData = presentationData
                if previousTheme !== presentationData.theme {
                    (strongSelf.rootTabController as? TabBarControllerImpl)?.updateTheme(theme: presentationData.theme)
                    strongSelf.rootTabController?.statusBar.statusBarStyle = presentationData.theme.rootController.statusBarStyle.style
                }
            }
        })
        
        if context.sharedContext.applicationBindings.isMainApp {
            self.applicationInFocusDisposable = (context.sharedContext.applicationBindings.applicationIsActive
            |> distinctUntilChanged
            |> deliverOn(Queue.mainQueue())).startStrict(next: { value in
                context.sharedContext.mainWindow?.setForceBadgeHidden(!value)
            })
            
            self.storyUploadEventsDisposable = (context.engine.messages.allStoriesUploadEvents()
            |> deliverOnMainQueue).startStrict(next: { [weak self] event in
                guard let self else {
                    return
                }
                let (stableId, id) = event
                moveStorySource(engine: self.context.engine, peerId: self.context.account.peerId, from: Int64(stableId), to: Int64(id))
            })
        }
    }
    
    required public init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    deinit {
        self.scheduleTimer?.invalidate()
        self.scheduleObservers.forEach { NotificationCenter.default.removeObserver($0) }
        self.permissionsDisposable?.dispose()
        self.presentationDataDisposable?.dispose()
        self.applicationInFocusDisposable?.dispose()
        self.storyUploadEventsDisposable?.dispose()
        if let observer = self.ayuAndroidDrawerObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    
    public func getContactsController() -> ViewController? {
        if let contactsController = self.contactsController, let rootTabController = self.rootTabController, rootTabController.controllers.contains(where: { $0 === contactsController }) {
            return contactsController
        }
        return self.pushedContactsController
    }
    
    public func getChatsController() -> ViewController? {
        return self.chatListController
    }
    
    public func getSettingsController() -> ViewController? {
        return self.accountSettingsController
    }
    
    public func getPrivacySettings() -> Promise<AccountPrivacySettings?>? {
        return self.accountSettingsController?.privacySettings
    }
    
    public func getNotificationExceptions() -> Promise<NotificationExceptionsList?>? {
        return self.accountSettingsController?.notificationExceptions
    }
    
    override public func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        let needsRootWallpaperBackgroundNode: Bool
        if case .regular = layout.metrics.widthClass {
            needsRootWallpaperBackgroundNode = true
        } else {
            needsRootWallpaperBackgroundNode = false
        }
        
        if needsRootWallpaperBackgroundNode {
            let detailsPlaceholderNode: DetailsChatPlaceholderNode
            if let current = self.detailsPlaceholderNode {
                detailsPlaceholderNode = current
            } else {
                detailsPlaceholderNode = DetailsChatPlaceholderNode(context: self.context)
                detailsPlaceholderNode.wallpaperBackgroundNode.update(wallpaper: self.presentationData.chatWallpaper, animated: false)
                self.detailsPlaceholderNode = detailsPlaceholderNode
            }
            self.updateDetailsPlaceholderNode(detailsPlaceholderNode)
        } else if let _ = self.detailsPlaceholderNode {
            self.detailsPlaceholderNode = nil
            self.updateDetailsPlaceholderNode(nil)
        }
    
        super.containerLayoutUpdated(layout, transition: transition)
        liveIsland.attach(to: self.view, layout: layout)

    }

    private var newsSourceKey: String { "NortGram.News.Telegram.\(self.context.account.id.int64)" }

    private func usesServerFeed(_ systemDefault: Bool) -> Bool {
        return UserDefaults.standard.object(forKey: self.newsSourceKey) as? Bool ?? systemDefault
    }

    private func makeNewsController(serverFeed: Bool) -> ViewController {
        let toggle: () -> Void = { [weak self] in
            guard let self else { return }
            UserDefaults.standard.set(!serverFeed, forKey: self.newsSourceKey)
            self.ayuRefreshTabBar()
        }
        if serverFeed {
            let screen = NewsScreen(context: context)
            screen.switchFeedSource = toggle
            return screen
        }
        let screen = SkygramLocalNewsScreen(context: context)
        screen.switchFeedSource = toggle
        return screen
    }

    public func addRootControllers(hidePhoneInSettings: Bool, showContactsTab: Bool, showCallsTab: Bool, showNewsTab: Bool) {
        self.ayuLastTabFlags = (showContactsTab, showCallsTab, showNewsTab)
        let tabBarController = TabBarControllerImpl(theme: self.presentationData.theme, strings: self.presentationData.strings)
        tabBarController.navigationPresentation = .master
        // The server's killswitch for swipes between tabs: any value turns them off, from the next swipe on.
        tabBarController.swipesBetweenTabsDisabled = { [weak self] in
            if AyuAndroidUI.isEnabled {
                return true
            }
            guard let self else {
                return false
            }
            return self.context.getAppConfigValue("ios_killswitch_disable_tab_swipe") != nil
        }
        let chatListController = self.context.sharedContext.makeChatListController(context: self.context, location: .chatList(groupId: .root), controlsHistoryPreload: true, hideNetworkActivityStatus: false, previewing: false, enableDebugActions: false, isSideList: false)
        if let sharedContext = self.context.sharedContext as? SharedAccountContextImpl {
            chatListController.tabBarItem.badgeValue = sharedContext.switchingData.chatListBadge
            chatListController.tabBarItem.accessibilityValue = sharedContext.switchingData.chatListBadgeAccessibilityValue
        }
        let callListController = CallListController(context: self.context, mode: .tab)
        // Created even when hidden, like the calls tab: `updateRootControllers` shows and hides it.
        let newsController = makeNewsController(serverFeed: usesServerFeed(showNewsTab))
        
        var controllers: [ViewController] = []
        
        let contactsController = ContactsController(context: self.context)
        contactsController.isTab = true
        contactsController.switchToChatsController = {  [weak self] in
            self?.openChatsController(activateSearch: false)
        }
        let ayuShowNews = !AyuGramTabBarLayout.settings.hideNews
        if showContactsTab {
            controllers.append(contactsController)
        }
        
        if showCallsTab {
            controllers.append(callListController)
        }
        if ayuShowNews {
            controllers.append(newsController)
        }
        controllers.append(chatListController)
        self.appendAssistantTab(to: &controllers)
        let musicController = SkygramMusicController(context: self.context)
        if SkygramMusicPreferences.showTab { controllers.append(musicController) }
        AyuGramTabBarLayout.tag(musicController.tabBarItem, id: "music")
        self.skygramMusicController = musicController
        
        var restoreSettignsController: (ViewController & SettingsController)?
        if let sharedContext = self.context.sharedContext as? SharedAccountContextImpl {
            restoreSettignsController = sharedContext.switchingData.settingsController
        }
        restoreSettignsController?.updateContext(context: self.context)
        if let sharedContext = self.context.sharedContext as? SharedAccountContextImpl {
            sharedContext.switchingData = (nil, nil, nil, nil)
        }
        
        // Settings v2 (`SettingsScreen`) when the process latched it (`SharedAccountContextImpl.latchSettingsV2`), else
        // today's tab.
        let accountSettingsController: PeerInfoScreen
        if (self.context.sharedContext as? SharedAccountContextImpl)?.settingsV2Enabled == true {
            let settingsScreen = SettingsScreen(context: self.context)
            settingsScreen.parentController = self
            accountSettingsController = settingsScreen
        } else {
            let peerInfoScreen = PeerInfoScreenImpl(hidePhoneInSettings: hidePhoneInSettings, context: self.context, updatedPresentationData: nil, peerId: self.context.account.peerId, avatarInitiallyExpanded: false, isOpenedFromChat: false, reactionSourceMessageId: nil, callMessages: [], isSettings: true)
            peerInfoScreen.parentController = self
            accountSettingsController = peerInfoScreen
        }
        accountSettingsController.tabBarItemDebugTapAction = { [weak self] in
            guard let strongSelf = self else {
                return
            }
            strongSelf.pushViewController(debugController(sharedContext: strongSelf.context.sharedContext, context: strongSelf.context))
        }
        controllers.append(accountSettingsController)
        AyuGramTabBarLayout.tag(contactsController.tabBarItem, id: AyuGramTabBarLayout.contacts)
        AyuGramTabBarLayout.tag(callListController.tabBarItem, id: AyuGramTabBarLayout.calls)
        AyuGramTabBarLayout.tag(chatListController.tabBarItem, id: AyuGramTabBarLayout.chats)
        AyuGramTabBarLayout.tag(accountSettingsController.tabBarItem, id: AyuGramTabBarLayout.settingsTab)
        AyuGramTabBarLayout.tag(newsController.tabBarItem, id: AyuGramTabBarLayout.news)
        controllers = self.ayuOrderedTabs(controllers, contacts: contactsController, calls: callListController, news: newsController, chats: chatListController, settings: accountSettingsController)
                
        let chatsIndex = controllers.firstIndex(where: { $0 === chatListController }) ?? 0
        let settingsIndex = controllers.firstIndex(where: { $0 === accountSettingsController }) ?? (controllers.count - 1)
        tabBarController.setControllers(controllers, selectedIndex: restoreSettignsController != nil ? settingsIndex : chatsIndex)
        
        self.contactsController = contactsController
        self.callListController = callListController
        self.newsController = newsController
        self.chatListController = chatListController
        self.accountSettingsController = accountSettingsController
        self.rootTabController = tabBarController
        configureLiquidBar(tabBarController)
        self.pushViewController(tabBarController, animated: false)

        if AyuAndroidUI.isEnabled {
            self.setupAyuAndroidDrawer()
        }
    }

    private func setupAyuAndroidDrawer() {
        if self.ayuAndroidDrawerObserver == nil {
            self.ayuAndroidDrawerObserver = NotificationCenter.default.addObserver(forName: Notification.Name("AyuAndroidUI.openDrawer"), object: nil, queue: .main) { [weak self] _ in
                self?.openAyuAndroidDrawer(animated: true)
            }
        }
        if self.ayuAndroidEdgePanRecognizer == nil {
            let edgePan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(self.handleAyuAndroidEdgePan(_:)))
            edgePan.edges = .left
            self.view.addGestureRecognizer(edgePan)
            self.ayuAndroidEdgePanRecognizer = edgePan
        }
    }

    private func canOpenAyuAndroidDrawer() -> Bool {
        guard AyuAndroidUI.isEnabled, self.viewControllers.count == 1 else {
            return false
        }
        return self.rootTabController?.currentController === self.chatListController
    }

    @objc private func handleAyuAndroidEdgePan(_ recognizer: UIScreenEdgePanGestureRecognizer) {
        let hostView = self.view!
        let drawerWidth = max(240.0, min(320.0, hostView.bounds.width - 56.0))
        switch recognizer.state {
        case .began:
            guard self.canOpenAyuAndroidDrawer(), self.ayuAndroidDrawerView == nil else {
                return
            }
            let location = recognizer.location(in: hostView)
            guard location.x <= 24.0 else {
                return
            }
            self.openAyuAndroidDrawer(animated: false)
        case .changed:
            guard let drawer = self.ayuAndroidDrawerView else {
                return
            }
            let tx = max(0.0, recognizer.translation(in: hostView).x)
            drawer.updateInteractiveProgress(tx / drawerWidth)
        case .ended, .cancelled:
            guard let drawer = self.ayuAndroidDrawerView else {
                return
            }
            let velocity = recognizer.velocity(in: hostView).x
            let tx = max(0.0, recognizer.translation(in: hostView).x)
            let shouldOpen = velocity > 300.0 || (velocity > -300.0 && tx > drawerWidth * 0.45)
            drawer.finishInteractive(open: shouldOpen)
        default:
            break
        }
    }

    public func openAyuAndroidDrawer(animated: Bool = true) {
        guard AyuAndroidUI.isEnabled, self.ayuAndroidDrawerView == nil else {
            return
        }
        self.view.endEditing(true)
        let drawer = AyuAndroidDrawerOverlayView(context: self.context, onAction: { [weak self] action in
            self?.handleAyuAndroidDrawerAction(action)
        }, onDismissed: { [weak self] in
            self?.ayuAndroidDrawerView = nil
        })
        self.ayuAndroidDrawerView = drawer
        drawer.present(in: self.view, animated: animated)
    }

    private func handleAyuAndroidDrawerAction(_ action: AyuAndroidDrawerAction) {
        switch action {
        case .newGroup:
            let controller = self.context.sharedContext.makeCreateGroupController(context: self.context, peerIds: [], initialTitle: nil, mode: .generic, completion: nil)
            self.pushViewController(controller)
        case .contacts:
            let contactsController = ContactsController(context: self.context, mode: .navigation)
            self.pushedContactsController = contactsController
            self.pushViewController(contactsController)
        case .calls:
            let callListController = CallListController(context: self.context, mode: .navigation)
            self.pushViewController(callListController)
        case .savedMessages:
            let context = self.context
            let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId))
            |> deliverOnMainQueue).startStandalone(next: { [weak self] peer in
                guard let self, let peer else {
                    return
                }
                context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: self, context: context, chatLocation: .peer(peer)))
            })
        case .settings:
            let settingsController: ViewController
            if (self.context.sharedContext as? SharedAccountContextImpl)?.settingsV2Enabled == true {
                let screen = SettingsScreen(context: self.context)
                screen.parentController = self
                settingsController = screen
            } else {
                let screen = PeerInfoScreenImpl(hidePhoneInSettings: SGSimpleSettings.shared.hidePhoneInSettings, context: self.context, updatedPresentationData: nil, peerId: self.context.account.peerId, avatarInitiallyExpanded: false, isOpenedFromChat: false, reactionSourceMessageId: nil, callMessages: [], isSettings: true)
                screen.parentController = self
                settingsController = screen
            }
            self.pushViewController(settingsController)
        case .ayuGram:
            let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
            self.context.sharedContext.openExternalUrl(context: self.context, urlContext: .generic, url: "nortgram://settings", forceExternal: false, presentationData: presentationData, navigationController: self, dismissInput: { [weak self] in
                self?.view.endEditing(true)
            })
        case .toggleNightMode:
            let isDark = self.presentationData.theme.overallDarkAppearance
            let _ = updatePresentationThemeSettingsInteractively(accountManager: self.context.sharedContext.accountManager, { current in
                var updated = current
                updated.theme = isDark ? .builtin(.dayClassic) : .builtin(.night)
                updated.automaticThemeSwitchSetting.trigger = .explicitNone
                return updated
            }).start()
        case let .switchAccount(accountId):
            self.context.sharedContext.switchToAccount(id: accountId, fromSettingsController: nil, withChatListController: nil)
        case .addAccount:
            self.context.sharedContext.beginNewAuth(testingEnvironment: false)
        }
    }
        
    private func ayuOrderedTabs(_ controllers: [ViewController], contacts: ViewController?, calls: ViewController?, news: ViewController?, chats: ViewController?, settings: ViewController?) -> [ViewController] {
        let order = AyuGramTabBarLayout.settings.order
        func rank(_ controller: ViewController, _ fallback: Int) -> Double {
            let id: String?
            if controller === contacts {
                id = AyuGramTabBarLayout.contacts
            } else if controller === calls {
                id = AyuGramTabBarLayout.calls
            } else if controller === chats {
                id = AyuGramTabBarLayout.chats
            } else if controller === settings {
                id = AyuGramTabBarLayout.settingsTab
            } else if controller === news {
                id = AyuGramTabBarLayout.news
            } else {
                id = nil
            }
            if let id, let index = order.firstIndex(of: id) {
                return Double(index)
            }
            if controller === self.nortGramAssistantTab, let index = order.firstIndex(of: AyuGramTabBarLayout.chats) {
                return Double(index) + 0.25
            }
            if let music = self.skygramMusicController, controller === music, let chats, let chatsIndex = order.firstIndex(of: AyuGramTabBarLayout.chats), controllers.contains(where: { $0 === chats }) {
                return Double(chatsIndex) + 0.5
            }
            return Double(order.count + fallback)
        }
        return controllers.enumerated().sorted { lhs, rhs in
            let l = rank(lhs.element, lhs.offset)
            let r = rank(rhs.element, rhs.offset)
            if l != r {
                return l < r
            }
            return lhs.offset < rhs.offset
        }.map { $0.element }
    }

    public func ayuRefreshTabBar() {
        guard let rootTabController = self.rootTabController as? TabBarControllerImpl else {
            return
        }
        configureLiquidBar(rootTabController)
        let callListSettings = self.ayuLastTabFlags
        self.updateRootControllers(showContactsTab: callListSettings.contacts, showCallsTab: callListSettings.calls, showNewsTab: callListSettings.news)
        rootTabController.updateIsTabBarHidden(SGSimpleSettings.shared.hideTabBar, transition: .animated(duration: 0.3, curve: .spring))
        rootTabController.updateLayout(transition: .animated(duration: 0.3, curve: .spring))
    }

    public func updateRootControllers(showContactsTab: Bool, showCallsTab: Bool, showNewsTab: Bool) {
        self.ayuLastTabFlags = (showContactsTab, showCallsTab, showNewsTab)
        guard let rootTabController = self.rootTabController as? TabBarControllerImpl else {
            return
        }
        var controllers: [ViewController] = []
        let ayuShowNews = !AyuGramTabBarLayout.settings.hideNews
        if showContactsTab {
            controllers.append(self.contactsController!)
        }
        if showCallsTab {
            controllers.append(self.callListController!)
        }
        let wasViewingNews = rootTabController.currentController === self.newsController
        let serverFeed = usesServerFeed(showNewsTab)
        if self.newsController == nil || (self.newsController is NewsScreen) != serverFeed {
            let replacement = makeNewsController(serverFeed: serverFeed)
            AyuGramTabBarLayout.tag(replacement.tabBarItem, id: AyuGramTabBarLayout.news)
            self.newsController = replacement
        }
        if ayuShowNews, let newsController = self.newsController {
            controllers.append(newsController)
        }
        controllers.append(self.chatListController!)
        self.appendAssistantTab(to: &controllers)
        if SkygramMusicPreferences.showTab, let musicController = self.skygramMusicController {
            controllers.append(musicController)
        }
        controllers.append(self.accountSettingsController!)
        controllers = self.ayuOrderedTabs(controllers, contacts: self.contactsController, calls: self.callListController, news: self.newsController, chats: self.chatListController, settings: self.accountSettingsController)

        // A removed selected tab would otherwise fall back to index 0 (Contacts): select Chats instead.
        var selectedIndex: Int?
        if wasViewingNews && ayuShowNews {
            selectedIndex = controllers.firstIndex(where: { $0 === self.newsController })
        } else if let currentController = rootTabController.currentController, !controllers.contains(where: { $0 === currentController }) {
            selectedIndex = controllers.firstIndex(where: { $0 === self.chatListController })
        }
        rootTabController.setControllers(controllers, selectedIndex: selectedIndex)
    }
    
    public func openChatsController(activateSearch: Bool, filter: ChatListSearchFilter = .chats, query: String? = nil) {
        guard let rootTabController = self.rootTabController else {
            return
        }
        
        if activateSearch {
            self.popToRoot(animated: false)
        }
        
        if let index = rootTabController.controllers.firstIndex(where: { $0 is ChatListController}) {
            rootTabController.selectedIndex = index
        }
        
        if activateSearch {
            self.chatListController?.activateSearch(filter: filter, query: query)
        }
    }
    
    public func openRootCompose() {
        self.chatListController?.activateCompose()
    }
    
    public func openRootCamera() {
        guard let controller = self.viewControllers.last as? ViewController else {
            return
        }
        controller.view.endEditing(true)
        if self.context.routesToChatMediaEditorV2(.shortcutCamera) {
            self.openRootChatCamera(parentController: controller)
            return
        }
        presentedLegacyShortcutCamera(context: self.context, saveCapturedMedia: false, saveEditedPhotos: false, mediaGrouping: true, parentController: controller)
    }

    private func openRootChatCamera(parentController: ViewController) {
        let context = self.context
        var hasActiveCall = false
        if let callManager = context.sharedContext.callManager, callManager.hasActiveCall {
            hasActiveCall = true
        }
        guard let modes = chatCameraModes(isPhotoBanned: false, isVideoBanned: false, hasActiveCall: hasActiveCall) else {
            return
        }
        let options = chatCameraSessionOptions(entry: .shortcut, isEditingMessage: false)
        let parameters = ChatCameraFlowParameters(
            camera: ChatCameraParams(
                allowPhoto: modes.allowPhoto,
                allowVideo: modes.allowVideo,
                isSingleShot: options.isSingleShot,
                hasAudio: modes.hasAudio,
                saveCapturedMedia: false,
                recognizedQRCode: { _ in
                    return false
                }
            ),
            peer: nil,
            isEditingMessage: false,
            mediaGrouping: options.mediaGrouping,
            initialCaption: NSAttributedString(),
            hasSchedule: false,
            getCaptionPanelView: {
                return nil
            },
            presentSchedulePicker: { _ in
            },
            presentTimerPicker: { _ in
            }
        )
        let camera = makeChatCameraScreen(context: context, parameters: parameters, completion: { [weak parentController] _, messages, _, _, _, _, _, completion in
            if let parentController {
                parentController.present(context.sharedContext.makeShareScreen(context: context, params: ShareControllerParams(subject: .fromExternal(1, { peerIds, _, _, _, account, _ in
                    guard let account = account as? ShareControllerAppAccountContext else {
                        return .single(.done)
                    }
                    return messages
                    |> `catch` { _ -> Signal<[LegacyAssetPickerEnqueueMessage], ShareControllerError> in
                        return .single([])
                    }
                    |> mapToSignal { messages -> Signal<ShareControllerExternalStatus, ShareControllerError> in
                        let resultSignals = peerIds.map({ peerId in
                            return enqueueMessages(account: account.context.account, peerId: peerId, messages: messages.map { $0.message })
                            |> castError(ShareControllerError.self)
                            |> mapToSignal { _ -> Signal<ShareControllerExternalStatus, ShareControllerError> in
                                return .complete()
                            }
                        })
                        return combineLatest(resultSignals)
                        |> mapToSignal { _ -> Signal<ShareControllerExternalStatus, ShareControllerError> in
                            return .complete()
                        }
                        |> then(.single(ShareControllerExternalStatus.done))
                    }
                }), showInChat: nil, externalShare: false)), in: .window(.root))
            }
            completion()
        })
        parentController.push(camera)
    }
    
    public func openAppIcon() {
        guard let rootTabController = self.rootTabController else {
            return
        }
        
        self.popToRoot(animated: false)
        
        if let index = rootTabController.controllers.firstIndex(where: { $0 === self.accountSettingsController }) {
            rootTabController.selectedIndex = index
        }
        
        let themeController = themeSettingsController(context: self.context, focusOnItemTag: .icon)
        var controllers: [UIViewController] = Array(self.viewControllers.prefix(1))
        controllers.append(themeController)
        self.setViewControllers(controllers, animated: true)
    }
    
    @discardableResult
    public func openStoryCamera(mode: StoryCameraMode, customTarget: Stories.PendingTarget?, resumeLiveStream: Bool, transitionIn: StoryCameraTransitionIn?, transitionedIn: @escaping () -> Void, transitionOut: @escaping (Stories.PendingTarget?, Bool) -> StoryCameraTransitionOut?) -> StoryCameraTransitionInCoordinator? {
        guard let controller = self.viewControllers.last as? ViewController else {
            return nil
        }
        controller.view.endEditing(true)
        
        let context = self.context
        
        let externalState = MediaEditorTransitionOutExternalState(
            storyTarget: nil,
            isForcedTarget: customTarget != nil,
            isPeerArchived: false,
            transitionOut: nil
        )
        
        let mediaEditorCustomTarget = customTarget.flatMap { value -> EnginePeer.Id? in
            switch value {
            case .myStories:
                return nil
            case let .peer(id):
                return id
            case let .botPreview(id, _):
                return id
            }
        }
        
        let cameraMode: CameraScreenImpl.CameraMode
        switch mode {
        case .photo:
            cameraMode = .photo
        case .video:
            cameraMode = .video
        case .live:
            cameraMode = .live
        }
        
        var presentImpl: ((ViewController) -> Void)?
        var returnToCameraImpl: (() -> Void)?
        var makeEditorBottomHandoffImpl: (() -> CameraScreenEditorBottomHandoff?)?
        var editorReturnTargetsImpl: (() -> CameraScreenEditorReturnTargets?)?
        var resetCollageImpl: (() -> Void)?
        var dismissCameraImpl: (() -> Void)?
        var showDraftTooltipImpl: (() -> Void)?
        let cameraController = CameraScreenImpl(
            context: context,
            mode: .story,
            cameraMode: cameraMode,
            customTarget: mediaEditorCustomTarget,
            resumeLiveStream: resumeLiveStream,
            transitionIn: transitionIn.flatMap {
                if let sourceView = $0.sourceView {
                    return CameraScreenImpl.TransitionIn(
                        sourceView: sourceView,
                        sourceRect: $0.sourceRect,
                        sourceCornerRadius: $0.sourceCornerRadius,
                        useFillAnimation: $0.useFillAnimation
                    )
                } else {
                    return nil
                }
            },
            transitionOut: { finished in
                if let transitionOut = (externalState.transitionOut ?? transitionOut)(finished ? externalState.storyTarget : nil, externalState.isPeerArchived), let destinationView = transitionOut.destinationView {
                    return CameraScreenImpl.TransitionOut(
                        destinationView: destinationView,
                        destinationRect: transitionOut.destinationRect,
                        destinationCornerRadius: transitionOut.destinationCornerRadius,
                        completion: transitionOut.completion
                    )
                } else {
                    return nil
                }
            },
            completion: { [weak self] result, resultTransition, storyRemainingCount, dismissed in
                let subject: Signal<MediaEditorScreenImpl.Subject?, NoError> = result
                |> map { value -> MediaEditorScreenImpl.Subject? in
                    func editorPIPPosition(_ position: CameraScreenImpl.PIPPosition) -> MediaEditorScreenImpl.PIPPosition {
                        switch position {
                        case .topLeft:
                            return .topLeft
                        case .topRight:
                            return .topRight
                        case .bottomLeft:
                            return .bottomLeft
                        case .bottomRight:
                            return .bottomRight
                        }
                    }
                    switch value {
                    case .pendingImage:
                        return nil
                    case let .image(image):
                        return .image(image: image.image, dimensions: PixelDimensions(image.image.size), additionalImage: image.additionalImage, additionalImagePosition: editorPIPPosition(image.additionalImagePosition), fromCamera: true)
                    case let .video(video):
                        return .video(videoPath: video.videoPath, thumbnail: video.coverImage, mirror: video.mirror, additionalVideoPath: video.additionalVideoPath, additionalThumbnail: video.additionalCoverImage, dimensions: video.dimensions, duration: video.duration, videoPositionChanges: video.positionChangeTimestamps, additionalVideoPosition: editorPIPPosition(video.additionalVideoPosition), fromCamera: true)
                    case let .videoCollage(collage):
                        func editorCollageItem(_ item: CameraScreenImpl.Result.VideoCollage.Item) -> MediaEditorScreenImpl.Subject.VideoCollageItem {
                            let content: MediaEditorScreenImpl.Subject.VideoCollageItem.Content
                            switch item.content {
                            case let .image(image):
                                content = .image(image)
                            case let .video(path, duration):
                                content = .video(path, duration)
                            case let .asset(asset):
                                content = .asset(asset)
                            }
                            return MediaEditorScreenImpl.Subject.VideoCollageItem(
                                content: content,
                                frame: item.frame,
                                contentScale: item.contentScale,
                                contentOffset: item.contentOffset
                            )
                        }
                        return .videoCollage(items: collage.items.map { editorCollageItem($0) })
                    case let .collage(collage):
                        return .collage(collage)
                    case let .asset(asset):
                        return .asset(asset)
                    case let .draft(draft):
                        return .draft(draft, nil)
                    case let .assets(assets):
                        return .multiple(assets.map { .asset($0) })
                    }
                }
                
                var transitionIn: MediaEditorScreenImpl.TransitionIn?
                if let resultTransition, let sourceView = resultTransition.sourceView {
                    transitionIn = .gallery(
                        MediaEditorScreenImpl.TransitionIn.GalleryTransitionIn(
                            sourceView: sourceView,
                            sourceRect: resultTransition.sourceRect,
                            sourceImage: resultTransition.sourceImage
                        )
                    )
                } else {
                    transitionIn = .camera
                }
                let cameraBottomHandoff = transitionIn.flatMap { transitionIn -> CameraScreenEditorBottomHandoff? in
                    if case .camera = transitionIn {
                        return makeEditorBottomHandoffImpl?()
                    }
                    return nil
                }
                
                let controller = MediaEditorScreenImpl(
                    context: context,
                    mode: .storyEditor(remainingCount: storyRemainingCount ?? 1),
                    subject: subject,
                    customTarget: mediaEditorCustomTarget,
                    transitionIn: transitionIn,
                    transitionOut: { finished, isNew in
                        if finished, let transitionOut = (externalState.transitionOut ?? transitionOut)(externalState.storyTarget, false), let destinationView = transitionOut.destinationView {
                            return MediaEditorScreenImpl.TransitionOut(
                                destinationView: destinationView,
                                destinationRect: transitionOut.destinationRect,
                                destinationCornerRadius: transitionOut.destinationCornerRadius,
                                completion: transitionOut.completion
                            )
                        } else if !finished, let resultTransition, let (destinationView, destinationRect) = resultTransition.transitionOut(isNew) {
                            return MediaEditorScreenImpl.TransitionOut(
                                destinationView: destinationView,
                                destinationRect: destinationRect,
                                destinationCornerRadius: 0.0,
                                completion: nil
                            )
                        } else {
                            return nil
                        }
                    }, completion: { [weak self] results, commit in
                        guard let self else {
                            dismissCameraImpl?()
                            commit({})
                            return
                        }
                        
                        if let customTarget, case .botPreview = customTarget {
                            externalState.storyTarget = customTarget
                            self.proceedWithStoryUpload(target: customTarget, results: results, existingMedia: nil, forwardInfo: nil, externalState: externalState, commit: commit)
                            
                            dismissCameraImpl?()
                            return
                         } else {
                             let target: Stories.PendingTarget
                             let targetPeerId: EnginePeer.Id
                             if let customTarget, case let .peer(id) = customTarget {
                                 target = .peer(id)
                                 targetPeerId = id
                             } else {
                                 if let sendAsPeerId = results.first?.options.sendAsPeerId {
                                     target = .peer(sendAsPeerId)
                                     targetPeerId = sendAsPeerId
                                 } else {
                                     target = .myStories
                                     targetPeerId = context.account.peerId
                                 }
                             }
                             externalState.storyTarget = target
                             
                             let _ = (self.context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: targetPeerId))
                             |> deliverOnMainQueue).startStandalone(next: { [weak self] peer in
                                guard let self, let peer else {
                                    return
                                }
                                 
                                if case let .user(user) = peer {
                                    externalState.isPeerArchived = user.storiesHidden ?? false
                                } else if case let .channel(channel) = peer {
                                    externalState.isPeerArchived = channel.storiesHidden ?? false
                                }
                                 
                                 self.proceedWithStoryUpload(target: target, results: results, existingMedia: nil, forwardInfo: nil, externalState: externalState, commit: commit)
                                
                                dismissCameraImpl?()
                            })
                        }
                    } as ([MediaEditorScreenImpl.Result], @escaping (@escaping () -> Void) -> Void) -> Void
                )
                controller.collageDraftSaved = {
                    resetCollageImpl?()
                }
                if let cameraBottomHandoff {
                    controller.cameraBottomHandoff = mediaEditorBottomControlsHandoff(cameraBottomHandoff)
                    controller.cameraBottomHandBack = {
                        return editorReturnTargetsImpl?().flatMap(mediaEditorBottomControlsHandBack)
                    }
                    controller.cameraPreviewFrame = cameraBottomHandoff.previewFrame
                    controller.cameraReturnPreviewFrame = {
                        return editorReturnTargetsImpl?()?.previewFrame
                    }
                }
                controller.cancelled = { showDraftTooltip in
                    if showDraftTooltip {
                        showDraftTooltipImpl?()
                    }
                    returnToCameraImpl?()
                }
                controller.dismissed = {
                    dismissed()
                }
                presentImpl?(controller)
            }
        )
        cameraController.transitionedIn = transitionedIn
        controller.push(cameraController)
        presentImpl = { [weak cameraController] c in
            if let navigationController = cameraController?.navigationController as? NavigationController {
                var controllers = navigationController.viewControllers
                controllers.append(c)
                navigationController.setViewControllers(controllers, animated: false)
            }
        }
        dismissCameraImpl = { [weak cameraController] in
            cameraController?.dismiss(animated: false)
        }
        makeEditorBottomHandoffImpl = { [weak cameraController] in
            return cameraController?.makeEditorBottomHandoff()
        }
        editorReturnTargetsImpl = { [weak cameraController] in
            return cameraController?.editorReturnTargets()
        }
        returnToCameraImpl = { [weak cameraController] in
            if let cameraController {
                cameraController.returnFromEditor()
            }
        }
        resetCollageImpl = { [weak cameraController] in
            cameraController?.resetCollage()
        }
        showDraftTooltipImpl = { [weak cameraController] in
            if let cameraController {
                cameraController.presentDraftTooltip()
            }
        }
        return StoryCameraTransitionInCoordinator(
            animateIn: { [weak cameraController] in
                if let cameraController {
                    if transitionIn?.useFillAnimation == true {
                        cameraController.animateIn()
                    } else {
                        cameraController.updateTransitionProgress(0.0, transition: .immediate)
                        cameraController.completeWithTransitionProgress(1.0, velocity: 0.0, dismissing: false)
                    }
                }
            },
            updateTransitionProgress: { [weak cameraController] transitionFraction in
                if let cameraController {
                    cameraController.updateTransitionProgress(transitionFraction, transition: .immediate)
                }
            },
            completeWithTransitionProgressAndVelocity: { [weak cameraController] transitionFraction, velocity in
                if let cameraController {
                    cameraController.completeWithTransitionProgress(transitionFraction, velocity: velocity, dismissing: false)
                }
            })
    }
    
    public func proceedWithStoryUpload(target: Stories.PendingTarget, results: [MediaEditorScreenResult], existingMedia: EngineMedia?, forwardInfo: Stories.PendingForwardInfo?, externalState: MediaEditorTransitionOutExternalState, commit: @escaping (@escaping () -> Void) -> Void) {
        guard let results = results as? [MediaEditorScreenImpl.Result] else {
            return
        }
        let context = self.context
        let targetPeerId: EnginePeer.Id?
        switch target {
        case let .peer(peerId):
            targetPeerId = peerId
        case .myStories:
            targetPeerId = context.account.peerId
        case .botPreview:
            targetPeerId = nil
        }
        
        let folders: [Int64] = results.first?.options.folderIds ?? []

        if let rootTabController = self.rootTabController {
            if let index = rootTabController.controllers.firstIndex(where: { $0 is ChatListController}) {
                rootTabController.selectedIndex = index
            }
            if forwardInfo != nil {
                var viewControllers = self.viewControllers
                var dismissNext = false
                var range: Range<Int>?
                for i in (0 ..< viewControllers.count).reversed() {
                    let controller = viewControllers[i]
                    if controller is MediaEditorScreen {
                        dismissNext = true
                    }
                    if dismissNext {
                        if controller !== self.rootTabController {
                            if let current = range {
                                range = current.lowerBound - 1 ..< current.upperBound
                            } else {
                                range = i ..< i
                            }
                        } else {
                            break
                        }
                    }
                }
                if let range {
                    viewControllers.removeSubrange(range)
                    self.setViewControllers(viewControllers, animated: false)
                }
            } else if self.viewControllers.contains(where: { $0 is PeerInfoStoryGridScreen }) {
                var viewControllers: [UIViewController] = []
                for i in (0 ..< self.viewControllers.count) {
                    let controller = self.viewControllers[i]
                    if i == 0 {
                        viewControllers.append(controller)
                    } else if controller is MediaEditorScreen {
                        viewControllers.append(controller)
                    } else if controller is ShareWithPeersScreen {
                        viewControllers.append(controller)
                    }
                }
                self.setViewControllers(viewControllers, animated: false)
            }
        }
        
        let completionImpl: () -> Void = { [weak self] in
            guard let self else {
                return
            }
            
            var chatListController: ChatListController?
            
            if externalState.isPeerArchived {
                var viewControllers = self.viewControllers
                
                let archiveController = context.sharedContext.makeChatListController(context: context, location: .chatList(groupId: .archive), controlsHistoryPreload: false, hideNetworkActivityStatus: false, previewing: false, enableDebugActions: false, isSideList: false)
                if !externalState.isForcedTarget {
                    externalState.transitionOut = archiveController.storyCameraTransitionOut()
                }
                chatListController = archiveController
                viewControllers.insert(archiveController, at: 1)
                self.setViewControllers(viewControllers, animated: false)
            } else {
                chatListController = self.chatListController
                if !externalState.isForcedTarget {
                    externalState.transitionOut = chatListController?.storyCameraTransitionOut()
                }
            }
             
            if let chatListController {
                let _ = (chatListController.hasPendingStories
                |> filter { $0 }
                |> take(1)
                |> timeout(externalState.isPeerArchived ? 0.5 : 0.25, queue: .mainQueue(), alternate: .single(true))
                |> deliverOnMainQueue).startStandalone(completed: { [weak chatListController] in
                    guard let chatListController else {
                        return
                    }
                    
                    if let targetPeerId {
                        chatListController.scrollToStories(peerId: targetPeerId)
                    }
                    Queue.mainQueue().justDispatch {
                        commit({})
                    }
                })
            } else {
                Queue.mainQueue().justDispatch {
                    commit({})
                }
            }
        }
        
        if self.chatListController != nil {
            var index: Int32 = 0
            let groupingId = Int32.random(in: 2000000 ..< Int32.max)
            for result in results {
                var media: EngineStoryInputMedia?
                
                if let mediaResult = result.media {
                    switch mediaResult {
                    case let .image(image, dimensions):
                        let tempFile = EngineTempBox.shared.tempFile(fileName: "file")
                        defer {
                            EngineTempBox.shared.dispose(tempFile)
                        }
                        if let imageData = compressImageToJPEG(image, quality: Float(SGSimpleSettings.shared.outgoingPhotoQuality) / 100.0, tempFilePath: tempFile.path) {
                            media = .image(dimensions: dimensions, data: imageData, stickers: result.stickers)
                        }
                    case let .video(content, firstFrameImage, values, duration, dimensions):
                        let adjustments: VideoMediaResourceAdjustments
                        if let valuesData = try? JSONEncoder().encode(values) {
                            let data = EngineMemoryBuffer(data: valuesData)
                            let digest = EngineMemoryBuffer(data: data.md5Digest())
                            adjustments = VideoMediaResourceAdjustments(data: data, digest: digest, isStory: true)
                            
                            let resource: TelegramMediaResource
                            switch content {
                            case let .imageFile(path):
                                resource = LocalFileVideoMediaResource(randomId: Int64.random(in: .min ... .max), path: path, adjustments: adjustments)
                            case let .videoFile(path):
                                resource = LocalFileVideoMediaResource(randomId: Int64.random(in: .min ... .max), path: path, adjustments: adjustments)
                            case let .asset(localIdentifier):
                                resource = VideoLibraryMediaResource(localIdentifier: localIdentifier, conversion: .compress(adjustments))
                            }
                            let tempFile = EngineTempBox.shared.tempFile(fileName: "file")
                            defer {
                                EngineTempBox.shared.dispose(tempFile)
                            }
                            let imageData = firstFrameImage.flatMap { compressImageToJPEG($0, quality: Float(SGSimpleSettings.shared.outgoingPhotoQuality) / 100.0, tempFilePath: tempFile.path) }
                            let firstFrameFile = imageData.flatMap { data -> EngineTempBoxFile? in
                                let file = EngineTempBox.shared.tempFile(fileName: "image.jpg")
                                if let _ = try? data.write(to: URL(fileURLWithPath: file.path)) {
                                    return file
                                } else {
                                    return nil
                                }
                            }
                            
                            var coverTime: Double?
                            if let coverImageTimestamp = values.coverImageTimestamp {
                                if let trimRange = values.videoTrimRange {
                                    coverTime = min(duration, coverImageTimestamp - trimRange.lowerBound)
                                } else {
                                    coverTime = min(duration, coverImageTimestamp)
                                }
                            }
                            
                            media = .video(dimensions: dimensions, duration: duration, resource: resource, firstFrameFile: firstFrameFile, stickers: result.stickers, coverTime: coverTime)
                        }
                    default:
                        break
                    }
                } else if let existingMedia {
                    media = .existing(media: existingMedia._asMedia())
                }
                
                if let media {
                    #if DEBUG
                    if !"".isEmpty {
                        let _ = context.engine.messages.beginStoryLivestream(peerId: context.account.peerId, rtmp: true, privacy: result.options.privacy, isForwardingDisabled: false, messagesEnabled: true, sendPaidMessageStars: 0).startStandalone()
                    }
                    #endif
                    
                    let _ = (context.engine.messages.uploadStory(
                        target: target,
                        media: media,
                        mediaAreas: result.mediaAreas,
                        text: result.caption.string,
                        entities: generateChatInputTextEntities(result.caption),
                        pin: result.options.pin,
                        privacy: result.options.privacy,
                        isForwardingDisabled: result.options.isForwardingDisabled,
                        period: result.options.timeout,
                        randomId: result.randomId,
                        forwardInfo: forwardInfo,
                        folders: folders,
                        music: result.music,
                        uploadInfo: results.count > 1 ? StoryUploadInfo(groupingId: groupingId, index: index, total: Int32(results.count)) : nil
                    )
                    |> deliverOnMainQueue).startStandalone(next: { stableId in
                        moveStorySource(engine: context.engine, peerId: context.account.peerId, from: result.randomId, to: Int64(stableId))
                    })
                }
                index += 1
            }
            completionImpl()
        }
    }
    
    public func openChats() {
        guard let rootTabController = self.rootTabController else {
            return
        }
        
        self.popToRoot(animated: false)
    
        if let index = rootTabController.controllers.firstIndex(where: { $0 is ChatListController }) {
            rootTabController.selectedIndex = index
        }
    }
    
    public func openContacts() {
        if AyuAndroidUI.isEnabled {
            self.popToRoot(animated: false)
            let contactsController = ContactsController(context: self.context, mode: .navigation)
            self.pushedContactsController = contactsController
            self.pushViewController(contactsController)
            return
        }
        guard let rootTabController = self.rootTabController else {
            return
        }
        
        self.popToRoot(animated: false)
    
        if let index = rootTabController.controllers.firstIndex(where: { $0 is ContactsController }) {
            rootTabController.selectedIndex = index
            return
        }
        
        if let index = rootTabController.controllers.firstIndex(where: { $0 === self.accountSettingsController }) {
            rootTabController.selectedIndex = index
        }
        let contactsController = ContactsController(context: self.context, mode: .navigation)
        self.pushedContactsController = contactsController
        self.pushViewController(contactsController)
    }
        
    public func openSettings(edit: Bool) {
        if AyuAndroidUI.isEnabled {
            self.popToRoot(animated: false)
            self.handleAyuAndroidDrawerAction(.settings)
            return
        }
        guard let rootTabController = self.rootTabController else {
            return
        }
        
        self.popToRoot(animated: false)
    
        if let index = rootTabController.controllers.firstIndex(where: { $0 === self.accountSettingsController }) {
            rootTabController.selectedIndex = index
        }
        
        if edit {
            self.accountSettingsController?.activateEdit()
        }
    }
    
    public func openBirthdaySetup() {
        self.accountSettingsController?.openBirthdaySetup()
    }
    
    public func openPhotoSetup(completedWithUploadingImage: @escaping (UIImage, Signal<PeerInfoAvatarUploadStatus, NoError>) -> UIView?) {
        self.accountSettingsController?.openAvatarSetup(completedWithUploadingImage: completedWithUploadingImage)
    }
    
    public func openAvatars() {
        if let accountSettingsController = self.accountSettingsController {
            self.rootTabController?.updateControllerLayout(controller: accountSettingsController)
            accountSettingsController.openAvatars()
        }
    }
    
    public func startNewCall() {
        self.callListController?.tabBarActivateSearch()
    }
}

#if SWIFT_PACKAGE
extension MediaEditorScreenImpl.Result: MediaEditorScreenResult {
    public var target: Stories.PendingTarget {
        if let sendAsPeerId = self.options.sendAsPeerId {
            return .peer(sendAsPeerId)
        } else {
            return .myStories
        }
    }
}
#else
extension MediaEditorScreenImpl.Result: @retroactive MediaEditorScreenResult {
    public var target: Stories.PendingTarget {
        if let sendAsPeerId = self.options.sendAsPeerId {
            return .peer(sendAsPeerId)
        } else {
            return .myStories
        }
    }
}
#endif


/// An in-app accessory. It never uses the sensor cutout or a separate window.
private final class SkygramActivityCapsule: UIButton {
    private let live: SkygramLiveStatus
    private weak var context: AccountContext?
    private let lockState = MetaDisposable()
    private var unlocked = false
    private let fetch = MetaDisposable()
    private var fetching = false
    private var activeDownloads = 0
    private var clock: Foundation.Timer?
    private var top: CGFloat = 0
    private var availableWidth: CGFloat = 0
    private var expanded = false
    private var dismissed = false
    private var lastKind = ""
    private var foreground = UIApplication.shared.applicationState == .active
    private let symbol = UIImageView()
    private let summaryLabel = UILabel()
    private let disclosure = UIImageView(image: UIImage(systemName: "chevron.down"))
    private let detailLabels = (0..<4).map { _ in UILabel() }
    private var lastLayout: CGRect = .zero

    init(context: AccountContext) {
        self.context = context
        self.live = SkygramLiveStatus.status(context.account.id.int64)
        super.init(frame: .zero)
        backgroundColor = .black
        layer.cornerCurve = .continuous
        layer.borderWidth = 1 / UIScreen.main.scale
        layer.borderColor = UIColor.white.withAlphaComponent(0.25).cgColor
        symbol.contentMode = .scaleAspectFit
        disclosure.contentMode = .scaleAspectFit
        disclosure.tintColor = .lightGray
        addSubview(symbol)
        addSubview(disclosure)
        for label in [summaryLabel] + detailLabels {
            label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
            label.textColor = .white
            label.lineBreakMode = .byTruncatingTail
            label.isAccessibilityElement = false
            addSubview(label)
        }
        isAccessibilityElement = true
        clipsToBounds = true
        isHidden = true
        addTarget(self, action: #selector(pressed), for: .touchUpInside)
        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(hideActivity))
        swipe.direction = .up
        addGestureRecognizer(swipe)
        addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(toggleTrack(_:))))
        lockState.set((context.sharedContext.appLockContext.isPasscodeLocked
        |> deliverOnMainQueue).start(next: { [weak self] locked in
            self?.unlocked = !locked
            self?.render()
        }))
        let center = NotificationCenter.default
        for name in [SkygramLiveStatus.changed, DesignStyle.didChange, UIApplication.willResignActiveNotification, UIApplication.didBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(changed(_:)), name: name, object: nil)
        }
    }

    required init?(coder: NSCoder) { fatalError() }
    deinit { lockState.dispose(); fetch.dispose(); clock?.invalidate() }

    func attach(to parent: UIView, layout: ContainerViewLayout) {
        availableWidth = layout.size.width
        top = max(layout.safeInsets.top, layout.statusBarHeight ?? 0) + 48
        if superview !== parent { parent.addSubview(self) }
        render()
    }

    @objc private func changed(_ note: Notification) {
        if note.name == UIApplication.willResignActiveNotification { foreground = false }
        if note.name == UIApplication.didBecomeActiveNotification { foreground = true }
        if note.name == SkygramLiveStatus.changed && (note.object as? SkygramLiveStatus) !== live { return }
        render()
    }

    @objc private func pressed() {
        SkygramTapSound.play()
        expanded.toggle()
        render()
    }

    @objc private func toggleTrack(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began && !live.title.isEmpty && live.recordedSince == nil { live.toggle?() }
    }

    @objc private func hideActivity() {
        dismissed = true
        render()
    }

    private func render() {
        let enabled = foreground && unlocked && SkygramDetail.islandActivities.enabled && availableWidth > 100
        if enabled != fetching {
            fetching = enabled
            if enabled, let manager = context?.fetchManager as? FetchManagerImpl {
                fetch.set((manager.entriesSummary |> deliverOnMainQueue).start(next: { [weak self] entries in
                    self?.activeDownloads = entries.filter { !$0.isPaused }.count
                    self?.render()
                }))
            } else {
                fetch.set(nil)
                activeDownloads = 0
            }
        }
        let ru = context?.sharedContext.currentPresentationData.with { $0.strings.baseLanguageCode.hasPrefix("ru") } ?? false
        let now = Date()
        func time(_ seconds: TimeInterval) -> String {
            let value = Int(max(0, seconds))
            return String(format: "%02d:%02d", value / 60, value % 60)
        }
        var rows: [(String, String, String)] = []
        if let since = live.recordedSince {
            rows.append(("record", time(now.timeIntervalSince(since)), ru ? "Запись" : "Recording"))
        }
        let count = activeDownloads + live.downloads
        if count > 0 { rows.append(("download", String(count), ru ? "Загрузки" : "Downloads")) }
        if let end = live.deadline, end > now {
            rows.append(("timer", time(ceil(end.timeIntervalSince(now))), ru ? "Таймер сна" : "Sleep timer"))
        } else if live.endOfTrack {
            rows.append(("timer", "♫", ru ? "До конца трека" : "End of track"))
        }
        if !live.title.isEmpty {
            rows.append(("music", live.playing ? (ru ? "Играет" : "Playing") : (ru ? "Пауза" : "Paused"), SkygramDetail.islandPrivate.enabled ? (ru ? "Музыка" : "Music") : live.title))
        }
        let kind = rows.first?.0 ?? ""
        if kind != lastKind || !enabled {
            expanded = false
            dismissed = false
            lastKind = kind
        }
        let visible = enabled && !dismissed && !rows.isEmpty
        if visible && (live.recordedSince != nil || live.deadline != nil) {
            if clock == nil {
                clock = Foundation.Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.render() }
            }
        } else {
            clock?.invalidate()
            clock = nil
        }
        guard visible, let first = rows.first else {
            isHidden = true
            layer.removeAllAnimations()
            lastLayout = .zero
            summaryLabel.text = nil
            detailLabels.forEach { $0.text = nil }
            accessibilityHint = nil
            accessibilityLabel = nil
            return
        }
        let full = rows.map { $0.2 + ", " + $0.1 }.joined(separator: ". ")
        accessibilityLabel = full
        accessibilityValue = expanded ? (ru ? "Развёрнуто" : "Expanded") : (ru ? "Свёрнуто" : "Collapsed")
        let canToggle = !live.title.isEmpty && live.recordedSince == nil
        accessibilityHint = (ru ? "Нажмите, чтобы изменить размер. Смахните вверх, чтобы скрыть." : "Tap to resize. Swipe up to hide.") + (canToggle ? (ru ? " Удерживайте для управления музыкой." : " Hold to control playback.") : "")
        let icon: String
        switch kind {
        case "record": icon = "mic.fill"; symbol.tintColor = .systemRed
        case "download": icon = "arrow.down.circle.fill"; symbol.tintColor = .systemTeal
        case "timer": icon = "moon.fill"; symbol.tintColor = .systemOrange
        default: icon = live.playing ? "waveform" : "pause.fill"; symbol.tintColor = .systemGreen
        }
        symbol.image = UIImage(systemName: icon)
        let short = first.1 + (rows.count > 1 ? "  +\(rows.count - 1)" : "")
        summaryLabel.text = expanded ? first.2 : short
        let compactWidth = ceil((short as NSString).size(withAttributes: [.font: summaryLabel.font as Any]).width) + 66
        let height: CGFloat = expanded ? CGFloat(26 * rows.count + 24) : 34
        let width: CGFloat = min(availableWidth - 32, expanded ? 324 : max(100, compactWidth))
        let target = CGRect(x: floor((availableWidth - width) / 2), y: top, width: width, height: height)
        let entering = isHidden
        if entering || lastLayout != target { superview?.bringSubviewToFront(self) }
        isHidden = false
        let animate = !UIAccessibility.isReduceMotionEnabled && SkygramStyledSurface.motion.enabled && context?.sharedContext.currentPresentationData.with({ $0.reduceMotion }) != true
        if entering {
            frame = animate ? CGRect(x: target.midX - 40, y: top - 28, width: 80, height: 24) : target
            alpha = animate ? 0 : 1
        }
        for (index, label) in detailLabels.enumerated() {
            label.isHidden = !expanded || index >= rows.count
            if label.isHidden { label.text = nil; continue }
            let row = rows[index]
            label.text = index == 0 ? row.1 : row.1 + "   " + row.2
            label.textAlignment = index == 0 ? .right : .left
            label.textColor = index == 0 ? symbol.tintColor : .lightGray
        }
        guard entering || lastLayout != target else { return }
        lastLayout = target
        let expanded = self.expanded
        UIView.animate(withDuration: animate ? 0.32 : 0, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.frame = target
            self.alpha = 1
            self.layer.cornerRadius = min(height / 2, 24)
            let y: CGFloat = expanded ? 12 : 5
            self.symbol.frame = CGRect(x: 12, y: y + 3, width: 18, height: 18)
            self.disclosure.bounds = CGRect(x: 0, y: 0, width: 11, height: 11)
            self.disclosure.center = CGPoint(x: width - 18, y: y + 12)
            self.disclosure.transform = expanded ? CGAffineTransform(rotationAngle: .pi) : .identity
            self.summaryLabel.frame = CGRect(x: 37, y: y, width: max(0, width - (expanded ? 146 : 64)), height: 24)
            for (index, label) in self.detailLabels.enumerated() {
                let left: CGFloat = index == 0 ? max(37, width - 106) : 37
                label.frame = CGRect(x: left, y: y + CGFloat(index * 26), width: max(0, width - left - 32), height: 24)
            }
        }
    }
}
