import Foundation
import UIKit
import Display
import ComponentFlow
import TelegramPresentationData
import GlassBackgroundComponent

/// The list of voice effects, grown out of the voice effects button: its glass circle stretches up and to the left into
/// a panel, the effects come in one after another from the button's corner, and picking one sends the panel back into
/// the button, the effect's colored badge flying into its circle.
///
/// The view covers everything above the input panel: a tap outside the glass closes it.
public final class VoiceEffectsPanelView: UIView, UIGestureRecognizerDelegate {
    private final class RowView: UIControl {
        let effect: VoiceEffect
        let highlightView: UIView
        let badgeView: UIView
        let iconView: UIImageView
        let titleLabel: UILabel

        init(effect: VoiceEffect, theme: PresentationTheme, strings: PresentationStrings) {
            self.effect = effect

            self.highlightView = UIView()
            self.highlightView.isUserInteractionEnabled = false
            self.highlightView.backgroundColor = theme.contextMenu.itemHighlightedBackgroundColor
            self.highlightView.layer.cornerRadius = 14.0
            self.highlightView.alpha = 0.0

            self.badgeView = UIView()
            self.badgeView.isUserInteractionEnabled = false
            self.badgeView.backgroundColor = effect.color
            self.badgeView.layer.cornerRadius = VoiceEffectsPanelView.badgeSize * 0.5

            self.iconView = UIImageView(image: VoiceEffectIcons.image(for: effect, pointSize: 14.0))
            self.iconView.tintColor = .white

            self.titleLabel = UILabel()
            self.titleLabel.text = effect.title(strings: strings)
            self.titleLabel.font = Font.regular(17.0)
            self.titleLabel.textColor = theme.contextMenu.primaryColor
            self.titleLabel.isUserInteractionEnabled = false

            super.init(frame: CGRect())

            self.addSubview(self.highlightView)
            self.addSubview(self.badgeView)
            self.badgeView.addSubview(self.iconView)
            self.addSubview(self.titleLabel)

            self.isAccessibilityElement = true
            self.accessibilityLabel = self.titleLabel.text
            self.accessibilityTraits = [.button]
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func layout(size: CGSize) {
            self.highlightView.frame = CGRect(origin: CGPoint(), size: size)
            let badgeSize = VoiceEffectsPanelView.badgeSize
            self.badgeView.bounds = CGRect(origin: CGPoint(), size: CGSize(width: badgeSize, height: badgeSize))
            self.badgeView.center = CGPoint(x: 10.0 + badgeSize * 0.5, y: size.height * 0.5)
            if let image = self.iconView.image {
                self.iconView.bounds = CGRect(origin: CGPoint(), size: image.size)
                self.iconView.center = CGPoint(x: badgeSize * 0.5, y: badgeSize * 0.5)
            }
            let titleSize = self.titleLabel.sizeThatFits(CGSize(width: size.width, height: size.height))
            self.titleLabel.frame = CGRect(origin: CGPoint(x: 10.0 + badgeSize + 12.0, y: floorToScreenPixels((size.height - titleSize.height) * 0.5)), size: titleSize)
        }

        override var isHighlighted: Bool {
            didSet {
                if self.isHighlighted == oldValue {
                    return
                }
                // The row lights up under the finger and its badge gives way a little.
                if self.isHighlighted {
                    self.highlightView.layer.removeAnimation(forKey: "opacity")
                    self.highlightView.alpha = 1.0
                    self.highlightView.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.1)
                    self.badgeView.layer.animateScale(from: 1.0, to: 0.88, duration: 0.14, removeOnCompletion: false)
                } else {
                    self.highlightView.alpha = 0.0
                    self.highlightView.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.24)
                    self.badgeView.layer.animateSpring(from: 0.88 as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", duration: 0.45, damping: 60.0)
                }
            }
        }
    }

    public static let badgeSize: CGFloat = 30.0
    private static let width: CGFloat = 232.0
    private static let headerHeight: CGFloat = 34.0
    private static let rowHeight: CGFloat = 44.0
    private static let minimumRowHeight: CGFloat = 32.0
    private static let bottomInset: CGFloat = 6.0
    private static let cornerRadius: CGFloat = 26.0

    private let theme: PresentationTheme
    private let sourceFrame: CGRect
    private let panelFrame: CGRect
    private let rowHeight: CGFloat
    private var selectedEffect: VoiceEffect

    private let glassView: GlassBackgroundView
    private let contentView: UIView
    private let contentMaskView: UIView
    private let headerLabel: UILabel
    private var rows: [RowView] = []
    private let checkView: UIImageView

    private var isDismissing = false

    /// An effect was picked (the panel then goes back into the button).
    public var effectSelected: ((VoiceEffect) -> Void)?
    /// The panel is almost back in the button: the button shows again in its place.
    public var dismissed: (() -> Void)?

    /// `sourceFrame`: the glass circle of the button, in the coordinates this view will have (`frame`); `minY`: how high
    /// the panel may go (below the status bar). The panel grows up out of the button; where there is no room for that
    /// (a phone in landscape), it opens to the left of the button, as tall as the screen allows.
    public init(frame: CGRect, sourceFrame: CGRect, minY: CGFloat, theme: PresentationTheme, strings: PresentationStrings, selectedEffect: VoiceEffect) {
        self.theme = theme
        self.sourceFrame = sourceFrame
        self.selectedEffect = selectedEffect

        let count = CGFloat(VoiceEffect.allCases.count)
        let chrome = VoiceEffectsPanelView.headerHeight + VoiceEffectsPanelView.bottomInset
        let maxY = frame.height - 6.0
        let roomAbove = sourceFrame.maxY - minY - chrome
        if roomAbove >= VoiceEffectsPanelView.minimumRowHeight * count {
            self.rowHeight = min(VoiceEffectsPanelView.rowHeight, floor(roomAbove / count))
            let height = chrome + self.rowHeight * count
            let panelX = max(8.0, sourceFrame.maxX - VoiceEffectsPanelView.width)
            self.panelFrame = CGRect(x: panelX, y: sourceFrame.maxY - height, width: sourceFrame.maxX - panelX, height: height)
        } else {
            let roomBeside = maxY - minY - chrome
            self.rowHeight = max(VoiceEffectsPanelView.minimumRowHeight, min(VoiceEffectsPanelView.rowHeight, floor(roomBeside / count)))
            let height = chrome + self.rowHeight * count
            let panelX = max(8.0, sourceFrame.minX - 10.0 - VoiceEffectsPanelView.width)
            let panelY = max(minY, min(sourceFrame.maxY, maxY) - height)
            self.panelFrame = CGRect(x: panelX, y: panelY, width: VoiceEffectsPanelView.width, height: height)
        }

        self.glassView = GlassBackgroundView()
        self.glassView.isUserInteractionEnabled = false

        self.contentView = UIView()
        self.contentMaskView = UIView()
        self.contentMaskView.backgroundColor = .black
        self.contentView.mask = self.contentMaskView

        self.headerLabel = UILabel()
        self.headerLabel.text = strings.VoiceEffect_Title
        self.headerLabel.font = Font.regular(13.0)
        self.headerLabel.textColor = theme.contextMenu.secondaryColor

        self.checkView = UIImageView(image: VoiceEffectIcons.checkmark(pointSize: 15.0))
        self.checkView.tintColor = theme.chat.inputPanel.panelControlAccentColor
        self.checkView.isUserInteractionEnabled = false

        super.init(frame: frame)

        self.addSubview(self.glassView)
        self.addSubview(self.contentView)
        self.contentView.addSubview(self.headerLabel)

        for effect in VoiceEffect.allCases {
            let row = RowView(effect: effect, theme: theme, strings: strings)
            row.addTarget(self, action: #selector(self.rowPressed(_:)), for: .touchUpInside)
            self.rows.append(row)
            self.contentView.addSubview(row)
        }
        self.contentView.addSubview(self.checkView)

        self.layoutContent()

        self.accessibilityViewIsModal = true
        let outsideTap = UITapGestureRecognizer(target: self, action: #selector(self.outsideTapped))
        outsideTap.delegate = self
        self.addGestureRecognizer(outsideTap)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func rowFrame(index: Int) -> CGRect {
        return CGRect(x: 6.0, y: VoiceEffectsPanelView.headerHeight + self.rowHeight * CGFloat(index), width: self.panelFrame.width - 12.0, height: self.rowHeight)
    }

    private func checkFrame(index: Int) -> CGRect {
        let rowFrame = self.rowFrame(index: index)
        let size = self.checkView.image?.size ?? CGSize(width: 16.0, height: 16.0)
        return CGRect(origin: CGPoint(x: rowFrame.maxX - 14.0 - size.width, y: rowFrame.midY - size.height * 0.5), size: size)
    }

    private func layoutContent() {
        self.contentView.frame = self.panelFrame
        let headerSize = self.headerLabel.sizeThatFits(self.panelFrame.size)
        self.headerLabel.frame = CGRect(origin: CGPoint(x: 18.0, y: floorToScreenPixels((VoiceEffectsPanelView.headerHeight - headerSize.height) * 0.5) + 3.0), size: headerSize)
        for (index, row) in self.rows.enumerated() {
            let frame = self.rowFrame(index: index)
            row.bounds = CGRect(origin: CGPoint(), size: frame.size)
            row.center = CGPoint(x: frame.midX, y: frame.midY)
            row.layout(size: frame.size)
        }
        if let index = VoiceEffect.allCases.firstIndex(of: self.selectedEffect) {
            let frame = self.checkFrame(index: index)
            self.checkView.bounds = CGRect(origin: CGPoint(), size: frame.size)
            self.checkView.center = CGPoint(x: frame.midX, y: frame.midY)
            self.rows[index].accessibilityTraits = [.button, .selected]
        }
    }

    override public func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if self.isDismissing {
            return nil
        }
        if self.panelFrame.contains(point) {
            for row in self.rows {
                let local = self.convert(point, to: row)
                if row.bounds.contains(local) {
                    return row
                }
            }
            return self.contentView
        }
        // Outside: the tap closes the panel.
        return self
    }

    // MARK: - Opening

    private var morphTransition: ComponentTransition {
        return ComponentTransition(animation: .curve(duration: 0.52, curve: .bounce(stiffness: 900.0, damping: 98.0)))
    }

    /// The button's circle grows into the panel; the header and the effects come in from the button's corner.
    public func animateIn() {
        let isDark = self.theme.overallDarkAppearance
        self.glassView.frame = self.sourceFrame
        self.glassView.update(size: self.sourceFrame.size, cornerRadius: self.sourceFrame.height * 0.5, isDark: isDark, tintColor: .init(kind: .panel), transition: .immediate)
        let sourceInContent = self.sourceFrame.offsetBy(dx: -self.panelFrame.minX, dy: -self.panelFrame.minY)
        self.contentMaskView.frame = sourceInContent
        self.contentMaskView.layer.cornerRadius = sourceInContent.height * 0.5

        let transition = self.morphTransition
        transition.setFrame(view: self.glassView, frame: self.panelFrame)
        self.glassView.update(size: self.panelFrame.size, cornerRadius: VoiceEffectsPanelView.cornerRadius, isDark: isDark, tintColor: .init(kind: .panel), transition: transition)
        transition.setFrame(view: self.contentMaskView, frame: CGRect(origin: CGPoint(), size: self.panelFrame.size))
        transition.setCornerRadius(layer: self.contentMaskView.layer, cornerRadius: VoiceEffectsPanelView.cornerRadius)

        // The header drops in at the top.
        self.headerLabel.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.25, delay: 0.16)
        self.headerLabel.layer.animatePosition(from: CGPoint(x: 0.0, y: 8.0), to: CGPoint(), duration: 0.45, delay: 0.16, timingFunction: kCAMediaTimingFunctionSpring, additive: true)
        animateBlurIn(self.headerLabel.layer, radius: 4.0, duration: 0.3, delay: 0.16)

        // The effects, the one nearest to the button first: each slides out of its corner, comes into focus and its
        // badge pops.
        let source = CGPoint(x: self.sourceFrame.midX - self.panelFrame.minX, y: self.sourceFrame.midY - self.panelFrame.minY)
        let count = self.rows.count
        for (index, row) in self.rows.enumerated() {
            let order = count - 1 - index
            let delay = 0.05 + Double(order) * 0.032
            let offset = CGPoint(x: (source.x - row.center.x) * 0.22, y: (source.y - row.center.y) * 0.22)
            row.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.22, delay: delay)
            row.layer.animateSpring(from: NSValue(cgPoint: offset), to: NSValue(cgPoint: CGPoint()), keyPath: "position", duration: 0.6, delay: delay, damping: 92.0, additive: true)
            row.layer.animateSpring(from: 0.84 as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", duration: 0.6, delay: delay, damping: 92.0)
            animateBlurIn(row.titleLabel.layer, radius: 5.0, duration: 0.28, delay: delay)
            row.badgeView.layer.animateSpring(from: 0.2 as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", duration: 0.6, delay: delay + 0.04, damping: 70.0)
            row.iconView.layer.animateSpring(from: 0.4 as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", duration: 0.6, delay: delay + 0.08, damping: 66.0)
        }
        // The picked one is marked last, with its own bounce.
        if let index = VoiceEffect.allCases.firstIndex(of: self.selectedEffect) {
            let delay = 0.05 + Double(count - 1 - index) * 0.032 + 0.2
            self.checkView.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.15, delay: delay)
            self.checkView.layer.animateSpring(from: 0.2 as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", duration: 0.55, delay: delay, damping: 60.0)
            bounceIcon(self.rows[index].iconView, delay: delay + 0.05)
        }
    }

    // MARK: - Picking

    @objc private func rowPressed(_ row: RowView) {
        if self.isDismissing {
            return
        }
        let effect = row.effect
        let previous = self.selectedEffect
        guard let index = VoiceEffect.allCases.firstIndex(of: effect) else {
            return
        }
        UISelectionFeedbackGenerator().selectionChanged()

        if effect != previous {
            self.selectedEffect = effect
            if let previousIndex = VoiceEffect.allCases.firstIndex(of: previous) {
                self.rows[previousIndex].accessibilityTraits = [.button]
            }
            row.accessibilityTraits = [.button, .selected]
            // The check jumps to the picked row, the row's badge bounces.
            let frame = self.checkFrame(index: index)
            let previousCenter = self.checkView.center
            self.checkView.center = CGPoint(x: frame.midX, y: frame.midY)
            self.checkView.layer.animateSpring(from: NSValue(cgPoint: CGPoint(x: 0.0, y: previousCenter.y - self.checkView.center.y)), to: NSValue(cgPoint: CGPoint()), keyPath: "position", duration: 0.5, damping: 80.0, additive: true)
            self.checkView.layer.animateKeyframes(values: [1.0, 0.6, 1.15, 1.0].map { $0 as NSNumber }, keyTimes: [0.0, 0.35, 0.7, 1.0].map { $0 as NSNumber }, duration: 0.4, keyPath: "transform.scale", timingFunction: CAMediaTimingFunctionName.easeInEaseOut.rawValue)
            bounceIcon(row.iconView)
            self.effectSelected?(effect)
        }
        // A moment to see the pick, then back into the button.
        DispatchQueue.main.asyncAfter(deadline: .now() + (effect != previous ? 0.34 : 0.05), execute: { [weak self] in
            self?.animateOut()
        })
    }

    @objc private func outsideTapped() {
        self.animateOut()
    }

    override public func accessibilityPerformEscape() -> Bool {
        self.animateOut()
        return true
    }

    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        return !self.panelFrame.contains(touch.location(in: self))
    }

    // MARK: - Closing

    /// Where the picked effect's badge lands (the center of the button's circle, in this view) and how much it grows
    /// to fill it.
    public var badgeTarget: (() -> (center: CGPoint, scale: CGFloat)?)?
    /// The badge has landed in the button.
    public var badgeLanded: ((VoiceEffect) -> Void)?

    /// The effects fade out from the top, the panel shrinks back into the button and the picked effect's badge flies
    /// into the button's circle.
    public func animateOut() {
        if self.isDismissing {
            return
        }
        self.isDismissing = true

        for (index, row) in self.rows.enumerated() {
            let delay = Double(index) * 0.014
            row.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.14, delay: delay, removeOnCompletion: false)
            row.layer.animateScale(from: 1.0, to: 0.9, duration: 0.2, delay: delay, removeOnCompletion: false)
        }
        self.headerLabel.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.12, removeOnCompletion: false)
        self.checkView.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.12, removeOnCompletion: false)

        // The picked effect's badge leaves its row for the button.
        if self.selectedEffect != .none, let index = VoiceEffect.allCases.firstIndex(of: self.selectedEffect), let target = self.badgeTarget?() {
            let row = self.rows[index]
            let badge = UIView()
            badge.backgroundColor = self.selectedEffect.color
            badge.bounds = row.badgeView.bounds
            badge.layer.cornerRadius = row.badgeView.layer.cornerRadius
            badge.center = row.convert(row.badgeView.center, to: self)
            let icon = UIImageView(image: row.iconView.image)
            icon.tintColor = .white
            icon.bounds = row.iconView.bounds
            icon.center = row.iconView.center
            badge.addSubview(icon)
            self.addSubview(badge)
            row.badgeView.isHidden = true

            let from = badge.center
            badge.center = target.center
            badge.transform = CGAffineTransform(scaleX: target.scale, y: target.scale)
            // An arc: first up and out a little, then down into the circle.
            let control = CGPoint(x: (from.x + target.center.x) * 0.5 + 18.0, y: min(from.y, target.center.y) - 26.0)
            let path = UIBezierPath()
            path.move(to: from)
            path.addQuadCurve(to: target.center, controlPoint: control)
            let flightDuration = 0.4
            let positionAnimation = CAKeyframeAnimation(keyPath: "position")
            positionAnimation.path = path.cgPath
            positionAnimation.duration = flightDuration
            positionAnimation.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 0.2, 1.0)
            badge.layer.add(positionAnimation, forKey: "position")
            // It lifts a little on the way, and settles into the circle's size.
            badge.layer.animateKeyframes(values: [1.0, 1.22, target.scale].map { $0 as NSNumber }, keyTimes: [0.0, 0.45, 1.0].map { $0 as NSNumber }, duration: flightDuration, keyPath: "transform.scale", timingFunction: CAMediaTimingFunctionName.easeInEaseOut.rawValue)
            let effect = self.selectedEffect
            DispatchQueue.main.asyncAfter(deadline: .now() + flightDuration - 0.02, execute: { [weak self, weak badge] in
                self?.badgeLanded?(effect)
                badge?.removeFromSuperview()
            })
        }

        // The glass goes back into the button's circle together with the badge, and hands over to it.
        let transition = ComponentTransition(animation: .curve(duration: 0.4, curve: .custom(0.4, 0.0, 0.2, 1.0)))
        let isDark = self.theme.overallDarkAppearance
        transition.setFrame(view: self.glassView, frame: self.sourceFrame)
        self.glassView.update(size: self.sourceFrame.size, cornerRadius: self.sourceFrame.height * 0.5, isDark: isDark, tintColor: .init(kind: .panel), transition: transition)
        let sourceInContent = self.sourceFrame.offsetBy(dx: -self.panelFrame.minX, dy: -self.panelFrame.minY)
        transition.setFrame(view: self.contentMaskView, frame: sourceInContent)
        transition.setCornerRadius(layer: self.contentMaskView.layer, cornerRadius: sourceInContent.height * 0.5)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34, execute: { [weak self] in
            guard let self else {
                return
            }
            self.dismissed?()
            self.glassView.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.12, removeOnCompletion: false, completion: { [weak self] _ in
                self?.removeFromSuperview()
            })
        })
    }

    /// Closes at once with no flight, for a recording that has just ended.
    public func dismissQuickly() {
        if self.isDismissing {
            return
        }
        self.isDismissing = true
        self.dismissed?()
        self.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false, completion: { [weak self] _ in
            self?.removeFromSuperview()
        })
    }
}
