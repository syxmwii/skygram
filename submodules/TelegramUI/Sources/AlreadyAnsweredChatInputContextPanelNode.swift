import Foundation
import UIKit
import AsyncDisplayKit
import Display
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import AccountContext
import AvatarNode
import ChatPresentationInterfaceState
import ChatControllerInteraction
import ChatInputContextPanelNode
import ComponentFlow
import ComponentDisplayAdapters
import GlassBackgroundComponent

/// Every size, timing and gesture constant of the pill, in one place so they are easy to tweak.
private enum AlreadyAnsweredPill {
    /// Above the input field.
    static let gapAboveInput: CGFloat = 9.0
    static let height: CGFloat = 40.0
    static let leadingPadding: CGFloat = 9.0
    static let trailingPadding: CGFloat = 14.0
    static let avatarSize: CGFloat = 22.0
    static let avatarSpacing: CGFloat = 8.0

    static let badgeHeight: CGFloat = 20.0
    static let badgeMinimumWidth: CGFloat = 20.0
    static let badgeSpacing: CGFloat = 8.0
    static let badgeTrailingPadding: CGFloat = 10.0

    static let shadowOpacity: Float = 0.12
    static let shadowRadius: CGFloat = 8.0
    static let shadowOffset = CGSize(width: 0.0, height: 2.0)

    /// Appear: a long, soft ease-out with no bounce; the content settles rather than pops.
    static let appearDuration: Double = 0.5
    static let appearFadeDuration: Double = 0.3
    static let appearScale: CGFloat = 0.92
    static let appearOffset: CGFloat = 8.0
    static let appearCurve = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
    /// Disappear: shorter, easing in.
    static let disappearDuration: Double = 0.22
    static let disappearScale: CGFloat = 0.95
    static let disappearCurve = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 0.7, 0.2)
    static let updateDuration: Double = 0.4
    /// Several answers: the pill shrinks away towards the floating button that takes over.
    static let handOffDuration: Double = 0.25
    static let handOffScale: CGFloat = 0.6

    /// Released past this share of the width, or flung faster than `dismissVelocity`, the pill flies off.
    static let dismissDistanceFraction: CGFloat = 0.35
    static let dismissVelocity: CGFloat = 800.0
    /// Opacity at the dismiss distance.
    static let dismissedAlpha: CGFloat = 0.3

    static func glassTint() -> GlassBackgroundView.TintColor {
        return .init(kind: .panel)
    }

    static func textFont(_ fontSize: PresentationFontSize) -> UIFont {
        return Font.regular(floor(fontSize.baseDisplaySize * 15.0 / 17.0))
    }

    static func badgeFont() -> UIFont {
        return Font.with(size: 13.0, weight: .semibold, traits: [.monospacedNumbers])
    }
}

/// "Already answered": one glass pill over the bottom of the chat, right-aligned with the input field, with the best
/// answer's author avatar and text, and the number of answers when there are several. It is a context panel so that
/// mentions, commands and hashtags take priority over it the usual way; it floats instead of attaching to the field.
/// Lets the pill's pan begin only for a horizontal drag.
private final class AlreadyAnsweredPanDelegate: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let panRecognizer = gestureRecognizer as? UIPanGestureRecognizer else {
            return true
        }
        let velocity = panRecognizer.velocity(in: panRecognizer.view)
        return abs(velocity.x) > abs(velocity.y)
    }
}

final class AlreadyAnsweredChatInputContextPanelNode: ChatInputContextPanelNode {
    /// Carries the appear/disappear transform, anchored at the bottom-trailing corner, and the swipe offset.
    private let pillView: UIView
    private let backgroundView: GlassBackgroundView
    private let contentView: UIView
    private let avatarNode: AvatarNode
    private let textNode: ImmediateTextNode
    private let badgeView: UIView
    private let badgeTextNode: ImmediateTextNode
    private let panDelegate = AlreadyAnsweredPanDelegate()

    private var answers: [ChatAlreadyAnsweredState.Answer] = []
    private var validLayout: (size: CGSize, leftInset: CGFloat, rightInset: CGFloat, bottomInset: CGFloat, interfaceState: ChatPresentationInterfaceState)?
    private var currentAvatarPeerId: EnginePeer.Id?

    /// The pill has already left (flown off, or turned into the floating button): no disappear animation of its own.
    private var hasLeft = false
    /// How long the fly-off still runs; the panel is removed after it.
    private var leaveDuration: Double = 0.0

    override var floatsOverChat: Bool {
        return true
    }

    override init(context: AccountContext, theme: PresentationTheme, strings: PresentationStrings, fontSize: PresentationFontSize, chatPresentationContext: ChatPresentationContext) {
        self.pillView = UIView()
        self.pillView.layer.anchorPoint = CGPoint(x: 1.0, y: 1.0)
        self.pillView.layer.shadowColor = UIColor.black.cgColor
        self.pillView.layer.shadowOpacity = AlreadyAnsweredPill.shadowOpacity
        self.pillView.layer.shadowRadius = AlreadyAnsweredPill.shadowRadius
        self.pillView.layer.shadowOffset = AlreadyAnsweredPill.shadowOffset
        // The pill's swipe must not start the chat's back swipe.
        self.pillView.disablesInteractiveTransitionGestureRecognizer = true

        self.backgroundView = GlassBackgroundView()
        self.backgroundView.isUserInteractionEnabled = false

        self.contentView = UIView()
        self.contentView.isUserInteractionEnabled = false

        self.avatarNode = AvatarNode(font: avatarPlaceholderFont(size: 10.0))
        self.textNode = ImmediateTextNode()
        self.textNode.maximumNumberOfLines = 1
        self.textNode.truncationType = .end

        self.badgeView = UIView()
        self.badgeView.clipsToBounds = true
        self.badgeTextNode = ImmediateTextNode()
        self.badgeTextNode.displaysAsynchronously = false

        super.init(context: context, theme: theme, strings: strings, fontSize: fontSize, chatPresentationContext: chatPresentationContext)

        self.isOpaque = false

        self.view.addSubview(self.pillView)
        self.pillView.addSubview(self.backgroundView)
        self.pillView.addSubview(self.contentView)
        self.contentView.addSubview(self.avatarNode.view)
        self.contentView.addSubview(self.textNode.view)
        self.contentView.addSubview(self.badgeView)
        self.badgeView.addSubview(self.badgeTextNode.view)

        self.pillView.isAccessibilityElement = true
        self.pillView.accessibilityTraits = [.button]

        let tapRecognizer = UITapGestureRecognizer(target: self, action: #selector(self.tapGesture(_:)))
        self.pillView.addGestureRecognizer(tapRecognizer)
        let panRecognizer = UIPanGestureRecognizer(target: self, action: #selector(self.panGesture(_:)))
        panRecognizer.delegate = self.panDelegate
        self.pillView.addGestureRecognizer(panRecognizer)
    }

    func updateResults(_ answers: [ChatAlreadyAnsweredState.Answer]) {
        let previousFirstId = self.answers.first?.messageId
        let previousCount = self.answers.count
        self.answers = answers
        guard let validLayout = self.validLayout else {
            return
        }
        if previousFirstId != answers.first?.messageId || previousCount != answers.count {
            // Crossfade the content; the width follows with the same spring.
            if let snapshot = self.contentView.snapshotView(afterScreenUpdates: false) {
                snapshot.frame = self.contentView.frame
                self.pillView.addSubview(snapshot)
                snapshot.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.2, removeOnCompletion: false, completion: { [weak snapshot] _ in
                    snapshot?.removeFromSuperview()
                })
                self.contentView.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.2)
            }
            self.updatePill(size: validLayout.size, rightInset: validLayout.rightInset, bottomInset: validLayout.bottomInset, interfaceState: validLayout.interfaceState, transition: .animated(duration: AlreadyAnsweredPill.updateDuration, curve: .customSpring(damping: 110.0, initialVelocity: 0.0)))
        }
    }

    override func updateLayout(size: CGSize, leftInset: CGFloat, rightInset: CGFloat, bottomInset: CGFloat, transition: ContainedViewLayoutTransition, interfaceState: ChatPresentationInterfaceState) {
        let isFirstLayout = self.validLayout == nil
        self.validLayout = (size, leftInset, rightInset, bottomInset, interfaceState)

        self.updatePill(size: size, rightInset: rightInset, bottomInset: bottomInset, interfaceState: interfaceState, transition: isFirstLayout ? .immediate : transition)

        if isFirstLayout {
            self.animateIn()
        }
    }

    private func updatePill(size: CGSize, rightInset: CGFloat, bottomInset: CGFloat, interfaceState: ChatPresentationInterfaceState, transition: ContainedViewLayoutTransition) {
        guard let answer = self.answers.first else {
            return
        }
        let theme = interfaceState.theme
        let strings = interfaceState.strings

        // The input field, in this panel's coordinates.
        let fieldFrame = self.inputFieldFrame ?? CGRect(x: 56.0, y: size.height - bottomInset, width: size.width - 112.0 - rightInset, height: 40.0)

        // Content: avatar, text, and the number of answers when there are several.
        let avatarSize = AlreadyAnsweredPill.avatarSize
        let hasAvatar = answer.peer != nil
        let textLeading = AlreadyAnsweredPill.leadingPadding + (hasAvatar ? avatarSize + AlreadyAnsweredPill.avatarSpacing : 5.0)

        var badgeWidth: CGFloat = 0.0
        var badgeTextSize = CGSize()
        let hasBadge = self.answers.count > 1
        if hasBadge {
            self.badgeTextNode.attributedText = NSAttributedString(string: "\(self.answers.count)", font: AlreadyAnsweredPill.badgeFont(), textColor: theme.chat.inputPanel.actionControlForegroundColor)
            badgeTextSize = self.badgeTextNode.updateLayout(CGSize(width: 100.0, height: 100.0))
            badgeWidth = max(AlreadyAnsweredPill.badgeMinimumWidth, badgeTextSize.width + 12.0)
        }
        let trailingWidth = hasBadge ? AlreadyAnsweredPill.badgeSpacing + badgeWidth + AlreadyAnsweredPill.badgeTrailingPadding : AlreadyAnsweredPill.trailingPadding

        let answerText = answer.text.replacingOccurrences(of: "\n", with: " ")
        self.textNode.attributedText = NSAttributedString(string: answerText, font: AlreadyAnsweredPill.textFont(interfaceState.fontSize), textColor: theme.chat.inputPanel.primaryTextColor)
        let maximumWidth = fieldFrame.width
        let textSize = self.textNode.updateLayout(CGSize(width: max(1.0, maximumWidth - textLeading - trailingWidth), height: 100.0))

        let pillSize = CGSize(width: ceil(min(maximumWidth, textLeading + textSize.width + trailingWidth)), height: AlreadyAnsweredPill.height)
        let pillFrame = CGRect(x: fieldFrame.maxX - pillSize.width, y: fieldFrame.minY - AlreadyAnsweredPill.gapAboveInput - pillSize.height, width: pillSize.width, height: pillSize.height)

        // Anchored at the bottom-trailing corner.
        transition.updateBounds(layer: self.pillView.layer, bounds: CGRect(origin: CGPoint(), size: pillSize))
        transition.updatePosition(layer: self.pillView.layer, position: CGPoint(x: pillFrame.maxX, y: pillFrame.maxY))
        self.pillView.layer.shadowPath = UIBezierPath(roundedRect: CGRect(origin: CGPoint(), size: pillSize), cornerRadius: pillSize.height * 0.5).cgPath

        transition.updateFrame(view: self.backgroundView, frame: CGRect(origin: CGPoint(), size: pillSize))
        self.backgroundView.update(size: pillSize, cornerRadius: pillSize.height * 0.5, isDark: theme.overallDarkAppearance, tintColor: AlreadyAnsweredPill.glassTint(), transition: ComponentTransition(transition))
        transition.updateFrame(view: self.contentView, frame: CGRect(origin: CGPoint(), size: pillSize))

        if let peer = answer.peer {
            let avatarFrame = CGRect(x: AlreadyAnsweredPill.leadingPadding, y: floor((pillSize.height - avatarSize) / 2.0), width: avatarSize, height: avatarSize)
            self.avatarNode.frame = avatarFrame
            self.avatarNode.updateSize(size: avatarFrame.size)
            if self.currentAvatarPeerId != peer.id {
                self.currentAvatarPeerId = peer.id
                self.avatarNode.setPeer(context: self.context, theme: theme, peer: peer, emptyColor: theme.list.mediaPlaceholderColor)
            }
        }
        self.avatarNode.isHidden = !hasAvatar
        self.textNode.frame = CGRect(origin: CGPoint(x: textLeading, y: floor((pillSize.height - textSize.height) / 2.0)), size: textSize)

        self.badgeView.isHidden = !hasBadge
        if hasBadge {
            let badgeFrame = CGRect(x: pillSize.width - AlreadyAnsweredPill.badgeTrailingPadding - badgeWidth, y: floor((pillSize.height - AlreadyAnsweredPill.badgeHeight) / 2.0), width: badgeWidth, height: AlreadyAnsweredPill.badgeHeight)
            transition.updateFrame(view: self.badgeView, frame: badgeFrame)
            self.badgeView.backgroundColor = theme.chat.inputPanel.actionControlFillColor
            self.badgeView.layer.cornerRadius = AlreadyAnsweredPill.badgeHeight * 0.5
            self.badgeTextNode.frame = CGRect(origin: CGPoint(x: floor((badgeWidth - badgeTextSize.width) / 2.0), y: floor((AlreadyAnsweredPill.badgeHeight - badgeTextSize.height) / 2.0)), size: badgeTextSize)
        }

        self.pillView.accessibilityLabel = answer.customName ?? answer.peer?.displayTitle(strings: strings, displayOrder: interfaceState.nameDisplayOrder) ?? ""
        self.pillView.accessibilityValue = answer.text
        self.pillView.accessibilityHint = strings.Chat_AlreadyAnswered_AccessibilityHint
    }

    // MARK: - Appearance

    /// Grows out of the input area, from the bottom-trailing corner.
    private func animateIn() {
        let layer = self.pillView.layer
        let curve = AlreadyAnsweredPill.appearCurve
        layer.animate(from: AlreadyAnsweredPill.appearScale as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", timingFunction: CAMediaTimingFunctionName.easeOut.rawValue, duration: AlreadyAnsweredPill.appearDuration, mediaTimingFunction: curve)
        layer.animate(from: NSValue(cgPoint: CGPoint(x: 0.0, y: AlreadyAnsweredPill.appearOffset)), to: NSValue(cgPoint: CGPoint()), keyPath: "position", timingFunction: CAMediaTimingFunctionName.easeOut.rawValue, duration: AlreadyAnsweredPill.appearDuration, mediaTimingFunction: curve, additive: true)
        layer.animate(from: 0.0 as NSNumber, to: 1.0 as NSNumber, keyPath: "opacity", timingFunction: CAMediaTimingFunctionName.easeOut.rawValue, duration: AlreadyAnsweredPill.appearFadeDuration)
    }

    override func animateOut(completion: @escaping () -> Void) {
        if self.hasLeft {
            if self.leaveDuration > 0.0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + self.leaveDuration, execute: completion)
            } else {
                completion()
            }
            return
        }
        let layer = self.pillView.layer
        let duration = AlreadyAnsweredPill.disappearDuration
        let curve = AlreadyAnsweredPill.disappearCurve
        layer.animate(from: 1.0 as NSNumber, to: AlreadyAnsweredPill.disappearScale as NSNumber, keyPath: "transform.scale", timingFunction: CAMediaTimingFunctionName.easeIn.rawValue, duration: duration, mediaTimingFunction: curve, removeOnCompletion: false)
        layer.animate(from: NSValue(cgPoint: CGPoint()), to: NSValue(cgPoint: CGPoint(x: 0.0, y: AlreadyAnsweredPill.appearOffset * 0.5)), keyPath: "position", timingFunction: CAMediaTimingFunctionName.easeIn.rawValue, duration: duration, mediaTimingFunction: curve, removeOnCompletion: false, additive: true)
        layer.animate(from: (layer.presentation()?.opacity ?? layer.opacity) as NSNumber, to: 0.0 as NSNumber, keyPath: "opacity", timingFunction: CAMediaTimingFunctionName.easeIn.rawValue, duration: duration, mediaTimingFunction: curve, removeOnCompletion: false, completion: { _ in
            completion()
        })
    }

    // MARK: - Gestures

    @objc private func tapGesture(_ recognizer: UITapGestureRecognizer) {
        guard case .ended = recognizer.state, let first = self.answers.first, !self.hasLeft else {
            return
        }
        if self.answers.count > 1 {
            // The pill shrinks away towards its trailing corner, where the floating button for the rest appears.
            self.hasLeft = true
            self.leaveDuration = AlreadyAnsweredPill.handOffDuration
            let layer = self.pillView.layer
            layer.animateScale(from: 1.0, to: AlreadyAnsweredPill.handOffScale, duration: AlreadyAnsweredPill.handOffDuration, timingFunction: CAMediaTimingFunctionName.easeInEaseOut.rawValue, removeOnCompletion: false)
            layer.animateAlpha(from: 1.0, to: 0.0, duration: AlreadyAnsweredPill.handOffDuration, timingFunction: CAMediaTimingFunctionName.easeInEaseOut.rawValue, removeOnCompletion: false)
            self.interfaceInteraction?.alreadyAnsweredAction(.openSeveral(self.answers.map(\.messageId)))
        } else {
            self.interfaceInteraction?.alreadyAnsweredAction(.open(first.messageId))
        }
    }

    @objc private func panGesture(_ recognizer: UIPanGestureRecognizer) {
        let width = max(1.0, self.pillView.bounds.width)
        let threshold = width * AlreadyAnsweredPill.dismissDistanceFraction
        let translation = recognizer.translation(in: self.view).x
        switch recognizer.state {
        case .changed:
            self.pillView.transform = CGAffineTransform(translationX: translation, y: 0.0)
            let progress = min(1.0, abs(translation) / threshold)
            self.pillView.alpha = 1.0 - (1.0 - AlreadyAnsweredPill.dismissedAlpha) * progress
        case .ended, .cancelled:
            let velocity = recognizer.velocity(in: self.view).x
            let dismissing = recognizer.state == .ended && (abs(translation) > threshold || abs(velocity) > AlreadyAnsweredPill.dismissVelocity)
            if dismissing {
                let direction: CGFloat = (translation + velocity * 0.1) < 0.0 ? -1.0 : 1.0
                let distance = self.view.bounds.width + width
                self.hasLeft = true
                self.leaveDuration = 0.25
                UIView.animate(withDuration: 0.25, delay: 0.0, options: [.curveEaseOut], animations: {
                    self.pillView.transform = CGAffineTransform(translationX: direction * distance, y: 0.0)
                    self.pillView.alpha = 0.0
                })
                self.interfaceInteraction?.alreadyAnsweredAction(.dismiss)
            } else {
                UIView.animate(withDuration: 0.4, delay: 0.0, usingSpringWithDamping: 0.75, initialSpringVelocity: 0.0, options: [.allowUserInteraction], animations: {
                    self.pillView.transform = .identity
                    self.pillView.alpha = 1.0
                })
            }
        default:
            break
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // Only the pill takes touches; around it the chat stays interactive.
        guard !self.hasLeft, self.pillView.frame.contains(point) else {
            return nil
        }
        return self.pillView
    }

    override var topItemFrame: CGRect? {
        return self.pillView.frame
    }
}
