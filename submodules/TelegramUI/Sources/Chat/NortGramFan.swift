import UIKit
import Display
import AccountContext
import ContextUI
import TelegramCore
import SwiftSignalKit
import StickerResources
import TopMessageReactions
import ChatMessageItemCommon
import ChatControllerInteraction
import ChatPresentationInterfaceState
import TelegramPresentationData
import ReactionSelectionNode
import ChatMessageItemView
import AsyncDisplayKit

/// One gesture owns the panel. Releasing outside the targets cancels it.
final class NortGramFan: UIView {
    private let requests = DisposableSet()
    private var cells: [UIView] = []
    private var selection: Int?
    private var origin = CGPoint.zero
    private var isSticker = false
    private var finished = false
    private var hasMoved = false
    private var pick: ((Int) -> Void)?
    private let feedback = UISelectionFeedbackGenerator()

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { return nil }
    deinit { requests.dispose() }

    func load(_ disposable: Disposable) { requests.add(disposable) }

    func show(in host: UIView, point: CGPoint, theme: PresentationTheme, stickers: Bool, cells: [UIView], pick: @escaping (Int) -> Void) {
        guard !finished, !cells.isEmpty, host.window != nil else { return }
        self.pick = pick
        self.origin = point
        self.cells = cells
        self.isSticker = stickers
        let count = CGFloat(cells.count)
        let side = min(stickers ? 68 : 46, floor((host.bounds.width - 32) / count))
        let width = side * count + 12
        let height = side + 12
        let y = point.y - height - 31
        let above = y > host.safeAreaInsets.top
        self.frame = CGRect(x: max(8, min(point.x - width / 2, host.bounds.width - width - 8)), y: above ? y : point.y + 31, width: width, height: height)
        self.backgroundColor = theme.list.itemBlocksBackgroundColor.withAlphaComponent(1)
        self.layer.cornerRadius = min(height / 2, stickers ? 23 : 32)
        self.layer.borderColor = theme.list.itemPrimaryTextColor.withAlphaComponent(0.18).cgColor
        self.layer.borderWidth = UIScreenPixel
        self.layer.shadowOpacity = 0.13
        self.layer.shadowRadius = 12
        self.layer.shadowOffset = CGSize(width: 0, height: 4)
        host.addSubview(self)
        for (i, cell) in cells.enumerated() {
            cell.frame = CGRect(x: 6 + side * CGFloat(i), y: 6, width: side, height: side).insetBy(dx: 3, dy: 3)
            addSubview(cell)
            if !UIAccessibility.isReduceMotionEnabled {
                cell.transform = CGAffineTransform(translationX: (point.x - frame.minX - cell.center.x) * 0.28, y: above ? 12 : -12).scaledBy(x: 0.7, y: 0.7)
                UIView.animate(withDuration: 0.19, delay: Double(i) * 0.013, options: [.beginFromCurrentState, .curveEaseOut], animations: { cell.transform = .identity })
            }
        }
        feedback.prepare()
    }

    func update(_ point: CGPoint) {
        guard let host = superview else { return }
        let local = convert(point, from: host)
        let above = frame.midY < origin.y
        let rise = (above ? -1 : 1) * (point.y - origin.y)
        if abs(point.x - origin.x) > 8 || rise > 10 { hasMoved = true }
        let canSelect = isSticker ? bounds.insetBy(dx: 0, dy: -9).contains(local) : hasMoved && rise > -8 && rise < frame.height + 70
        let next = canSelect ? cells.firstIndex(where: { abs($0.center.x - local.x) <= ($0.bounds.width + 6) / 2 }) : nil
        guard next != selection else { return }
        selection = next
        if next != nil { feedback.selectionChanged() }
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.13, delay: 0, options: [.beginFromCurrentState, .curveEaseOut], animations: {
            for (index, cell) in self.cells.enumerated() {
                cell.transform = index == next ? CGAffineTransform(scaleX: 1.24, y: 1.24) : .identity
                cell.alpha = next == nil || index == next ? 1 : 0.68
            }
        })
    }

    func finish(commit: Bool) {
        guard !finished else { return }
        finished = true
        requests.dispose()
        if commit, superview != nil, let selection, UIApplication.shared.applicationState == .active { pick?(selection) }
        pick = nil
        removeFromSuperview()
    }
}

extension ChatControllerImpl {
    func nortGramBeginReaction(_ message: EngineRawMessage, point: CGPoint, gesture: TapLongTapOrDoubleTapGestureRecognizer) -> Bool {
        guard let view = gesture.view, let window = view.window, self.presentationInterfaceState.interfaceState.selectionState == nil,
              canAddMessageReactions(message: EngineMessage(message)), self.chatLocation.peerId == message.id.peerId,
              !message.areReactionsTags(accountPeerId: self.context.account.peerId) else { return false }
        let fan = NortGramFan()
        self.nortGramReactionFan?.finish(commit: false)
        self.nortGramReactionFan = fan
        let origin = view.convert(point, to: window)
        let favorites = SkygramDialogPreferences(account: context.account.id.int64, peer: message.id.peerId.toInt64()).favorites
        fan.load((topMessageReactions(context: context, message: message, subPeerId: self.chatLocation.threadId.flatMap(EnginePeer.Id.init), ignoreDefault: canBypassRestrictions(chatPresentationInterfaceState: self.presentationInterfaceState), favorites: favorites)
        |> take(1) |> deliverOnMainQueue).startStandalone(next: { [weak self, weak fan, weak window] items in
            guard let self, let fan, let window else { return }
            let emojis = items.compactMap { item -> String? in
                if case let .builtin(emoji) = item.reaction.rawValue { return emoji }
                return nil
            }.prefix(6)
            guard !items.isEmpty else { return }
            var cells: [UIView] = emojis.map { emoji -> UIView in
                let label = UILabel()
                label.font = UIFont.systemFont(ofSize: 28)
                label.textAlignment = .center
                label.text = emoji
                return label
            }
            let more = UIImageView(image: UIImage(systemName: "chevron.down.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 24, weight: .medium)))
            more.tintColor = self.presentationData.theme.list.itemSecondaryTextColor
            more.contentMode = .center
            cells.append(more)
            fan.show(in: window, point: origin, theme: self.presentationData.theme, stickers: false, cells: cells) { [weak self] index in
                guard let self, self.chatLocation.peerId == message.id.peerId, !self.presentAccountFrozenInfoIfNeeded() else { return }
                if index == emojis.count {
                    var anchor: ChatMessageItemView?
                    self.chatDisplayNode.historyNode.forEachItemNode { row in
                        if let row = row as? ChatMessageItemView, row.item?.message.id == message.id { anchor = row }
                    }
                    guard let anchor else { return }
                    self.openMessageContextMenu(message: EngineMessage(message), selectAll: true, node: anchor, frame: anchor.contentFrame(), anyRecognizer: nil, location: nil, expandReactions: true)
                } else {
                    self.controllerInteraction?.updateMessageReaction(message, .reaction(.builtin(emojis[index])), false, nil)
                }
            }
        }))
        gesture.externalUpdated = { [weak window] view, point in
            if let window, let view { fan.update(view.convert(point, to: window)) }
        }
        gesture.externalEnded = { result in fan.finish(commit: result != nil) }
        return true
    }

    func nortGramStickerGesture(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            guard UserDefaults.standard.object(forKey: "nortgram.quickStickers") as? Bool != false,
                  let window = gesture.view?.window, presentationInterfaceState.interfaceState.editMessage == nil else { return }
            let origin = gesture.location(in: window)
            let location = self.chatLocation
            let fan = NortGramFan()
            self.nortGramStickerFan?.finish(commit: false)
            self.nortGramStickerFan = fan
            fan.load((context.engine.nortGramQuickStickers() |> deliverOnMainQueue).startStandalone(next: { [weak self, weak fan, weak window] files in
                guard let self, let fan, let window, self.chatLocation == location else { return }
                if files.isEmpty {
                    self.interfaceInteraction?.openStickers()
                    return
                }
                let cells = files.map { file -> UIImageView in
                    let image = UIImageView()
                    image.contentMode = .scaleAspectFit
                    let size = CGSize(width: 128, height: 128)
                    let signal = file.isAnimatedSticker ? chatMessageAnimatedSticker(account: self.context.account, userLocation: .other, file: file, small: true, size: size, fetched: true) : chatMessageSticker(account: self.context.account, userLocation: .other, file: file, small: true, fetched: true)
                    fan.load((signal |> deliverOnMainQueue).startStandalone(next: { [weak image] transform in
                        image?.image = transform(TransformImageArguments(corners: ImageCorners(), imageSize: (file.dimensions?.cgSize ?? size).aspectFitted(size), boundingSize: size, intrinsicInsets: .zero))?.generateImage()
                    }))
                    return image
                }
                fan.show(in: window, point: origin, theme: self.presentationData.theme, stickers: true, cells: cells) { [weak self] index in
                    guard let self, self.chatLocation == location, cells[index].image != nil else { return }
                    let _ = self.controllerInteraction?.sendSticker(.standalone(media: files[index]), false, false, nil, false, cells[index], cells[index].bounds, nil, [])
                }
            }))
        case .changed:
            if let window = gesture.view?.window { nortGramStickerFan?.update(gesture.location(in: window)) }
        case .ended, .failed, .cancelled:
            nortGramStickerFan?.finish(commit: gesture.state == .ended)
            nortGramStickerFan = nil
        default: break
        }
    }

    func nortGramPerformSwipe(_ message: EngineRawMessage, forward: Bool) {
        guard !message.isCopyProtected(), !message.containsSecretMedia, !presentationInterfaceState.copyProtectionEnabled,
              !presentationInterfaceState.myCopyProtectionEnabled, message.id.peerId.namespace != Namespaces.Peer.SecretChat else { return }
        let group = chatDisplayNode.historyNode.messageGroupInCurrentHistoryView(message.id) ?? [message]
        guard group.allSatisfy({ !$0.isCopyProtected() && !$0.containsSecretMedia }) else { return }
        if !forward && group.count > 1 && group.allSatisfy({ entry in
            entry.media.contains { media in
                if let file = media as? TelegramMediaFile { return file.isVideo && !file.isInstantVideo }
                return media is TelegramMediaImage
            }
        }) {
            // Use each photo's own Telegram action. A grouped menu otherwise saves only its first item.
            for part in group { self.nortGramInvokeMenuAction(messages: [part], forward: false) }
            return
        }
        self.nortGramInvokeMenuAction(messages: group, forward: forward)
    }

    private func nortGramInvokeMenuAction(messages: [EngineRawMessage], forward: Bool) {
        let strings = presentationData.strings
        let names = forward ? [strings.Conversation_ContextMenuForward] : [strings.Stickers_AddToFavorites, strings.Conversation_SaveGif, strings.Gallery_SaveImage, strings.Gallery_SaveVideo, strings.Conversation_SaveToFiles, strings.Conversation_ContextMenuCopy]
        let location = self.chatLocation
        let _ = (contextMenuForChatPresentationInterfaceState(chatPresentationInterfaceState: presentationInterfaceState, context: context, messages: messages, controllerInteraction: controllerInteraction, selectAll: messages.count > 1, interfaceInteraction: interfaceInteraction)
        |> take(1) |> deliverOnMainQueue).startStandalone(next: { [weak self] menu in
            guard let self, self.chatLocation == location, case let .list(items) = menu.content else { return }
            for name in names {
                for item in items {
                    if case let .action(action) = item, action.text == name, let run = action.action {
                        run(ContextMenuActionItem.Action(controller: nil, dismissWithResult: { _ in }, updateAction: { _, _ in }))
                        return
                    }
                }
            }
        })
    }
}
