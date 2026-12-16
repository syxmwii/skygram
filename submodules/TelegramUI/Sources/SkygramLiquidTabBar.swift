import ComponentFlow
import GlassBackgroundComponent
import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import AccountUtils
import AvatarNode
import SGSimpleSettings
import SettingsUI
import PresentationDataUtils

// The ordinary bar keeps its own layout, selection, gestures and bottom inset.
// Only the compact state and its menu are hosted above it.
@available(iOS 13.0, *)
func skygramMenuSymbol(_ symbol: String) -> UIImage? {
    let choice = SkygramDetail.iconPack
    let style = SkygramDesignPart.tabBar.style
    let pack = choice != 0 ? choice : (style == .materialExpressive ? 2 : (style == .nothing ? 3 : 0))
    if pack == 4 {
        if let bytes = SkygramIconPack.bitmap(symbol), let image = UIImage(data: bytes, scale: 3) {
            return image.withRenderingMode(.alwaysTemplate)
        }
        if let name = SkygramIconPack.installed?.symbols[symbol], let image = UIImage(systemName: name) { return image }
        return UIImage(systemName: symbol)
    }
    guard pack != 0 else { return UIImage(systemName: symbol) }
    let base = symbol.replacingOccurrences(of: ".fill", with: "")
    let name = pack == 2 ? base + ".fill" : base
    let weight: UIImage.SymbolWeight = pack == 3 ? .light : (pack == 2 ? .bold : .regular)
    let configuration = UIImage.SymbolConfiguration(weight: weight)
    return UIImage(systemName: name, withConfiguration: configuration) ?? UIImage(systemName: symbol, withConfiguration: configuration)
}

final class SkygramLiquidTabBar: NSObject, UIGestureRecognizerDelegate {
    private let context: AccountContext
    private weak var root: TelegramRootController?
    private weak var host: UIView?
    private weak var bar: UIView?
    private weak var item: UITabBarItem?
    private var frame = CGRect.zero
    private var collapsed = false
    private var generation = 0
    private var menuGeneration = 0
    private var scroll = SkygramBarScroll()
    private var accounts: [(AccountRecordId, String)] = []
    private let pinRequest = MetaDisposable()
    private var pinButtons: [UIButton] = []
    private var pinAvatars: [AvatarNode] = []
    private var profile: Disposable?
    private var observer: NSObjectProtocol?
    private let avatar = AvatarNode(font: avatarPlaceholderFont(size: 15))
    private let pill = SkygramGlassSurface()
    private let icon = UIButton(type: .system)
    private let searchButton = UIButton(type: .system)
    private let profileButton = UIButton(type: .custom)
    private let name = UILabel()
    private let dot = UIImageView()
    private let subtitle = UILabel()
    private var leading: Bool { AyuGramTabBarLayout.settings.avatarLeading }
    private var kites: Bool { AyuGramTabBarLayout.settings.statusMenu }
    private var companion: Bool { kites && frame.width - (bar?.bounds.width ?? frame.width) > 55 }
    private var statusKey: String { "skygram.localStatus.\(context.account.id.int64)" }
    private var statusIndex: Int { min(3, max(0, UserDefaults.standard.integer(forKey: statusKey))) }
    private var statuses: [(String, String, UIColor)] {
        [(ru ? "В сети" : "Online", "circle.fill", UIColor(rgb: 0x34c759)),
         (ru ? "Отошёл" : "Away", "moon.fill", UIColor(rgb: 0xff9500)),
         (ru ? "Не беспокоить" : "Do not disturb", "minus.circle.fill", UIColor(rgb: 0xff3b30)),
         (ru ? "Невидимый" : "Invisible", "circle", UIColor(rgb: 0x8e8e93))]
    }
    private let backdrop = UIControl()
    private let card = SkygramGlassSurface()
    private var rows: [UIButton] = []
    private var actions: [() -> Void] = []
    private let feedback = HapticFeedback()
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(self.scrolled(_:)))
    private var data: PresentationData { context.sharedContext.currentPresentationData.with { $0 } }
    private var ru: Bool { data.strings.baseLanguageCode.hasPrefix("ru") }
    private var reduced: Bool { data.reduceMotion || UIAccessibility.isReduceMotionEnabled || !SkygramStyledSurface.motion.enabled }

    init(context: AccountContext, root: TelegramRootController) {
        self.context = context
        self.root = root
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(restoreBar), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resumeBar), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(restoreBar), name: UIAccessibility.voiceOverStatusDidChangeNotification, object: nil)
        for name in [SkygramChatLock.didChange, AyuGramHiddenChats.didChangeNotification, SkygramLocalPins.didChange, SkygramLocalFolders.didChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(dismissImmediately), name: name, object: nil)
        }
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = false
        pan.delaysTouchesBegan = false
        pan.delegate = self
        icon.addTarget(self, action: #selector(expand), for: .touchUpInside)
        profileButton.addTarget(self, action: #selector(toggleMenu), for: .touchUpInside)
        backdrop.addTarget(self, action: #selector(closeMenu), for: .touchUpInside)
        name.font = Font.semibold(15)
        name.lineBreakMode = .byTruncatingTail
        avatar.isUserInteractionEnabled = false
        dot.isUserInteractionEnabled = false
        dot.layer.cornerRadius = 6
        dot.layer.borderWidth = 2
        if #available(iOS 13.0, *) {
            searchButton.setImage(skygramMenuSymbol("magnifyingglass"), for: .normal)
        }
        searchButton.addTarget(self, action: #selector(openSearch), for: .touchUpInside)
        pill.addSubview(searchButton)
        pill.addSubview(icon)
        pill.addSubview(profileButton)
        profileButton.addSubview(avatar.view)
        profileButton.addSubview(name)
        subtitle.font = Font.regular(12)
        subtitle.lineBreakMode = .byTruncatingTail
        profileButton.addSubview(subtitle)
        dot.contentMode = .scaleAspectFit
        profileButton.addSubview(dot)
        backdrop.addSubview(card)
        observer = NotificationCenter.default.addObserver(forName: AyuGramSettings.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.updateStatus()
        }
        profile = (activeAccountsAndPeers(context: context) |> deliverOnMainQueue).start(next: { [weak self] primary, others in
            guard let self else { return }
            self.accounts = others.filter { $0.0.account.id != context.account.id }.map { ($0.0.account.id, $0.1.compactDisplayTitle) }
            let peer = primary?.1
            self.name.text = peer?.compactDisplayTitle
            self.avatar.setPeer(context: context, theme: self.data.theme, peer: peer)
            self.profileButton.accessibilityLabel = self.name.text
            if self.collapsed, self.bar?.isHidden == true { self.layoutPill() }
        })
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        pinRequest.dispose()
        profile?.dispose()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        detach()
    }

    func detach() {
        pan.view?.removeGestureRecognizer(pan)
        restoreBar()
        bar = nil
        host = nil
        item = nil
    }

    @objc private func resumeBar() {
        guard let bar, let item, bar.window != nil else { return }
        update(bar: bar, frame: frame, item: item)
    }

    @objc private func restoreBar() {
        generation += 1
        collapsed = false
        scroll = SkygramBarScroll()
        dismissImmediately()
        let wasCompact = pill.superview != nil
        pill.layer.removeAllAnimations()
        avatar.view.layer.removeAllAnimations()
        for control in [icon, profileButton, searchButton] {
            control.layer.removeAllAnimations()
            control.alpha = 1
        }
        for view in [name, subtitle, dot] as [UIView] {
            view.layer.removeAllAnimations()
            view.alpha = 1
        }
        pill.removeFromSuperview()
        if let bar, wasCompact {
            bar.layer.removeAnimation(forKey: "opacity")
            bar.layer.removeAnimation(forKey: "skygramCollapse")
            bar.alpha = 1
            bar.isHidden = false
            bar.isUserInteractionEnabled = true
        }
    }

    func update(bar: UIView?, frame: CGRect, item: UITabBarItem?) {
        guard let bar, let host = bar.superview, let item, frame.width >= 150, frame.height >= 44 else {
            detach()
            return
        }
        if self.bar !== bar || self.host !== host || self.item !== item { detach() }
        if self.frame != frame || subtitle.isHidden == kites { dismissImmediately() }
        self.frame = frame
        self.host = host
        self.bar = bar
        self.item = item
        if pan.view !== host { host.addGestureRecognizer(pan) }
        icon.setImage((item.selectedImage ?? item.image)?.withRenderingMode(.alwaysTemplate), for: .normal)
        icon.accessibilityLabel = ru ? "Развернуть вкладки" : "Expand tabs"
        profileButton.accessibilityHint = ru ? "Быстрые действия" : "Quick actions"
        updateStatus()
        if !collapsed && companion {
            if pill.superview == nil { host.addSubview(pill) }
            layoutCompanion()
        } else if !collapsed && pill.superview != nil && bar.isUserInteractionEnabled && pill.alpha == 1 {
            pill.removeFromSuperview()
        }
        if collapsed {
            if bar.isHidden { layoutPill() }
            host.bringSubviewToFront(pill)
            if backdrop.superview != nil { host.bringSubviewToFront(backdrop) }
        }
    }

    private func updateStatus() {
        subtitle.isHidden = !kites
        dot.layer.borderWidth = kites ? 0 : 2
        if kites {
            let status = statuses[statusIndex]
            subtitle.text = status.0
            subtitle.textColor = data.theme.list.itemSecondaryTextColor
            profileButton.accessibilityHint = ru ? "Выбрать локальный статус" : "Choose local status"
            profileButton.accessibilityValue = status.0
            dot.clipsToBounds = false
            dot.backgroundColor = .clear
            dot.tintColor = status.2
            if #available(iOS 13.0, *) { dot.image = skygramMenuSymbol(status.1) }
            return
        }
        dot.image = nil
        dot.clipsToBounds = true
        let ghost = AyuGramSettings.shared.storedSnapshot.ghostMode
        dot.backgroundColor = ghost ? UIColor(rgb: 0x5856d6) : UIColor(rgb: 0x34c759)
        dot.layer.borderColor = data.theme.list.plainBackgroundColor.cgColor
        profileButton.accessibilityValue = ghost ? (ru ? "Режим призрака" : "Ghost mode") : nil
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let host, bar != nil, backdrop.superview == nil, !UIAccessibility.isVoiceOverRunning else { return false }
        let v = pan.velocity(in: host)
        return abs(v.y) > 1.5 * abs(v.x) && pan.location(in: host).y < frame.minY
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }

    @objc private func scrolled(_ sender: UIPanGestureRecognizer) {
        guard let host else { return }
        let y = sender.translation(in: host).y
        if sender.state == .began { scroll.origin = y }
        guard sender.state == .changed else { return }
        if let next = scroll.update(y: y, collapsed: collapsed) {
            setCollapsed(next)
        }
    }

    @objc private func expand() { SkygramTapSound.play(); setCollapsed(false) }

    @objc private func openSearch() {
        SkygramTapSound.play()
        guard collapsed, let target = root?.liquidSearchTarget else { expand(); return }
        setCollapsed(false) { [weak self, weak target] in
            guard let self, let target, self.root?.liquidSearchTarget === target,
                  self.host?.window != nil, target.isNodeLoaded, target.displayNode.view.window != nil else { return }
            target.tabBarActivateSearch()
        }
    }

    private var pillGeometry: SkygramPillGeometry {
        SkygramPillGeometry(available: frame.width, nameWidth: kites ? max(100, name.intrinsicContentSize.width, subtitle.intrinsicContentSize.width) + 22 : name.intrinsicContentSize.width,
                                           search: !kites && searchButton.currentImage != nil && root?.liquidSearchTarget != nil)
    }

    private func layoutCompanion() {
        let side = min(52, frame.height)
        pill.frame = CGRect(x: leading ? frame.minX : frame.maxX - side, y: floor(frame.midY - side / 2), width: side, height: side)
        pill.style(dark: data.theme.overallDarkAppearance, radius: side / 2)
        pill.alpha = 1
        pill.isUserInteractionEnabled = true
        profileButton.frame = pill.bounds
        avatar.frame = CGRect(x: (side - 36) / 2, y: (side - 36) / 2, width: 36, height: 36)
        dot.bounds = CGRect(x: 0, y: 0, width: 14, height: 14)
        dot.center = CGPoint(x: side - 10, y: side - 10)
        icon.alpha = 0
        name.alpha = 0
        subtitle.alpha = 0
        searchButton.isHidden = true
    }

    private func layoutPill() {
        icon.alpha = 1
        name.alpha = 1
        subtitle.alpha = 1
        let geometry = pillGeometry
        let width = geometry.width
        let height = min(CGFloat(AyuGramTabBarLayout.settings.compactHeight), frame.height + 4)
        pill.frame = CGRect(x: floor(frame.midX - width / 2), y: floor(frame.midY - height / 2), width: width, height: height)
        pill.style(dark: data.theme.overallDarkAppearance, radius: height / 2)
        icon.frame = CGRect(x: leading ? width - 50 : 4, y: 0, width: 46, height: height)
        icon.tintColor = data.theme.list.itemAccentColor
        searchButton.isHidden = geometry.searchWidth == 0
        searchButton.accessibilityLabel = ru ? "Поиск" : "Search"
        searchButton.tintColor = icon.tintColor
        searchButton.frame = CGRect(x: width - geometry.searchWidth - (leading ? 50 : 0), y: 0, width: geometry.searchWidth, height: height)
        profileButton.frame = CGRect(x: leading ? 6 : 50, y: 0, width: geometry.profileWidth, height: height)
        avatar.frame = CGRect(x: 0, y: (height - 36) / 2, width: 36, height: 36)
        dot.bounds = CGRect(x: 0, y: 0, width: 12, height: 12)
        dot.center = CGPoint(x: 31, y: avatar.frame.maxY - 5)
        name.frame = CGRect(x: 43, y: 0, width: geometry.nameWidth, height: height)
        if kites {
            dot.frame = CGRect(x: geometry.profileWidth - 30, y: floor(height / 2) - 8, width: 16, height: 16)
            let labelWidth = max(0, geometry.profileWidth - 77)
            name.frame = CGRect(x: 44, y: floor(height / 2) - 18, width: labelWidth, height: 19)
            subtitle.frame = CGRect(x: 44, y: floor(height / 2) + 1, width: labelWidth, height: 16)
        }
        name.textColor = data.theme.list.itemPrimaryTextColor
    }

    private func spring(_ change: @escaping () -> Void, completion: ((Bool) -> Void)? = nil) {
        if reduced {
            UIView.performWithoutAnimation(change)
            completion?(true)
        } else {
            UIView.animate(withDuration: 0.34 * SkygramDetail.panelSpeed.durationFactor, delay: 0, usingSpringWithDamping: max(0.91, 1 - 0.09 * SkygramDetail.panelBounce.strength), initialSpringVelocity: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState], animations: change, completion: completion)
        }
    }

    private func setCollapsed(_ value: Bool, afterExpansion: (() -> Void)? = nil) {
        guard let bar, let host, value != collapsed else { return }
        generation += 1
        let token = generation
        collapsed = value
        closeMenu()
        let hasCompanion = companion
        if pill.superview == nil {
            layoutPill()
            host.addSubview(pill)
            pill.alpha = 0
            pill.bounds.size.width = frame.width
            profileButton.center.x = (leading ? 6 : frame.width - 52) + profileButton.bounds.width / 2
            name.alpha = 0
            subtitle.alpha = 0
            searchButton.center.x = frame.width - 23
            icon.center.x = frame.width * (leading ? 0.65 : 0.35)
        }
        if bar.isHidden { bar.alpha = 0 }
        bar.isHidden = false
        bar.isUserInteractionEnabled = !value
        pill.isUserInteractionEnabled = value || hasCompanion
        feedback.impact(.light)
        // Animate the presentation layer only. Telegram still owns the bar's layout and hit area.
        if !reduced {
            let fromScale = bar.layer.presentation()?.transform.m11 ?? 1
            let eased = CABasicAnimation(keyPath: "transform.scale")
            eased.fromValue = value ? fromScale : (bar.layer.animation(forKey: "skygramCollapse") == nil ? 0.84 : fromScale)
            eased.toValue = value ? 0.84 : 1
            eased.duration = 0.24 * SkygramDetail.panelSpeed.durationFactor
            eased.timingFunction = CAMediaTimingFunction(name: .easeOut)
            eased.isRemovedOnCompletion = false
            eased.fillMode = .forwards
            bar.layer.add(eased, forKey: "skygramCollapse")
        }
        spring({ [weak self] in
            guard let self else { return }
            if value {
                self.layoutPill()
                self.pill.alpha = 1
            } else if hasCompanion {
                self.layoutCompanion()
            } else {
                self.pill.bounds.size.width = self.frame.width
                self.icon.center.x = afterExpansion == nil ? self.frame.width * (self.leading ? 0.65 : 0.35) : 27
                self.profileButton.center.x = (self.leading ? 6 : self.frame.width - 52) + self.profileButton.bounds.width / 2
                self.searchButton.center.x = afterExpansion == nil ? self.frame.width - 23 : 27
                self.name.alpha = 0
                self.subtitle.alpha = 0
                self.pill.alpha = 0
            }
            self.pill.layoutIfNeeded()
            bar.alpha = value ? 0 : 1
        }, completion: { [weak self] _ in
            guard let self, self.generation == token else { return }
            UIView.performWithoutAnimation {
                if value { self.layoutPill() }
                else if self.companion { self.layoutCompanion() }
                self.pill.layoutIfNeeded()
            }
            bar.isHidden = value
            bar.layer.removeAnimation(forKey: "skygramCollapse")
            bar.alpha = 1
            if !value {
                if !hasCompanion { self.pill.removeFromSuperview(); self.icon.alpha = 1 }
                self.profileButton.alpha = 1
                afterExpansion?()
            }
        })
    }

    @objc private func toggleMenu() {
        SkygramTapSound.play()
        if backdrop.superview != nil && backdrop.isUserInteractionEnabled { closeMenu(); return }
        dismissImmediately()
        backdrop.isUserInteractionEnabled = true
        guard let host, collapsed || companion else { return }
        let ghost = AyuGramSettings.shared.storedSnapshot.ghostMode
        var entries: [(String, String, () -> Void)] = [
            (ru ? "Режим призрака" : "Ghost mode", ghost ? "checkmark.circle.fill" : "eye.slash", { [weak self] in
                AyuGramSettings.shared.setGhostMode(!ghost)
                self?.updateStatus()
                if let self, !self.reduced {
                    self.dot.transform = CGAffineTransform(scaleX: 0.65, y: 0.65)
                    self.spring({ [weak self] in self?.dot.transform = .identity })
                }
            }),
            (ru ? "Уведомления" : "Notifications", "bell", { [weak self] in
                guard let self else { return }
                self.root?.pushViewController(notificationsAndSoundsController(context: self.context, exceptionsList: nil))
            }),
            (ru ? "Заблокировать" : "Lock app", "lock", { [weak self] in self?.lockApp() }),
            (ru ? "Сменить аккаунт" : "Switch account", "person.2", { [weak self] in self?.switchAccount() }),
            (ru ? "Настройки NortGram" : "NortGram settings", "gearshape", { [weak self] in self?.root?.openLiquidSettings() })
        ]
        if accounts.isEmpty { entries.remove(at: 3) }
        if !AyuGramTabBarLayout.settings.showQuickLock { entries.remove(at: 2) }
        if !AyuGramTabBarLayout.settings.showQuickNotifications { entries.remove(at: 1) }
        if kites {
            entries = statuses.enumerated().map { index, status in
                (status.0, status.1, { [weak self] in
                    guard let self else { return }
                    UserDefaults.standard.set(index, forKey: self.statusKey)
                    self.updateStatus()
                    if !self.reduced {
                        self.dot.transform = CGAffineTransform(scaleX: 0.45, y: 0.45)
                        self.spring({ [weak self] in self?.dot.transform = .identity })
                    }
                })
            }
        }
        rows.forEach { $0.removeFromSuperview() }
        rows.removeAll()
        actions = entries.map { $0.2 }
        backdrop.frame = host.bounds
        backdrop.accessibilityViewIsModal = true
        let width = min(kites ? 232 : 268, host.bounds.width - 32)
        let height = CGFloat(entries.count) * 48 + 12
        guard pill.frame.minY > height + 12 + host.safeAreaInsets.top else {
            let sheet = ActionSheetController(presentationData: data)
            let choices: [ActionSheetItem] = entries.map { title, _, action in
                ActionSheetButtonItem(title: title, color: .accent, action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    action()
                })
            }
            sheet.setItemGroups([ActionSheetItemGroup(items: choices), ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })
            ])])
            context.sharedContext.mainWindow?.present(sheet, on: .root)
            return
        }
        card.frame = CGRect(x: max(16, min(host.bounds.width - width - 16, kites ? (leading ? pill.frame.minX : pill.frame.maxX - width) : floor(pill.center.x - width / 2))), y: pill.frame.minY - height - 8, width: width, height: height)
        card.style(dark: data.theme.overallDarkAppearance, radius: 25)
        for (index, entry) in entries.enumerated() {
            let button = UIButton(type: .system)
            button.frame = CGRect(x: 16, y: 6 + CGFloat(index) * 48, width: width - 32, height: 48)
            button.accessibilityLabel = entry.0
            let symbol = UIImageView(frame: CGRect(x: kites ? button.bounds.width - 21 : 0, y: 14, width: 20, height: 20))
            symbol.contentMode = .scaleAspectFit
            symbol.tintColor = kites ? statuses[index].2 : data.theme.list.itemAccentColor
            if #available(iOS 13.0, *) { symbol.image = skygramMenuSymbol(entry.1) }
            button.addSubview(symbol)
            let label = UILabel(frame: CGRect(x: 30, y: 0, width: button.bounds.width - (kites ? 60 : 30), height: 48))
            label.font = Font.regular(16)
            label.text = entry.0
            label.textColor = data.theme.list.itemPrimaryTextColor
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.82
            button.addSubview(label)
            if kites && index == statusIndex {
                let check = UIImageView(frame: CGRect(x: 0, y: 15, width: 18, height: 18))
                check.contentMode = .scaleAspectFit
                check.tintColor = data.theme.list.itemPrimaryTextColor
                if #available(iOS 13.0, *) { check.image = UIImage(systemName: "checkmark") }
                button.addSubview(check)
                button.accessibilityTraits.insert(.selected)
            }
            button.tag = index
            if !kites && index == 0 && ghost { button.accessibilityTraits.insert(.selected) }
            button.addTarget(self, action: #selector(selected(_:)), for: .touchUpInside)
            card.addSubview(button)
            rows.append(button)
        }
        menuGeneration += 1
        let token = menuGeneration
        host.addSubview(backdrop)
        card.alpha = 0
        card.transform = CGAffineTransform(translationX: 0, y: height * 0.4).scaledBy(x: 0.65, y: 0.2)
        spring({ [weak self] in
            self?.card.alpha = 1
            self?.card.transform = .identity
        }, completion: { [weak self] _ in
            guard let self, self.menuGeneration == token else { return }
            if !self.kites { self.revealPins(token: token) }
        })
    }

    private func pinVisible(_ id: EnginePeer.Id) -> Bool {
        guard SkygramChatFeature.localPins.enabled, id.namespace == Namespaces.Peer.CloudUser,
              id != context.account.peerId, !id.isRepliesOrVerificationCodes, !id.isTelegramNotifications else { return false }
        let account = context.account.id.int64
        return !SkygramLocalFolders.protectedPeers(account: account).contains(id.toInt64()) && !SkygramChatLock.isLocked(peer: id.toInt64(), account: account) && !AyuGramHiddenChats.shared.isHidden(id.toInt64())
    }

    private func revealPins(token: Int) {
        guard SkygramChatFeature.localPins.enabled, let host,
              card.frame.minY > host.safeAreaInsets.top + 82 else { return }
        let ids = SkygramLocalPins.peers(account: context.account.id.int64).lazy.map { EnginePeer.Id($0) }.filter { self.pinVisible($0) }.prefix(12)
        let candidates = Array(ids)
        guard !candidates.isEmpty else { return }
        pinRequest.set((context.engine.data.get(EngineDataMap(candidates.map { TelegramEngine.EngineData.Item.Peer.Peer(id: $0) }))
        |> deliverOnMainQueue).startStrict(next: { [weak self] peers in
            guard let self, self.menuGeneration == token, self.backdrop.superview != nil else { return }
            let contacts: [EnginePeer] = candidates.compactMap { id in
                guard let peer = peers[id] ?? nil, case let .user(user) = peer, user.botInfo == nil,
                      self.pinVisible(id) else { return nil }
                return peer
            }
            guard !contacts.isEmpty else { return }
            let count = min(4, contacts.count)
            let width = (self.card.bounds.width - 16) / CGFloat(count)
            let old = self.card.bounds
            let center = self.card.center
            let target = CGRect(origin: .zero, size: CGSize(width: old.width, height: old.height + 72))
            var shortcuts: [UIButton] = []
            for (i, peer) in contacts.prefix(count).enumerated() {
                let button = UIButton(type: .custom)
                button.tag = self.actions.count
                button.frame = CGRect(x: 8 + CGFloat(i) * width, y: 8, width: width, height: 66)
                button.accessibilityLabel = peer.debugDisplayTitle
                let avatar = AvatarNode(font: avatarPlaceholderFont(size: 16))
                avatar.frame = CGRect(x: floor((width - 40) / 2), y: 2, width: 40, height: 40)
                avatar.isUserInteractionEnabled = false
                avatar.setPeer(context: self.context, theme: self.data.theme, peer: peer)
                self.pinAvatars.append(avatar)
                button.addSubview(avatar.view)
                let name = UILabel(frame: CGRect(x: 2, y: 44, width: width - 4, height: 18))
                name.text = peer.compactDisplayTitle
                name.font = Font.medium(12)
                name.textColor = self.data.theme.list.itemPrimaryTextColor
                name.textAlignment = .center
                button.addSubview(name)
                button.addTarget(self, action: #selector(self.selected(_:)), for: .touchUpInside)
                self.actions.append { [weak self] in
                    guard let self, let root = self.root, self.pinVisible(peer.id),
                          SkygramLocalPins.contains(account: self.context.account.id.int64, peer: peer.id.toInt64()) else { return }
                    self.context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: root, context: self.context, chatLocation: .peer(peer)))
                }
                button.alpha = 0
                button.transform = CGAffineTransform(translationX: self.card.bounds.midX - button.center.x, y: 16).scaledBy(x: 0.8, y: 0.8)
                self.card.addSubview(button)
                shortcuts.append(button)
            }
            self.pinButtons = shortcuts
            self.spring { [weak self] in
                guard let self else { return }
                self.card.bounds = target
                self.card.center = CGPoint(x: center.x, y: center.y - 36)
                self.card.layoutIfNeeded()
                self.rows.forEach { $0.frame.origin.y += 72 }
                shortcuts.forEach { $0.alpha = 1; $0.transform = .identity }
            }
        }))
    }

    private func clearPins() {
        pinRequest.set(nil)
        pinButtons.forEach { $0.removeFromSuperview() }
        pinButtons.removeAll()
        pinAvatars.removeAll()
        actions.removeAll()
    }

    @objc private func selected(_ sender: UIButton) {
        SkygramTapSound.play()
        guard actions.indices.contains(sender.tag) else { return }
        let action = actions[sender.tag]
        closeMenu()
        feedback.impact(.light)
        action()
    }

    @objc private func closeMenu() {
        guard backdrop.superview != nil else { return }
        menuGeneration += 1
        let token = menuGeneration
        backdrop.isUserInteractionEnabled = false
        spring({ [weak self] in
            guard let self else { return }
            self.card.alpha = 0
            self.card.transform = CGAffineTransform(translationX: 0, y: self.card.bounds.height * 0.4).scaledBy(x: 0.65, y: 0.2)
        }, completion: { [weak self] _ in
            guard let self, self.menuGeneration == token else { return }
            self.clearPins()
            self.backdrop.removeFromSuperview()
            self.card.transform = .identity
        })
    }

    @objc private func dismissImmediately() {
        clearPins()
        menuGeneration += 1
        backdrop.removeFromSuperview()
        card.layer.removeAllAnimations()
        card.transform = .identity
    }

    private func lockApp() {
        let _ = (context.sharedContext.accountManager.accessChallengeData() |> take(1) |> deliverOnMainQueue).startStandalone(next: { [weak self] view in
            guard let self else { return }
            if view.data.isLockable {
                self.context.sharedContext.appLockContext.lock()
            } else {
                let text = self.ru ? "Сначала задайте код-пароль в настройках конфиденциальности." : "First set an app passcode in Privacy and Security."
                self.context.sharedContext.mainWindow?.present(textAlertController(context: self.context, title: nil, text: text, actions: [
                    TextAlertAction(type: .defaultAction, title: self.data.strings.Common_OK, action: {})
                ]), on: .root)
            }
        })
    }

    private func switchAccount() {
        let sheet = ActionSheetController(presentationData: data)
        let items: [ActionSheetItem] = accounts.map { id, title in
            return ActionSheetButtonItem(title: title, color: .accent, action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                self?.context.sharedContext.switchToAccount(id: id, fromSettingsController: nil, withChatListController: nil)
            })
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })
        ])])
        context.sharedContext.mainWindow?.present(sheet, on: .root)
    }
}

private final class SkygramGlassSurface: UIView {
    private let glass = GlassBackgroundView()
    private var darkMode = false
    private var radius: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        glass.isUserInteractionEnabled = false
        addSubview(glass)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshContrast), name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
    }

    @objc private func refreshContrast() { style(dark: darkMode, radius: radius) }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func style(dark: Bool, radius: CGFloat) {
        layer.cornerRadius = radius
        layer.borderColor = UIColor.white.withAlphaComponent(dark ? 0.24 : 0.4).cgColor
        layer.borderWidth = UIAccessibility.isReduceTransparencyEnabled ? 0 : 1 / UIScreen.main.scale
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOffset = CGSize(width: 0, height: 5)
        layer.shadowOpacity = dark ? 0.2 : 0.09
        layer.shadowRadius = 12
        glass.alpha = UIAccessibility.isReduceTransparencyEnabled ? 1 : CGFloat(AyuGramTabBarLayout.settings.glassOpacity / 100)
        self.darkMode = dark
        self.radius = radius
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        let safeRadius = min(radius, min(bounds.width, bounds.height) / 2)
        layer.cornerRadius = safeRadius
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: safeRadius).cgPath
        glass.frame = bounds
        glass.update(size: bounds.size, cornerRadius: safeRadius, isDark: darkMode, tintColor: .init(kind: .panel), transition: .immediate)
    }
}

private struct SkygramPillGeometry {
    let width: CGFloat
    let searchWidth: CGFloat
    var profileWidth: CGFloat { width - 50 - searchWidth }
    var nameWidth: CGFloat { max(0, profileWidth - 56) }

    init(available: CGFloat, nameWidth: CGFloat, search: Bool) {
        searchWidth = search && available >= 180 ? 46 : 0
        width = min(available, max(158, ceil(nameWidth) + 116) + searchWidth)
    }
}

// A reversal must travel far enough from the most recent turning point.
// This keeps jitter and a horizontal flick from switching the bar repeatedly.
private struct SkygramBarScroll {
    var origin: CGFloat = 0

    mutating func update(y: CGFloat, collapsed: Bool) -> Bool? {
        let delta = y - origin
        if (collapsed && delta > 24) || (!collapsed && delta < -32) {
            origin = y
            return !collapsed
        }
        if (collapsed && delta < 0) || (!collapsed && delta > 0) { origin = y }
        return nil
    }
}
