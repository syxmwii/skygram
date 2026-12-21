import UIKit
import Foundation
import Display
import AccountContext
import TelegramCore
import ChatPresentationInterfaceState
import TelegramPresentationData
import PresentationDataUtils
import UndoUI
import SwiftSignalKit
import ChatMessageItemView
import ChatControllerInteraction
import AvatarNode
import AsyncDisplayKit
import ContextUI

extension ChatControllerImpl {
    var nortGramShouldKeepPosition: Bool {
        guard UserDefaults.standard.object(forKey: "nortgram.stayOnReply") as? Bool != false,
              presentationInterfaceState.subject == nil, presentationInterfaceState.search == nil,
              presentationInterfaceState.interfaceState.editMessage == nil else { return false }
        switch chatDisplayNode.historyNode.visibleContentOffset() {
        case .unknown: return true
        case let .known(offset): return offset > 100
        case .none: return false
        }
    }

    func nortGramShowReplyLink(_ id: EngineMessage.Id, correlation: Int64?, original: EngineMessage.Id?) {
        guard self.view.window != nil else { return }
        if let original {
            self.nortGramReplies.removeAll { $0.original == original }
            self.nortGramReplies.append((original, id, correlation))
            if self.nortGramReplies.count > 50 { self.nortGramReplies.removeFirst() }
        }
        let button = chatDisplayNode.navigateButtons.downButton
        if !button.isHidden, !UIAccessibility.isReduceMotionEnabled, !presentationData.reduceMotion,
           let source = chatDisplayNode.sendButtonFrame() ?? chatDisplayNode.currentInputPanelFrame() {
            let destination = button.view.convert(button.bounds, to: chatDisplayNode.view)
            let drop = UIView(frame: CGRect(x: source.midX - 10, y: source.midY - 10, width: 20, height: 20))
            drop.backgroundColor = presentationData.theme.list.itemAccentColor
            drop.layer.cornerRadius = 10
            drop.isUserInteractionEnabled = false
            chatDisplayNode.view.addSubview(drop)
            UIView.animate(withDuration: 0.26, delay: 0, options: [.curveEaseIn, .beginFromCurrentState], animations: {
                drop.center = CGPoint(x: destination.midX, y: destination.midY)
                drop.transform = CGAffineTransform(scaleX: 0.52, y: 0.84)
                drop.alpha = 0.2
            }, completion: { [weak button] _ in
                drop.removeFromSuperview()
                button?.imageView.layer.animateScale(from: 0.74, to: 1.0, duration: 0.25, timingFunction: kCAMediaTimingFunctionSpring)
            })
        }
        let data = self.presentationData
        let location = self.chatLocation
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        self.present(UndoOverlayController(presentationData: data, content: .info(title: nil, text: original == nil ? (ru ? "Сообщение отправляется" : "Sending message") : (ru ? "Ваш ответ" : "Your reply"), timeout: 5.0, customUndoText: ru ? "Перейти" : "View"), elevatedLayout: false, animateInAsReplacement: true, action: { [weak self] action in
            guard let self, self.chatLocation == location, case .undo = action else { return false }
            let target = correlation.flatMap { self.context.engine.messages.synchronouslyLookupCorrelationId(correlationId: $0) } ?? id
            self.navigateToMessage(from: nil, to: .id(target, NavigateToMessageParams(timestamp: nil, quote: nil)), forceInCurrentChat: true)
            return true
        }), in: .current)
    }

    func nortGramReplyMenuItem(for id: EngineMessage.Id) -> ContextMenuItem? {
        guard UserDefaults.standard.object(forKey: "nortgram.stayOnReply") as? Bool != false,
              let reply = self.nortGramReplies.last(where: { $0.original == id }) else { return nil }
        let location = self.chatLocation
        let title = self.presentationData.strings.baseLanguageCode.hasPrefix("ru") ? "Перейти к моему ответу" : "Go to my reply"
        return .action(ContextMenuActionItem(text: title, icon: { theme in
            UIImage(systemName: "arrow.turn.down.right")?.withTintColor(theme.contextMenu.primaryColor, renderingMode: .alwaysOriginal)
        }, action: { [weak self] _, dismiss in
            dismiss(.default)
            guard let self, self.chatLocation == location else { return }
            let target = reply.correlation.flatMap { self.context.engine.messages.synchronouslyLookupCorrelationId(correlationId: $0) } ?? reply.sent
            self.navigateToMessage(from: nil, to: .id(target, NavigateToMessageParams(timestamp: nil, quote: nil)), forceInCurrentChat: true)
        }))
    }

    private var nortGramCooldownKey: String? {
        guard let id = self.chatLocation.peerId, id.namespace == Namespaces.Peer.CloudUser, id != context.account.peerId else { return nil }
        return "nortgram.cooldown.\(context.account.id.int64).\(id.toInt64())"
    }

    var nortGramCooldownUntil: Date? {
        guard let key = nortGramCooldownKey, let date = UserDefaults.standard.object(forKey: key) as? Date, date > Date() else { return nil }
        return date
    }

    var nortGramCoolingDown: Bool {
        return nortGramCooldownUntil != nil
    }

    func nortGramChooseCooldown() {
        guard let key = nortGramCooldownKey else { return }
        let data = presentationData
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        let sheet = ActionSheetController(presentationData: data)
        let now = Date()
        let morning = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 9, minute: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(8 * 3600)
        var choices: [(String, Date?)] = [(ru ? "На час" : "One hour", now.addingTimeInterval(3600)), (ru ? "На 8 часов" : "Eight hours", now.addingTimeInterval(28800)), (ru ? "До 09:00" : "Until 09:00", morning)]
        if nortGramCooldownUntil != nil { choices.append((ru ? "Выключить паузу" : "Disable cooldown", nil)) }
        var rows: [ActionSheetItem] = [ActionSheetTextItem(title: ru ? "Перед отправкой в этом чате потребуется короткая проверка реакции. Настройка действует на этом устройстве." : "Sending in this chat will require a quick reflex check on this device.")]
        for (title, date) in choices {
            rows.append(ActionSheetButtonItem(title: title, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                UserDefaults.standard.set(date, forKey: key)
            }))
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: rows), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])])
        present(sheet, in: .window(.root))
    }

    func nortGramInterceptSend(_ send: @escaping () -> Void) -> Bool {
        guard nortGramCoolingDown else { return false }
        guard self.nortGramCheck == nil, let host = self.view.window else { return true }
        let location = self.chatLocation
        let check = NortGramReflexView(frame: host.bounds, data: presentationData) { [weak self] in
            guard let self, self.view.window != nil, self.chatLocation == location, UIApplication.shared.applicationState == .active else { return }
            send()
        }
        self.nortGramCheck = check
        host.addSubview(check)
        return true
    }

    var nortGramIsGroup: Bool {
        if let channel = presentationInterfaceState.renderedPeer?.peer as? TelegramChannel, case .group = channel.info { return true }
        return presentationInterfaceState.renderedPeer?.peer is TelegramGroup
    }

    func nortGramStartParty() {
        guard nortGramIsGroup, self.nortGramParty == nil, !UIAccessibility.isReduceMotionEnabled, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
        let party = NortGramPartyView(frame: chatDisplayNode.view.bounds)
        chatDisplayNode.view.addSubview(party)
        self.nortGramParty = party
        var participants: [EnginePeer] = []
        self.chatDisplayNode.historyNode.forEachItemNode { row in
            guard participants.count < 6, let row = row as? ChatMessageItemView,
                  let message = row.item?.message, let author = message.author as? TelegramUser,
                  !participants.contains(where: { $0.id == author.id }),
                  row.view.convert(row.bounds, to: party).intersects(party.bounds) else { return }
            participants.append(.user(author))
        }
        party.play(context: self.context, theme: self.presentationData.theme, participants: participants)
    }
}

final class NortGramReflexView: UIView {
    private let title = UILabel()
    private let target = UIButton(type: .system)
    private let cancel = UIButton(type: .system)
    private var hits = 0
    private var lastHit: TimeInterval = 0
    private let ru: Bool
    private let proceed: () -> Void

    init(frame: CGRect, data: PresentationData, proceed: @escaping () -> Void) {
        self.proceed = proceed
        self.ru = data.strings.baseLanguageCode.hasPrefix("ru")
        super.init(frame: frame)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backgroundColor = data.theme.list.blocksBackgroundColor.withAlphaComponent(1)
        accessibilityViewIsModal = true
        title.numberOfLines = 0
        title.textAlignment = .center
        title.font = UIFont.preferredFont(forTextStyle: .headline)
        title.textColor = data.theme.list.itemPrimaryTextColor
        addSubview(title)
        target.backgroundColor = data.theme.list.itemAccentColor
        target.setTitleColor(data.theme.list.itemBlocksBackgroundColor, for: .normal)
        target.layer.cornerRadius = 32
        target.titleLabel?.font = UIFont.monospacedDigitSystemFont(ofSize: 24, weight: .semibold)
        target.addTarget(self, action: #selector(hit), for: .touchUpInside)
        addSubview(target)
        cancel.setTitle(data.strings.Common_Cancel, for: .normal)
        cancel.tintColor = data.theme.list.itemAccentColor
        cancel.addTarget(self, action: #selector(cancelled), for: .touchUpInside)
        addSubview(cancel)
        NotificationCenter.default.addObserver(self, selector: #selector(cancelled), name: UIApplication.willResignActiveNotification, object: nil)
        refresh()
    }

    required init?(coder: NSCoder) { return nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        title.frame = CGRect(x: 18, y: safeAreaInsets.top + 10, width: bounds.width - 36, height: 92)
        cancel.frame = CGRect(x: 16, y: bounds.height - safeAreaInsets.bottom - 64, width: bounds.width - 32, height: 52)
        let height = max(0, cancel.frame.minY - title.frame.maxY - 74)
        let x = UIAccessibility.isVoiceOverRunning ? bounds.midX : CGFloat.random(in: 40 ... max(40, bounds.width - 40))
        target.bounds.size = CGSize(width: 64, height: 64)
        target.center = CGPoint(x: x, y: title.frame.maxY + 36 + CGFloat.random(in: 0 ... height))
    }

    private func refresh() {
        title.text = ru ? "Ночная пауза · \(hits)/6\nДля отправки нажмите на круг 6 раз. Между нажатиями — до 2 секунд." : "Cooldown · \(hits)/6\nTo send, tap the circle six times, within two seconds of each tap."
        target.setTitle(String(hits + 1), for: .normal)
        setNeedsLayout()
    }

    @objc private func cancelled() { removeFromSuperview() }
    @objc private func hit() {
        let now = ProcessInfo.processInfo.systemUptime
        if !UIAccessibility.isVoiceOverRunning && now - lastHit > 2 { hits = 0 }
        lastHit = now
        hits += 1
        if hits == 6 {
            target.isEnabled = false
            removeFromSuperview()
            proceed()
        } else { refresh() }
    }
}

/// Only the avatars intercept taps. The rest of the overlay leaves the chat usable.
final class NortGramPartyView: UIView {
    private var avatars: [AvatarNode] = []
    private var targets: [UIButton] = []

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard alpha > 0.1, !isHidden else { return nil }
        return targets.first { ($0.layer.presentation()?.frame ?? $0.frame).contains(point) }
    }

    @objc private func bounce(_ button: UIButton) {
        guard !UIAccessibility.isReduceMotionEnabled else { removeFromSuperview(); return }
        let pulse = CAKeyframeAnimation(keyPath: "transform.scale")
        pulse.values = [1, 0.8, 1.28, 1]
        pulse.duration = 0.35
        button.layer.add(pulse, forKey: "bounce")
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func play(context: AccountContext, theme: PresentationTheme, participants: [EnginePeer]) {
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let origin = CGPoint(x: bounds.midX, y: safeAreaInsets.top + 82)
        let ball = UILabel(frame: CGRect(x: origin.x - 32, y: origin.y - 32, width: 64, height: 64))
        ball.text = "🪩"
        ball.textAlignment = .center
        ball.font = UIFont.systemFont(ofSize: 48)
        addSubview(ball)
        let colors: [UIColor] = [.systemPink, .systemTeal, .systemPurple, .systemOrange]
        for i in 0 ..< 12 {
            let beam = CAGradientLayer()
            beam.colors = [colors[i % 4].withAlphaComponent(0.23).cgColor, UIColor.clear.cgColor]
            beam.bounds = CGRect(x: 0, y: 0, width: 56, height: bounds.height)
            beam.anchorPoint = CGPoint(x: 0.5, y: 0)
            beam.position = origin
            let rotation = CABasicAnimation(keyPath: "transform.rotation.z")
            let start = CGFloat(i) * .pi / 6
            rotation.fromValue = start
            rotation.toValue = start + .pi * 2
            rotation.duration = 4
            rotation.repeatCount = 2
            beam.add(rotation, forKey: "spin")
            layer.insertSublayer(beam, at: 0)
        }
        for (index, peer) in participants.enumerated() {
            let button = UIButton(type: .custom)
            let row = index / 3
            let count = min(3, participants.count - row * 3)
            let x = bounds.width * (CGFloat(index % 3 + 1) / CGFloat(count + 1))
            let y = origin.y + CGFloat(row + 1) * min(90, max(48, (bounds.height - origin.y - 120) / 3))
            button.frame = CGRect(x: x - 24, y: y - 24, width: 48, height: 48)
            button.isAccessibilityElement = false
            let node = AvatarNode(font: avatarPlaceholderFont(size: 19))
            node.frame = button.bounds
            node.isUserInteractionEnabled = false
            node.setPeer(context: context, theme: theme, peer: peer, displayDimensions: button.bounds.size)
            button.addSubview(node.view)
            avatars.append(node)
            targets.append(button)
            addSubview(button)
            button.addTarget(self, action: #selector(bounce(_:)), for: .touchUpInside)
            let dance = CABasicAnimation(keyPath: "position.y")
            dance.fromValue = y + 6
            dance.toValue = y - 6
            dance.duration = 0.32 + Double(index % 3) * 0.06
            dance.autoreverses = true
            dance.repeatCount = .infinity
            dance.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            button.layer.add(dance, forKey: "dance")
        }
        UIView.animate(withDuration: 0.45, delay: 6.5, options: [.allowUserInteraction], animations: { self.alpha = 0 }, completion: { _ in self.removeFromSuperview() })
    }
}
