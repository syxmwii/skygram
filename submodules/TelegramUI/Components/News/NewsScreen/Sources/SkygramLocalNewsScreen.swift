import Foundation
import UIKit
import AsyncDisplayKit
import Display
import ComponentFlow
import ComponentDisplayAdapters
import SideColumnLayout
import SearchUI
import UndoUI
import ContextUI
import Pasteboard
import SwiftSignalKit
import AccountContext
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import SearchBarNode
import CoreList
import CoreListComponentHost
import NewsFeedComponents
import NewsFeedSupport
import SGSimpleSettings

// This screen reads the account's existing channel previews. It does not create
// a server feed context or report recommendation events.
public final class SkygramLocalNewsScreen: ViewController {
    public override func tabBarActivateSearch() {
        if searching { search.activate() } else { newsHeader.activateSearch?() }
    }

    public var switchFeedSource: (() -> Void)?
    private let context: AccountContext
    private let newsHeader = NewsHeaderView()
    private var searching = false
    private var unreadOnly = false
    private var feedMode: NewsFeedDisplayMode = .compact
    private var expandedPosts = Set<AnyHashable>()
    private var accountPeer: EnginePeer?

    override public var navigationBarTransitionSource: NavigationBarTransitionSource? {
        return isNodeLoaded ? newsHeader : nil
    }

    private let list = NewsFeedListView()
    private let search: SearchBarNode
    private let reveals = NewsSpoilerReveals()
    private var data: PresentationData
    private var newsLayout: ContainerViewLayout?
    private var subscriptions: Disposable?
    private var observers: [NSObjectProtocol] = []
    private var channels: [EngineChatList.Item] = []
    private var loading = true
    private let chatLimit = ValuePromise<Int>(500, ignoreRepeated: true)
    private var nextCount: Int?
    private var skeleton: (width: CGFloat, row: NewsSkeletonModelRow)?

    private var pages: [EnginePeer.Id: LocalNewsPage] = [:]
    private var fetching = false
    private var failed = false
    private var visible = false
    private var initialFetch = false
    private let requests = MetaDisposable()
    private let refresh = NewsRefreshController()
    private var selectedFolder: String?
    private var folderKey: String { "Skygram.News.Folder.\(context.account.id.int64)" }
    private var positionKey: String { "Skygram.News.Position.\(context.account.id.int64).\(selectedFolder ?? "all").\(unreadOnly)" }
    private var rowIdentities: [String] = []
    private var pendingAnchor: String?

    private func rememberPosition() {
        guard !searching, !rowIdentities.isEmpty, pendingAnchor == nil else { return }
        if list.isAtTopEdge {
            UserDefaults.standard.removeObject(forKey: positionKey)
            return
        }
        let top = newsHeader.currentBottom
        if let row = list.visibleRowFrames(settled: true).first(where: { $0.frame.maxY > top && rowIdentities.indices.contains($0.index) }) {
            UserDefaults.standard.set(rowIdentities[row.index], forKey: positionKey)
        }
    }

    private func selectFolder(_ id: String?) {
        rememberPosition()
        selectedFolder = id
        UserDefaults.standard.set(id, forKey: folderKey)
        pendingAnchor = UserDefaults.standard.string(forKey: positionKey)
        render(reset: true)
        loadHistory(reload: false)
    }

    private var hiddenChannels = Set<Int64>()
    private var hiddenKey: String { "Skygram.News.Hidden.\(context.account.id.int64)" }

    override public func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        visible = true
        refresh.isScreenVisible = true
        beginHistoryIfNeeded()
    }

    override public func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        rememberPosition()
        visible = false
        refresh.isScreenVisible = false
    }

    private func beginHistoryIfNeeded() {
        guard visible, !initialFetch, !loading, !channels.isEmpty else { return }
        initialFetch = true
        loadHistory(reload: false)
    }

    // Expand the most recent gaps first. Only request a small batch, even for
    // accounts with hundreds of subscriptions. Never ask for excluded peers.
    private func targets(reload: Bool) -> [(id: EnginePeer.Id, cursor: Int32, date: Int32)] {
        let excluded = excludedPeers()
        var result: [(id: EnginePeer.Id, cursor: Int32, date: Int32)] = []
        for channel in channels {
            guard let id = channel.renderedPeer.peer?.id, !excluded.contains(id.toInt64()),
                  !unreadOnly || channel.readCounters?.isUnread == true else { continue }
            let page = pages[id]
            if !reload && page?.exhausted == true { continue }
            let latest = channel.messages.map(\.timestamp).max() ?? 0
            let date = reload ? latest : (page?.frontier ?? latest)
            result.append((id, reload ? 0 : (page?.cursor ?? 0), date))
        }
        return result.sorted { $0.date > $1.date }
    }

    private func loadHistory(reload: Bool) {
        guard !fetching else {
            if reload { refresh.fetchEnded(.nothing) }
            return
        }
        let batch = Array(targets(reload: reload).prefix(4))
        guard !batch.isEmpty else {
            if reload { refresh.fetchEnded(.nothing) }
            return
        }
        fetching = true
        failed = false
        render(reset: false)
        let signals = batch.map { target in
            context.engine.messages.ayuExportHistoryPage(peerId: target.id, offsetId: target.cursor, limit: 20)
            |> timeout(12.0, queue: .mainQueue(), alternate: .single(nil))
        }
        requests.set((combineLatest(signals) |> deliverOnMainQueue).start(next: { [weak self] results in
            guard let self else { return }
            self.fetching = false
            let excluded = self.excludedPeers()
            let active = Set(self.channels.compactMap { $0.renderedPeer.peer?.id })
            var inserted = 0
            for (target, result) in zip(batch, results) {
                guard active.contains(target.id), !excluded.contains(target.id.toInt64()) else { continue }
                guard let result else {
                    self.failed = true
                    continue
                }
                let valid = result.messages.filter { $0.id.peerId == target.id && $0.id.namespace == Namespaces.Message.Cloud }
                var page = self.pages[target.id] ?? LocalNewsPage()
                inserted += page.merge(valid, offset: target.cursor, total: result.totalCount)
                self.pages[target.id] = page
            }
            if reload { self.refresh.fetchEnded(inserted == 0 ? .nothing : .posts(inserted)) }
            self.render(reset: false)
        }))
    }

    private func configureRefresh() {
        refresh.selectedPage = { 0 }
        refresh.makeInput = { [weak self] _ in
            guard let self, let geometry = self.newsHeader.geometry else { return nil }
            return NewsRefreshInput(gap: self.list.pullDistance, isDragging: self.list.isDragging,
                atEdge: self.list.isAtTopEdge, canPull: !self.searching && !self.channels.isEmpty,
                islandFrame: geometry.island, restingSearchFieldTop: geometry.topRow.maxY + NewsHeaderMetrics.searchFieldGap,
                firstPostTop: self.list.firstRowFrame?.minY)
        }
        refresh.onBegin = { [weak self] _ in
            Queue.mainQueue().async { [weak self] in self?.loadHistory(reload: true) }
        }
        refresh.onHold = { [weak self] _, hold in self?.list.setRefreshHold(hold) }
        refresh.onPose = { [weak self] _, pose in
            guard let self else { return }
            self.newsHeader.segmentNode.updateRefreshDrop(pose: pose, theme: self.data.theme)
        }
        refresh.onRefreshEnded = { [weak self] _ in self?.updatePhysics() }
        list.onEdgeReached = { [weak self] edge in
            guard let self, case .bottom = edge, self.visible, !self.failed, self.list.isMoving, !self.list.isAtTopEdge else { return }
            Queue.mainQueue().async { [weak self] in self?.loadHistory(reload: false) }
        }
    }

    private func updatePhysics() {
        list.scrollsOnMainThread = newsFeedScrollsOnMainThread(current: list.scrollsOnMainThread, isDragging: list.isDragging, pullDistance: list.pullDistance, refreshIsIdle: refresh.refreshPage == nil, refreshHold: list.refreshHold, isMoving: list.isMoving)
    }

    private var pinch = NewsFeedPinchState()

    private func setMode(_ mode: NewsFeedDisplayMode) {
        let _ = updateNewsFeedSettingsInteractively(accountManager: context.sharedContext.accountManager, {
            $0.withUpdatedDisplayMode(mode)
        }).start()
    }

    @objc private func pinchNews(_ gesture: UIPinchGestureRecognizer) {
        guard !searching else { return }
        if gesture.state == .began {
            list.cancelContextGestures()
            refresh.detach()
            pinch = NewsFeedPinchState()
        } else if gesture.state == .changed {
            let progress = newsFeedPinchProgress(ratio: gesture.scale)
            if pinch.update(progress: progress) {
                let mode: NewsFeedDisplayMode = progress > 0 ? .expanded : .compact
                if mode != feedMode { setMode(mode) }
            }
        }
    }

    private func setHidden(_ ids: Set<Int64>) {
        hiddenChannels = ids
        UserDefaults.standard.set(Array(ids), forKey: hiddenKey)
        render(reset: false)
    }

    private func menuAction(_ title: String, _ icon: String, _ action: @escaping (SkygramLocalNewsScreen) -> Void) -> ContextMenuItem {
        return .action(ContextMenuActionItem(text: title, icon: { theme in
            generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/" + icon), color: theme.contextMenu.primaryColor)
        }, action: { [weak self] _, finish in
            finish(.default)
            Queue.mainQueue().after(0.25, { [weak self] in
                if let self { action(self) }
            })
        }))
    }

    override public func tabBarItemContextAction(sourceView: ContextExtractedContentContainingView, gesture: ContextGesture) {
        let strings = data.strings
        var items = [menuAction(strings.News_ReloadFeed, "Reload") { screen in
            screen.list.scrollToTop()
            screen.loadHistory(reload: true)
        }]
        let ru = strings.baseLanguageCode.hasPrefix("ru")
        if self.switchFeedSource != nil {
            items.append(menuAction(ru ? "Новости Telegram · Для вас" : "Telegram News · For You", "Channels") { $0.switchFeedSource?() })
        }
        let folders = SkygramLocalFolders.folders(account: context.account.id.int64).filter { !$0.isProtected }
        if !folders.isEmpty || selectedFolder != nil {
            items.append(.separator)
            items.append(menuAction(ru ? "Все подписки" : "All subscriptions", selectedFolder == nil ? "Check" : "Channels") { $0.selectFolder(nil) })
            for folder in folders {
                items.append(menuAction(folder.name, selectedFolder == folder.id ? "Check" : "Folder") { $0.selectFolder(folder.id) })
            }
        }
        if !hiddenChannels.isEmpty {
            let title = strings.baseLanguageCode.hasPrefix("ru") ? "Вернуть скрытые каналы в новости" : "Restore hidden news channels"
            items.append(menuAction(title, "Unmute") { $0.setHidden([]) })
        }
        let menu = makeContextController(presentationData: data, source: .reference(NewsTabBarContextReferenceContentSource(controller: self, sourceView: sourceView)), items: .single(ContextController.Items(content: .list(items))), recognizer: nil, gesture: gesture)
        context.sharedContext.mainWindow?.presentInGlobalOverlay(menu)
    }

    private func postMenu(row: UIView, gesture: ContextGesture, peer: EnginePeer, messages: [EngineMessage]) {
        guard let first = messages.first, let last = messages.last, case let .channel(channel) = peer,
              first.id.peerId == peer.id, !excludedPeers().contains(peer.id.toInt64()) else { return }
        let strings = data.strings
        var items: [ContextMenuItem] = []
        let ru = strings.baseLanguageCode.hasPrefix("ru")
        if let post = messages.first(where: { !$0.text.isEmpty }) {
            items.append(menuAction(ru ? "Перевести" : "Translate", "Translate") { screen in
                guard !screen.excludedPeers().contains(peer.id.toInt64()) else { return }
                let entities = post.attributes.compactMap { ($0 as? TextEntitiesMessageAttribute)?.entities }.first ?? []
                Task { @MainActor [weak screen] in
                    guard let screen else { return }
                    let controller = await screen.context.sharedContext.makeTextProcessingScreen(context: screen.context, theme: nil, mode: .translate(fromLanguage: nil, applyResult: nil), inputText: .plain(text: post.text, entities: entities), copyResult: nil, translateChat: nil)
                    guard screen.visible, !screen.excludedPeers().contains(peer.id.toInt64()) else { return }
                    controller.acceptsFocusWhenInOverlay = true
                    screen.present(controller, in: .window(.root))
                }
            })
        }
        if let post = messages.first(where: { $0.attributes.contains(where: { ($0 as? ReplyThreadMessageAttribute)?.commentsPeerId != nil }) }) {
            items.append(menuAction(ru ? "Комментарии" : "Comments", "Reply") { screen in
                guard !screen.excludedPeers().contains(peer.id.toInt64()) else { return }
                let _ = (screen.context.engine.messages.fetchChannelReplyThreadMessage(messageId: post.id, atMessageId: nil)
                |> deliverOnMainQueue).start(next: { [weak screen] thread in
                    guard let screen, screen.visible, !screen.excludedPeers().contains(peer.id.toInt64()),
                          let navigation = screen.navigationController as? NavigationController else { return }
                    screen.context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigation, context: screen.context, chatLocation: .replyThread(thread), keepStack: .always))
                }, error: { [weak screen] _ in screen?.open(peer, post.id) })
            })
        }
        if let reactions = first.attributes.compactMap({ ($0 as? ReactionsMessageAttribute)?.reactions }).first {
            let choices = reactions.compactMap { entry -> String? in
                guard case let .builtin(value) = entry.value, !entry.isSelected else { return nil }
                return value
            }
            if !choices.isEmpty {
                items.append(menuAction(ru ? "Реакция" : "React", "Reactions") { screen in
                    let sheet = ActionSheetController(presentationData: screen.data)
                    let buttons: [ActionSheetItem] = choices.prefix(8).map { value in
                        ActionSheetButtonItem(title: value, color: .accent, action: { [weak sheet, weak screen] in
                            sheet?.dismissAnimated()
                            guard let screen, !screen.excludedPeers().contains(peer.id.toInt64()) else { return }
                            screen.context.engine.messages.addMessageReactions(ids: [first.id], reactions: [.builtin(value)])
                        })
                    }
                    sheet.setItemGroups([ActionSheetItemGroup(items: buttons), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: strings.Common_Cancel, color: .accent, font: .bold, action: { [weak sheet] in sheet?.dismissAnimated() })])])
                    screen.present(sheet, in: .window(.root))
                })
            }
        }
        if !channel.flags.contains(.copyProtectionEnabled) && !messages.contains(where: { $0._asMessage().isCopyProtected() }) {
            items.append(menuAction(strings.Conversation_ContextMenuShare, "Forward") { screen in
                guard !screen.excludedPeers().contains(peer.id.toInt64()) else { return }
                let sheet = screen.context.sharedContext.makeShareScreen(context: screen.context, params: ShareControllerParams(subject: .messages(messages.map { $0._asMessage() }), showInChat: nil, externalShare: true, onMediaTimestampLinkCopied: { _ in }, externalShareStarted: {}))
                sheet.acceptsFocusWhenInOverlay = true
                screen.present(sheet, in: .window(.root))
            })
            items.append(menuAction(strings.Conversation_ContextMenuCopyLink, "Link") { screen in
                let _ = (screen.context.engine.messages.exportMessageLink(peerId: peer.id, messageId: first.id)
                |> deliverOnMainQueue).start(next: { [weak screen] link in
                    guard let screen, !screen.excludedPeers().contains(peer.id.toInt64()), let link else { return }
                    storeMessageTextInPasteboard(link, entities: nil)
                    screen.present(UndoOverlayController(presentationData: screen.data, content: .linkCopied(title: nil, text: strings.Conversation_LinkCopied), elevatedLayout: false, animateInAsReplacement: false, action: { _ in false }), in: .window(.root))
                })
            })
        }
        if channels.contains(where: { $0.renderedPeer.peer?.id == peer.id && $0.readCounters?.isUnread == true }) {
            let title = strings.baseLanguageCode.hasPrefix("ru") ? "Прочитать до этого поста" : "Mark read through this post"
            items.append(menuAction(title, "MarkAsRead") { screen in
                guard !screen.excludedPeers().contains(peer.id.toInt64()) else { return }
                let _ = screen.context.engine.messages.applyMaxReadIndexInteractively(index: last.index).start()
            })
        }
        let hide = strings.baseLanguageCode.hasPrefix("ru") ? "Скрыть канал из новостей" : "Hide channel from news"
        items.append(menuAction(hide, "Mute") { screen in
            screen.setHidden(screen.hiddenChannels.union([peer.id.toInt64()]))
        })
        let menu = makeContextController(presentationData: data, source: .reference(NewsAdBadgeReferenceContentSource(sourceView: row)), items: .single(ContextController.Items(content: .list(items))), recognizer: nil, gesture: gesture)
        context.sharedContext.mainWindow?.presentInGlobalOverlay(menu)
    }

    public init(context: AccountContext) {
        self.context = context
        let data = context.sharedContext.currentPresentationData.with { $0 }
        self.data = data
        search = SearchBarNode(theme: SearchBarNodeTheme(theme: data.theme, hasBackground: false, hasSeparator: false), presentationTheme: data.theme, strings: data.strings, fieldStyle: .glass)
        super.init(navigationBarPresentationData: nil)
        selectedFolder = UserDefaults.standard.string(forKey: folderKey)
        pendingAnchor = UserDefaults.standard.string(forKey: positionKey)
        hiddenChannels = Set((UserDefaults.standard.array(forKey: hiddenKey) as? [NSNumber] ?? []).map(\.int64Value))
        tabBarItemContextActionType = .always
        title = data.strings.News_Title
        tabBarItem.title = title
        let icon = UIImage(bundleImageName: "Chat List/Tabs/IconNews")?.withRenderingMode(.alwaysTemplate)
        tabBarItem.image = icon
        tabBarItem.selectedImage = icon
        if !data.reduceMotion {
            tabBarItem.animationName = "TabNews"
            tabBarItem.animationOffset = CGPoint(x: 0, y: UIScreenPixel)
        }
        statusBar.statusBarStyle = data.theme.rootController.statusBarStyle.style
        scrollToTop = { [weak self] in self?.list.scrollToTop() }
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        requests.dispose()
        list.detach()
        subscriptions?.dispose()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    override public func loadDisplayNode() {
        displayNode = ASDisplayNode()
        displayNode.backgroundColor = data.theme.list.plainBackgroundColor
        displayNode.view.addSubview(list)
        configureRefresh()
        list.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(self.pinchNews(_:))))
        displayNode.view.addSubview(newsHeader)
        search.isHidden = true
        displayNode.addSubnode(search)
        newsHeader.selectSegment = { [weak self] index in
            guard let self, !self.searching else { return }
            if self.unreadOnly == (index == 1) {
                self.list.scrollToTop()
                return
            }
            self.refresh.detach()
            self.rememberPosition()
            self.unreadOnly = index == 1
            self.pendingAnchor = UserDefaults.standard.string(forKey: self.positionKey)
            self.render(reset: true)
        }
        newsHeader.activateSearch = { [weak self] in
            guard let self else { return }
            self.refresh.detach()
            self.rememberPosition()
            self.searching = true
            self.search.isHidden = false
            self.render(reset: true)
            self.search.activate()
        }
        newsHeader.toggleDisplayMode = { [weak self] in
            guard let self, !self.searching else { return }
            self.setMode(self.feedMode == .compact ? .expanded : .compact)
        }
        list.headerBottom = { [weak self] in
            guard let self else { return nil }
            return self.searching ? self.newsHeader.activeSearchNavigationHeight : self.newsHeader.currentBottom
        }
        list.onScrollOffsetChanged = { [weak self] offset, transition in
            self?.refresh.listMoved()
            self?.updatePhysics()
            self?.updateScrolling(offset, transition: ComponentTransition(transition))
        }
        list.onScrollingEnded = { [weak self] in
            self?.rememberPosition()
            guard let self, !self.searching, let geometry = self.newsHeader.geometry,
                  let target = newsHeaderSnapTarget(blockOffset: self.newsHeader.blockOffset, blockHeight: geometry.blockHeight) else { return }
            self.list.animateScroll(toOffset: target)
        }
        search.textUpdated = { [weak self] _, _ in self?.render(reset: true) }
        search.cancel = { [weak self] in
            self?.searching = false
            if let self { self.pendingAnchor = UserDefaults.standard.string(forKey: self.positionKey) }
            self?.search.isHidden = true
            self?.search.deactivate(clear: true)
            self?.render(reset: true)
        }
        list.onWillBeginDragging = { [weak self] in
            self?.pendingAnchor = nil
            self?.search.deactivate(clear: false)
        }
        displayNodeDidLoad()
        for name in [AyuGramHiddenChats.didChangeNotification, SkygramChatLock.didChange, SkygramLocalFolders.didChange] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.render(reset: false)
            })
        }
        let engine = context.engine
        let channelItems = chatLimit.get()
        |> mapToSignal { limit -> Signal<LocalNewsWindow, NoError> in
            return engine.messages.chatList(group: .root, count: limit)
            |> map { chats -> LocalNewsWindow in
                let channels = chats.items.filter { item in
                    guard case let .channel(channel) = item.renderedPeer.peer,
                          case .broadcast = channel.info, case .member = channel.participationStatus,
                          channel.restrictionInfo == nil else { return false }
                    return !item.messages.isEmpty
                }
                let next = chats.hasEarlier && chats.items.count >= limit ? limit + 500 : nil
                return LocalNewsWindow(channels: channels, loading: chats.isLoading, nextCount: next)
            }
            |> distinctUntilChanged
        }
        let mode = context.sharedContext.accountManager.sharedData(keys: [ApplicationSpecificSharedDataKeys.newsFeedSettings])
        |> map { sharedData -> NewsFeedDisplayMode in
            (sharedData.entries[ApplicationSpecificSharedDataKeys.newsFeedSettings]?.get(NewsFeedSettings.self) ?? .defaultSettings).displayMode
        }
        |> distinctUntilChanged
        let account = engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId))
        subscriptions = (combineLatest(context.sharedContext.presentationData, channelItems, mode, account)
        |> deliverOnMainQueue).start(next: { [weak self] data, result, mode, peer in
            guard let self else { return }
            self.accountPeer = peer
            if self.feedMode != mode {
                self.feedMode = mode
                self.newsHeader.setDisplayMode(mode, animated: !self.loading && !data.reduceMotion && !UIAccessibility.isReduceMotionEnabled)
            }
            self.loading = result.loading
            self.nextCount = result.nextCount
            self.channels = result.channels
            if self.data.theme !== data.theme || self.data.strings !== data.strings {
                self.skeleton = nil
                self.title = data.strings.News_Title
                self.tabBarItem.title = self.title
                self.statusBar.statusBarStyle = data.theme.rootController.statusBarStyle.style
                self.displayNode.backgroundColor = data.theme.list.plainBackgroundColor
                self.search.updateThemeAndStrings(theme: SearchBarNodeTheme(theme: data.theme, hasBackground: false, hasSeparator: false), presentationTheme: data.theme, strings: data.strings)
            }
            self.data = data
            self.render(reset: false)
            self.beginHistoryIfNeeded()
        })
    }

    override public func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        newsLayout = layout
        transition.updateFrame(view: list, frame: CGRect(origin: .zero, size: layout.size))
        render(reset: false)
    }

    private func excludedPeers() -> Set<Int64> {
        let account = context.account.id.int64
        var excluded = SkygramChatLock.lockedPeers(account: account)
        for phrase in AyuGramHiddenChats.shared.phrases { excluded.formUnion(phrase.peerIds) }
        for folder in SkygramLocalFolders.folders(account: account) where folder.isProtected {
            excluded.formUnion(folder.peers)
        }
        if let selectedFolder, let folder = SkygramLocalFolders.folders(account: account).first(where: { $0.id == selectedFolder && !$0.isProtected }) {
            let included = Set(folder.peers)
            for channel in channels {
                if let id = channel.renderedPeer.peer?.id.toInt64(), !included.contains(id) { excluded.insert(id) }
            }
        }
        excluded.formUnion(hiddenChannels)
        return excluded
    }

    private func open(_ peer: EnginePeer, _ id: EngineMessage.Id) {
        guard peer.id == id.peerId, !excludedPeers().contains(peer.id.toInt64()), let navigation = navigationController as? NavigationController else { return }
        search.deactivate(clear: false)
        context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigation, context: context, chatLocation: .peer(peer), subject: .message(id: .id(id), highlight: nil, timecode: nil, setupReply: false, cachedAnchor: true), keepStack: .always))
    }

    override public func tabBarSwipeAllowedDirections(at point: CGPoint) -> InteractiveTransitionGestureRecognizerDirections {
        guard isNodeLoaded, !searching, let hit = view.hitTest(point, with: nil), hit.isDescendant(of: list),
              !list.hasHorizontalScrollingRow(at: list.convert(point, from: view)) else { return [] }
        var current: UIView? = hit
        while let child = current, child !== list {
            if child.disablesInteractiveTransitionGestureRecognizer || child.interactiveTransitionGestureRecognizerTest?(view.convert(point, to: child)) == true {
                return []
            }
            current = child.superview
        }
        return [.leftCenter, .rightCenter]
    }

    private func expandedContent(_ identity: AnyHashable) -> NewsFeedPostExpandedContent {
        return NewsFeedPostExpandedContent(
            presentationData: data,
            accountPeer: accountPeer,
            isTextExpanded: expandedPosts.contains(identity),
            toggleTextExpanded: { [weak self] in
                guard let self else { return }
                if !self.expandedPosts.insert(identity).inserted {
                    self.expandedPosts.remove(identity)
                }
                self.render(reset: false)
            },
            openUrl: { [weak self] url in self?.openUrl(url) },
            openMedia: { [weak self] message, _, transition in
                return self?.openMedia(message: message, transition: transition) ?? false
            },
            openPeer: { [weak self] peer in self?.openPeer(peer) },
            openInstantPage: { [weak self] message in
                guard let self, !self.excludedPeers().contains(message.id.peerId.toInt64()),
                      let navigation = self.navigationController as? NavigationController,
                      let page = self.context.sharedContext.makeInstantPageController(context: self.context, message: message, sourcePeerType: nil) else { return }
                navigation.pushViewController(page)
            },
            openMessage: { [weak self] id in
                guard let self else { return }
                let _ = (self.context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: id.peerId))
                |> deliverOnMainQueue).start(next: { [weak self] peer in
                    if let peer { self?.open(peer, id) }
                })
            }
        )
    }

    private func openPeer(_ peer: EnginePeer) {
        guard !excludedPeers().contains(peer.id.toInt64()), let navigation = navigationController as? NavigationController else { return }
        context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigation, context: context, chatLocation: .peer(peer)))
    }

    private func openUrl(_ url: String) {
        let context = self.context
        let navigationController = self.navigationController as? NavigationController
        let _ = (context.sharedContext.resolveUrl(context: context, peerId: nil, url: url, skipUrlAuth: true)
        |> deliverOnMainQueue).start(next: { [weak self] resolved in
            guard let self else {
                return
            }
            context.sharedContext.openResolvedUrl(resolved, context: context, urlContext: .generic, navigationController: navigationController, forceExternal: false, forceUpdate: false, openPeer: { [weak self] peer, _ in
                self?.openPeer(peer)
            }, sendFile: nil, sendSticker: nil, sendEmoji: nil, requestMessageActionUrlAuth: nil, joinVoiceChat: nil, present: { [weak self] c, a in
                c.acceptsFocusWhenInOverlay = !(c is UndoOverlayController)
                self?.present(c, in: .window(.root), with: a)
            }, dismissInput: {
            }, contentContext: nil, progress: nil, completion: nil)
        })
    }

    private func openMedia(message: EngineMessage, transition: NewsGalleryTransition?) -> Bool {
        guard !excludedPeers().contains(message.id.peerId.toInt64()), let navigationController = self.navigationController as? NavigationController else {
            return false
        }
        return self.context.sharedContext.openChatMessage(OpenChatMessageParams(context: self.context, chatLocation: .peer(id: message.id.peerId), chatFilterTag: nil, chatLocationContextHolder: nil, message: message._asMessage(), standalone: false, reverseMessageGalleryOrder: false, navigationController: navigationController, dismissInput: {
        }, present: { [weak self] c, a, _ in
            self?.present(c, in: .window(.root), with: a)
        }, transitionNode: { _, _, _ in
            return transition.map { ($0.node, $0.bounds, $0.snapshot) }
        }, addToTransitionSurface: { [weak self] view in
            self?.view.addSubview(view)
        }, openUrl: { [weak self] url in
            self?.openUrl(url)
        }, openPeer: { [weak self] peer, _ in
            self?.openPeer(EnginePeer(peer))
        }, callPeer: { _, _ in
        }, openConferenceCall: { _ in
        }, enqueueMessage: { _ in
        }, sendSticker: nil, sendEmoji: nil, setupTemporaryHiddenMedia: { _, _, _ in
        }, chatAvatarHiddenMedia: { _, _ in
        }))
    }

    private func render(reset: Bool) {
        guard let layout = newsLayout else { return }
        if let selectedFolder, !SkygramLocalFolders.folders(account: context.account.id.int64).contains(where: { $0.id == selectedFolder && !$0.isProtected }) {
            self.selectedFolder = nil
            UserDefaults.standard.removeObject(forKey: folderKey)
            pendingAnchor = nil
        }
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        newsHeader.segmentNode.customTitles = ru ? ["Все", "Непрочитанные"] : ["All", "Unread"]
        newsHeader.frame = CGRect(origin: .zero, size: layout.size)
        let reserved = (parent as? TabBarController)?.verticalTabBarFrame(for: layout)
        let side = sideColumnRegion(layout: layout, minY: (layout.statusBarHeight ?? 0) + 8, reservedBelow: reserved)
        let geometry = newsHeader.update(params: NewsHeaderView.Params(context: context, theme: data.theme, strings: data.strings, layout: layout, isSearchActive: searching, selectedSegment: unreadOnly ? 1 : 0, sideColumn: side), transition: .immediate)
        newsHeader.searchContentNode?.isHidden = searching
        let top = searching ? newsHeader.activeSearchNavigationHeight : geometry.listTopInset
        if searching {
            let fieldY = (layout.navigationBarStatusBarHeight ?? 0) + NewsHeaderMetrics.activeSearchNodeOffset
            search.placeholderString = NSAttributedString(string: data.strings.Common_Search, font: Font.regular(17), textColor: data.theme.list.itemSecondaryTextColor)
            search.frame = CGRect(x: 0, y: fieldY, width: layout.size.width, height: 44)
            search.updateLayout(boundingSize: search.frame.size, leftInset: layout.safeInsets.left, rightInset: layout.safeInsets.right + layout.navigationBarTrailingButtonsInset, transition: .immediate)
        }
        var insets = layout.insets(options: [.input])
        insets.top += top
        insets.left = layout.safeInsets.left
        insets.right = layout.safeInsets.right
        let width = max(1, layout.size.width - insets.left - insets.right)
        let query = search.text.trimmingCharacters(in: .whitespacesAndNewlines)
        list.reduceMotion = data.reduceMotion
        if skeleton?.width != width {
            skeleton = (width, newsFeedSkeletonRowLayout(context: context, theme: data.theme, strings: data.strings, dateTimeFormat: data.dateTimeFormat, nameDisplayOrder: data.nameDisplayOrder, width: width))
        }
        guard let skeleton else { return }
        let environment = NewsFeedItemEnvironment(context: context, presentationData: data, skeletonRowLayout: skeleton.row, rowLoading: list.rowLoading, openPost: { [weak self] peer, id in
            self?.open(peer, id)
        }, postSwipe: nil, feedback: nil, postContextMenu: { [weak self] row, gesture, peer, messages, _ in
            self?.postMenu(row: row, gesture: gesture, peer: peer, messages: messages)
        }, displayMode: feedMode, expandedContent: { [weak self] _, identity in
            self?.expandedContent(identity)
        }, spoilerReveals: reveals, adActions: nil)
        let excluded = excludedPeers()
        let active = Set(channels.compactMap { $0.renderedPeer.peer?.id })
        pages = pages.filter { active.contains($0.key) && !excluded.contains($0.key.toInt64()) }
        let history = Dictionary(uniqueKeysWithValues: pages.map { ($0.key.toInt64(), Array($0.value.messages.values)) })
        let (posts, messages) = localNewsPosts(channels: channels, excluded: excluded, query: query, unreadOnly: unreadOnly, history: history)
        var items: [CoreListComponentItem] = []
        var seen = Set<AnyHashable>()
        for post in posts {
            if let item = newsPostItem(entry: post, messages: messages, environment: environment, searchQuery: query.isEmpty ? nil : query), seen.insert(item.identity).inserted {
                items.append(item)
            }
        }
        rowIdentities = items.map { String(describing: $0.identity) }
        var target = reset ? CoreListScrollTarget(index: 0, pointOffset: 0) : nil
        if !searching, let anchor = pendingAnchor {
            if let index = rowIdentities.firstIndex(of: anchor) {
                target = CoreListScrollTarget(index: index, pointOffset: 0)
                pendingAnchor = nil
            } else if initialFetch && !fetching && !loading {
                pendingAnchor = nil
            }
        }
        if fetching || !targets(reload: false).isEmpty {
            let text: String
            if fetching { text = ru ? "Загрузка…" : "Loading…" }
            else if failed { text = ru ? "Не удалось загрузить часть публикаций" : "Some posts could not be loaded" }
            else if items.isEmpty { text = ru ? "В загруженных публикациях ничего не найдено" : "No matching posts loaded" }
            else { text = ru ? "История каналов" : "Channel history" }
            let more = failed ? (ru ? "Повторить" : "Retry") : (ru ? "Загрузить ещё" : "Load more")
            items.append(newsStatusItem(theme: data.theme, identity: "history", text: text, actionTitle: fetching ? nil : more, action: { [weak self] in self?.loadHistory(reload: false) }))
        }
        if nextCount != nil {
            let text = items.isEmpty ? (ru ? "В загруженной части нет публикаций" : "No posts in this part of the list") : (ru ? "Другие каналы" : "More channels")
            items.append(newsStatusItem(theme: data.theme, text: text, actionTitle: ru ? "Показать ещё" : "Show more", action: { [weak self] in
                guard let self, let count = self.nextCount else { return }
                self.nextCount = nil
                self.chatLimit.set(count)
            }))
        } else if items.isEmpty {
            let text: String
            if loading { text = ru ? "Загрузка…" : "Loading…" }
            else if !query.isEmpty { text = ru ? "Ничего не найдено" : "No results" }
            else if unreadOnly { text = ru ? "Нет непрочитанных публикаций" : "No unread posts" }
            else { text = ru ? "Здесь появятся последние публикации каналов из списка чатов." : "Latest posts from channels in your chat list will appear here." }
            items.append(newsStatusItem(theme: data.theme, text: text, actionTitle: nil, action: nil))
        }
        list.update(size: layout.size, insets: insets, items: items, scrollTo: target, anchorMode: target == nil && !list.isAtTopEdge ? .preserveVisibleContent : .automatic, animatesInsertions: false, transition: .immediate)
        updateScrolling(list.scrollOffset(settled: false), transition: .immediate)
    }

    private func updateScrolling(_ offset: NewsFeedListView.ScrollOffset, transition: ComponentTransition) {
        guard let geometry = newsHeader.geometry else { return }
        newsHeader.applyScroll(listOffset: searching ? 0 : (offset.knownValue ?? geometry.blockHeight), transition: transition)
        list.setFloatingTopInset(searching ? newsHeader.activeSearchNavigationHeight : newsHeader.currentBottom)
    }
}


private struct LocalNewsWindow: Equatable {
    let channels: [EngineChatList.Item]
    let loading: Bool
    let nextCount: Int?
}

private struct LocalNewsPage {
    var messages: [EngineMessage.Id: EngineMessage] = [:]
    var cursor: Int32 = 0
    var exhausted = false
    var frontier: Int32 = 0

    mutating func merge(_ incoming: [EngineMessage], offset: Int32, total: Int) -> Int {
        let added = incoming.filter { messages[$0.id] == nil }.count
        let oldest = incoming.map { $0.id.id }.min()
        if offset == 0 {
            // With no overlap the old cursor would skip the entire gap after a long absence.
            if !incoming.contains(where: { messages[$0.id] != nil }) {
                messages.removeAll()
                cursor = 0
            } else if let oldest {
                messages = messages.filter { $0.key.id < oldest }
            }
        }
        for message in incoming { messages[message.id] = message }
        if offset != 0 || cursor == 0 || (oldest ?? 0) <= cursor {
            frontier = incoming.map(\.timestamp).min() ?? 0
            exhausted = oldest == nil || (offset != 0 && (oldest ?? 0) >= offset) || messages.count >= total
            cursor = oldest ?? 0
        }
        return added
    }
}

private func localNewsPosts(channels: [EngineChatList.Item], excluded: Set<Int64>, query: String, unreadOnly: Bool = false, history: [Int64: [EngineMessage]] = [:]) -> ([EngineFeedEntry], [EngineMessage.Id: EngineMessage]) {
    var posts: [EngineFeedEntry] = []
    var messages: [EngineMessage.Id: EngineMessage] = [:]
    for channel in channels {
        if unreadOnly && channel.readCounters?.isUnread != true { continue }
        guard let peer = channel.renderedPeer.peer, !excluded.contains(peer.id.toInt64()) else { continue }
        var byId: [EngineMessage.Id: EngineMessage] = [:]
        for message in (history[peer.id.toInt64()] ?? []) + channel.messages {
            guard message.id.peerId == peer.id, message.id.namespace == Namespaces.Message.Cloud,
                  !message.media.contains(where: { $0 is TelegramMediaAction }) else { continue }
            byId[message.id] = message
        }
        var groups: [[EngineMessage]] = []
        var albums: [Int64: Int] = [:]
        for message in byId.values.sorted(by: { $0.id.id < $1.id.id }) {
            if let key = message.groupingKey, let index = albums[key] {
                groups[index].append(message)
            } else {
                if let key = message.groupingKey { albums[key] = groups.count }
                groups.append([message])
            }
        }
        let matchesChannel = query.isEmpty || peer.compactDisplayTitle.localizedCaseInsensitiveContains(query)
        for album in groups {
            guard let latest = album.last else { continue }
            if unreadOnly && channel.readCounters?.isIncomingMessageIndexRead(latest.index) == true { continue }
            guard matchesChannel || album.contains(where: { $0.text.localizedCaseInsensitiveContains(query) }) else { continue }
            let position = EngineFeedPosition(date: latest.timestamp, peerId: peer.id, id: latest.id.id)
            posts.append(EngineFeedEntry(position: position, messageIds: album.map(\.id), groupingKey: latest.groupingKey))
            for message in album { messages[message.id] = message }
        }
    }
    return (posts.sorted { $0.position > $1.position }, messages)
}
