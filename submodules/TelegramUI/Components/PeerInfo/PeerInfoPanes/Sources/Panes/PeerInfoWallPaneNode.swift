import UIKit
import AsyncDisplayKit
import AccountContext
import CoreList
import Display
import PeerInfoChatPaneNode
import PeerInfoPaneNode
import PeerSelectionScreen
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData

/// The wall is the user's personal Telegram channel. Keep the actual history in
/// the same embedded controller as Saved and Polls, including its scroll chain.
final class PeerInfoWallPaneNode: ASDisplayNode, PeerInfoPaneNode {
    private let context: AccountContext
    private let channel: EnginePeer?
    private let navigation: () -> NavigationController?
    private let history: PeerInfoChatPaneNode?
    private let isOwner: Bool
    private let primary = HighlightableButton(frame: .zero)
    private let secondary = HighlightableButton(frame: .zero)
    private let detail = UILabel()
    private let bar = UIView()
    private let picker = MetaDisposable()
    private var currentTheme: PresentationTheme?
    private var language: String?

    weak var parentController: ViewController? {
        didSet { self.history?.parentController = self.parentController }
    }
    var externalDataUpdated: ((ContainedViewLayoutTransition) -> Void)? {
        didSet { self.history?.externalDataUpdated = self.externalDataUpdated }
    }
    var tabBarOffsetUpdated: ((ContainedViewLayoutTransition) -> Void)?
    var tabBarOffset: CGFloat { return 0.0 }
    var scrollEngine: PhysicsScrollEngine? { return self.history?.scrollEngine }
    // When this is the only pane, the profile must not wait on a network
    // fetch of channel history. The embedded chat owns its loading state.
    var isReady: Signal<Bool, NoError> { return .single(true) }
    var status: Signal<PeerInfoStatusData?, NoError> { return self.history?.status ?? .single(nil) }

    init(context: AccountContext, peerId: EnginePeer.Id, channel: EnginePeer?, wallpaper: ChatExternalWallpaper?, navigationController: @escaping () -> NavigationController?, expandIfNeeded: @escaping () -> Void) {
        self.context = context
        self.channel = channel
        self.navigation = navigationController
        self.isOwner = peerId == context.account.peerId
        if let channel {
            let history = PeerInfoChatPaneNode(context: context, chatLocation: .peer(id: channel.id), tag: nil, hideTopPanels: true, isProfileWall: true, externalWallpaper: wallpaper, navigationController: navigationController)
            history.expandIfNeeded = expandIfNeeded
            self.history = history
        } else {
            self.history = nil
        }
        super.init()
        self.clipsToBounds = true
        if let history = self.history {
            self.addSubnode(history)
        }
        self.view.addSubview(self.bar)
        self.bar.addSubview(self.detail)
        self.detail.font = Font.regular(15.0)
        self.detail.numberOfLines = 0
        self.detail.textAlignment = .center
        self.detail.isHidden = channel != nil
        for button in [self.primary, self.secondary] {
            self.bar.addSubview(button)
            button.titleLabel?.font = Font.semibold(16.0)
            button.titleLabel?.lineBreakMode = .byTruncatingTail
        }
        self.secondary.isHidden = !self.isOwner
        self.primary.addTarget(self, action: #selector(self.primaryPressed), for: .touchUpInside)
        self.secondary.addTarget(self, action: #selector(self.secondaryPressed), for: .touchUpInside)
    }

    deinit {
        self.picker.dispose()
    }

    private var canPost: Bool {
        guard self.isOwner, case let .channel(channel)? = self.channel else { return false }
        return channel.hasPermission(.sendSomething)
    }

    @objc private func primaryPressed() {
        guard let channel = self.channel else {
            self.selectChannel()
            return
        }
        guard let navigation = self.navigation() else { return }
        self.context.sharedContext.navigateToChatController(NavigateToChatControllerParams(
            navigationController: navigation, context: self.context, chatLocation: .peer(channel),
            activateInput: self.canPost ? .text : nil, keepStack: .always
        ))
    }

    @objc private func secondaryPressed() {
        guard self.isOwner else { return }
        if self.channel == nil {
            // Use the full creation flow, including visibility. Attaching a public
            // channel to the profile remains a separate, explicit choice.
            self.parentController?.push(self.context.sharedContext.makeCreateChannelController(context: self.context, completion: nil))
        } else {
            self.selectChannel()
        }
    }

    private func selectChannel() {
        guard self.isOwner else { return }
        let context = self.context
        self.picker.set((PeerSelectionScreen.initialData(context: context, channels: nil)
        |> take(1)
        |> deliverOnMainQueue).startStrict(next: { [weak self] initial in
            guard let self, let parent = self.parentController else { return }
            parent.push(PeerSelectionScreen(context: context, initialData: initial, completion: { choice in
                guard initial.channelId != choice?.peer.id else { return }
                let selected = choice.map {
                    TelegramPersonalChannel(peerId: $0.peer.id, subscriberCount: $0.subscriberCount.flatMap(Int32.init(clamping:)), topMessageId: nil)
                }
                let _ = context.engine.accountData.updatePersonalChannel(personalChannel: selected).startStandalone()
            }))
        }))
    }

    func update(size: CGSize, topInset: CGFloat, sideInset: CGFloat, bottomInset: CGFloat, deviceMetrics: DeviceMetrics, visibleHeight: CGFloat, isScrollingLockedAtTop: Bool, expandProgress: CGFloat, navigationHeight: CGFloat, presentationData: PresentationData, synchronous: Bool, transition: ContainedViewLayoutTransition) {
        let language = presentationData.strings.baseLanguageCode
        if self.currentTheme !== presentationData.theme || self.language != language {
            self.currentTheme = presentationData.theme
            self.language = language
            let ru = language.hasPrefix("ru")
            let theme = presentationData.theme.list
            self.bar.backgroundColor = theme.itemBlocksBackgroundColor
            self.detail.textColor = theme.itemSecondaryTextColor
            self.detail.text = ru ? "На стене появятся записи вашего публичного канала. Выберите канал для профиля или создайте новый и привяжите его здесь." : "Your wall shows posts from your public channel. Select a channel for your profile or create one and link it here."
            for button in [self.primary, self.secondary] {
                button.setTitleColor(theme.itemAccentColor, for: .normal)
            }
            if let channel = self.channel {
                self.primary.setTitle(self.canPost ? (ru ? "Новая запись" : "New post") : channel.compactDisplayTitle + " ›", for: .normal)
                self.secondary.setTitle(ru ? "Сменить канал" : "Change channel", for: .normal)
            } else {
                self.primary.setTitle(ru ? "Выбрать канал" : "Select channel", for: .normal)
                self.secondary.setTitle(ru ? "Создать канал" : "Create channel", for: .normal)
            }
        }

        let inset = sideInset + 16.0
        let width = max(0.0, size.width - 2.0 * inset)
        var y: CGFloat = 0.0
        if self.history == nil {
            let height = ceil(self.detail.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
            transition.updateFrame(view: self.detail, frame: CGRect(x: inset, y: 18.0, width: width, height: height))
            y = height + 24.0
        }
        let stacked = self.isOwner && width < 288.0
        let buttonWidth = self.isOwner && !stacked ? floor(width / 2.0) : width
        transition.updateFrame(view: self.primary, frame: CGRect(x: inset, y: y, width: buttonWidth, height: 46.0))
        if self.isOwner {
            transition.updateFrame(view: self.secondary, frame: CGRect(x: stacked ? inset : inset + buttonWidth, y: stacked ? y + 46.0 : y, width: buttonWidth, height: 46.0))
        }
        let barHeight = y + (stacked ? 92.0 : 46.0)
        transition.updateFrame(view: self.bar, frame: CGRect(x: 0.0, y: topInset, width: size.width, height: barHeight))
        if let history = self.history {
            transition.updateFrame(node: history, frame: CGRect(origin: .zero, size: size))
            history.update(size: size, topInset: topInset + barHeight, sideInset: sideInset, bottomInset: bottomInset, deviceMetrics: deviceMetrics, visibleHeight: visibleHeight, isScrollingLockedAtTop: isScrollingLockedAtTop, expandProgress: expandProgress, navigationHeight: navigationHeight, presentationData: presentationData, synchronous: synchronous, transition: transition)
        }
    }

    func scrollToTop() -> Bool { return self.history?.scrollToTop() ?? false }
    func transferVelocity(_ velocity: CGFloat) { self.history?.transferVelocity(velocity) }
    func cancelPreviewGestures() { self.history?.cancelPreviewGestures() }
    func findLoadedMessage(id: EngineMessage.Id) -> EngineMessage? { return self.history?.findLoadedMessage(id: id) }
    func transitionNodeForGallery(messageId: EngineMessage.Id, media: EngineMedia) -> (ASDisplayNode, CGRect, () -> (UIView?, UIView?))? {
        return self.history?.transitionNodeForGallery(messageId: messageId, media: media)
    }
    func addToTransitionSurface(view: UIView) { self.history?.addToTransitionSurface(view: view) }
    func updateHiddenMedia() { self.history?.updateHiddenMedia() }
    func updateSelectedMessages(animated: Bool) { self.history?.updateSelectedMessages(animated: animated) }
    func ensureMessageIsVisible(id: EngineMessage.Id) { self.history?.ensureMessageIsVisible(id: id) }
}
