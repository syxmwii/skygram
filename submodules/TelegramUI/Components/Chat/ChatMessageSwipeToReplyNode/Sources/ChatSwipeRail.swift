import Foundation
import UIKit
import Display
import AsyncDisplayKit
import AppBundle
import WallpaperBackgroundNode
import ComponentFlow
import GlassBackgroundComponent

// iOS Multi-Action Swipe by riveauxmia, adapted for NortGram.
// https://github.com/riveauxmia/telegram-multi-action-swipe
private let itemSize: CGFloat = 38
private let pitch: CGFloat = 45
private let capsuleSize = CGSize(width: 48, height: 138)

private final class ChatSwipeActionSlotNode: ASDisplayNode {
    let slot: ChatSwipeActionSlot
    private let iconNode: ASImageNode
    let labelNode: ASDisplayNode
    private let labelBackground: NavigationBackgroundNode
    private var labelBubble: WallpaperBubbleBackgroundNode?
    private let labelText: ImmediateTextNode

    init(slot: ChatSwipeActionSlot, labelFill: UIColor, enableBlur: Bool, foregroundColor: UIColor, wallpaper: WallpaperBackgroundNode?) {
        self.slot = slot
        self.iconNode = ASImageNode()
        self.iconNode.isUserInteractionEnabled = false
        self.labelNode = ASDisplayNode()
        self.labelNode.alpha = 0.0
        self.labelNode.isUserInteractionEnabled = false
        self.labelBackground = NavigationBackgroundNode(color: labelFill, enableBlur: enableBlur)
        if !UIAccessibility.isReduceTransparencyEnabled, let wallpaper, wallpaper.hasExtraBubbleBackground(), let bubble = wallpaper.makeBubbleBackground(for: .free) {
            bubble.clipsToBounds = true
            self.labelBubble = bubble
        }
        self.labelText = ImmediateTextNode()

        super.init()

        let size = CGSize(width: itemSize, height: itemSize)
        let loaded: UIImage?
        if slot.iconName.hasPrefix("sf:") {
            loaded = UIImage(systemName: String(slot.iconName.dropFirst(3)), withConfiguration: UIImage.SymbolConfiguration(pointSize: 40.0, weight: .semibold))
        } else {
            loaded = UIImage(bundleImageName: slot.iconName)
        }
        if let icon = loaded, icon.size.width > 0, icon.size.height > 0 {
            let glyph: CGFloat = slot.iconName.hasPrefix("sf:") ? 21 : 26
            let scale = min(glyph / icon.size.width, glyph / icon.size.height)
            let fitted = CGSize(width: icon.size.width * scale, height: icon.size.height * scale)
            let rect = CGRect(x: floor((size.width - fitted.width) / 2), y: floor((size.height - fitted.height) / 2), width: fitted.width, height: fitted.height)
            self.iconNode.image = UIGraphicsImageRenderer(size: size).image { _ in
                icon.withTintColor(foregroundColor, renderingMode: .alwaysOriginal).draw(in: rect)
            }
        }
        self.addSubnode(self.iconNode)
        self.iconNode.frame = CGRect(origin: .zero, size: size)

        self.labelText.attributedText = NSAttributedString(string: slot.title, font: Font.semibold(13.0), textColor: .white)
        let textSize = self.labelText.updateLayout(CGSize(width: 220.0, height: 24.0))
        let labelSize = CGSize(width: ceil(textSize.width) + 16.0, height: ceil(textSize.height) + 6.0)
        self.labelNode.bounds = CGRect(origin: .zero, size: labelSize)
        self.labelBackground.frame = CGRect(origin: .zero, size: labelSize)
        self.labelBackground.update(size: labelSize, cornerRadius: labelSize.height / 2.0, transition: .immediate)
        self.labelText.frame = CGRect(origin: CGPoint(x: 8.0, y: 2.5), size: textSize)
        if let bubble = self.labelBubble {
            bubble.frame = CGRect(origin: .zero, size: labelSize)
            bubble.cornerRadius = labelSize.height / 2.0
            self.labelNode.addSubnode(bubble)
        } else {
            self.labelNode.addSubnode(self.labelBackground)
        }
        self.labelNode.addSubnode(self.labelText)

        self.bounds = CGRect(origin: .zero, size: size)
    }

    func hideIcon() { self.iconNode.isHidden = true }

    var labelSize: CGSize {
        return self.labelNode.bounds.size
    }

    private var labelVisible = false

    @discardableResult
    func setLabelVisible(_ visible: Bool, animated: Bool) -> Bool {
        if visible == self.labelVisible {
            return false
        }
        self.labelVisible = visible
        self.labelNode.layer.removeAllAnimations()
        if !animated {
            self.labelNode.alpha = visible ? 1 : 0
        } else if visible {
            self.labelNode.alpha = 1.0
            self.labelNode.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.12)
            self.labelNode.layer.animateSpring(from: 0.85 as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", duration: 0.5, stiffness: 500.0, damping: 36.0)
        } else {
            ContainedViewLayoutTransition.animated(duration: 0.3, curve: .custom(0, 0.4, 0, 1)).updateAlpha(node: self.labelNode, alpha: 0.0)
        }
        return true
    }
}

/// The rail sits above neighbouring message rows. Its center stays with the
/// original reply position until release, then follows the returning bubble.
final class ChatSwipeRail: UIView {
    private let glass = GlassBackgroundContainerView()
    private let capsule = GlassBackgroundView()
    private let thumb = UIView()
    private let plate = UIView()
    private let reply = UIImageView()
    private let feedback = HapticFeedback()
    private var nodes: [ChatSwipeActionSlotNode] = []
    private let animated: Bool
    private let isDark: Bool
    private let foregroundColor: UIColor
    private weak var source: UIView?
    private let anchor: CGPoint
    private let pinned: CGPoint
    private var animator: ConstantDisplayLinkAnimator?
    private var spread: CGFloat = 0
    private var selected = 0
    private var labelsReady = false
    private var closing = false
    private var growing = false

    init(window: UIWindow, indicator: ChatMessageSwipeToReplyNode, slots: [ChatSwipeActionSlot], labelFill: UIColor, enableBlur: Bool, foregroundColor: UIColor, isDark: Bool, wallpaper: WallpaperBackgroundNode?, animated: Bool) {
        self.animated = animated
        self.isDark = isDark
        self.foregroundColor = foregroundColor
        self.source = indicator.view.superview
        self.anchor = indicator.position
        let point = indicator.view.convert(CGPoint(x: 16.5, y: 16.5), to: window)
        let margin = capsuleSize.height / 2 + 8
        self.pinned = CGPoint(x: min(window.bounds.width - 26, max(26, point.x)),
                              y: min(window.bounds.height - window.safeAreaInsets.bottom - margin, max(window.safeAreaInsets.top + margin, point.y)))
        super.init(frame: window.bounds)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        window.addSubview(self)
        glass.frame = bounds
        glass.update(size: bounds.size, isDark: isDark, transition: .immediate)
        addSubview(glass)
        glass.contentView.addSubview(capsule)
        thumb.bounds = CGRect(x: 0, y: 0, width: itemSize, height: itemSize)
        thumb.layer.cornerRadius = itemSize / 2
        thumb.backgroundColor = (isDark ? UIColor.white : UIColor.black).withAlphaComponent(0.1)
        thumb.alpha = 0
        addSubview(thumb)
        for slot in slots {
            let node = ChatSwipeActionSlotNode(slot: slot, labelFill: labelFill, enableBlur: enableBlur, foregroundColor: foregroundColor, wallpaper: wallpaper)
            addSubview(node.view)
            addSubview(node.labelNode.view)
            nodes.append(node)
        }
        plate.bounds = CGRect(x: 0, y: 0, width: 33, height: 33)
        plate.center = pinned
        plate.layer.cornerRadius = 16.5
        plate.backgroundColor = isDark ? UIColor(white: 0.18, alpha: 0.9) : labelFill
        addSubview(plate)
        if slots[1].action == .reply {
            nodes[1].hideIcon()
            reply.image = indicator.swipeGlyph
            reply.bounds = plate.bounds
            reply.center = pinned
            reply.transform = CGAffineTransform(scaleX: 1.3, y: 1.3)
            addSubview(reply)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func removeFromSuperview() {
        animator?.invalidate()
        animator = nil
        super.removeFromSuperview()
    }

    private func render(size: CGSize, center: CGPoint, spread: CGFloat) {
        self.spread = spread
        capsule.frame = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
        capsule.update(size: size, cornerRadius: size.width / 2, isDark: isDark, tintColor: .init(kind: .panel), transition: .immediate)
        for (index, node) in nodes.enumerated() {
            let y = center.y + CGFloat(index - 1) * pitch * spread
            node.position = CGPoint(x: center.x, y: y)
            node.labelNode.position = CGPoint(x: center.x - capsuleSize.width / 2 - 10 - node.labelSize.width / 2, y: y)
        }
        if !closing { thumb.center = nodes[selected + 1].position }
    }

    private func animate(duration: Double, step: @escaping (ChatSwipeRail, Double) -> Void) {
        animator?.invalidate()
        let start = CACurrentMediaTime()
        animator = ConstantDisplayLinkAnimator { [weak self] in
            guard let self else { return }
            let t = min(duration, CACurrentMediaTime() - start)
            if t >= duration {
                self.animator?.invalidate()
                self.animator = nil
            }
            step(self, t)
        }
        animator?.isPaused = false
    }

    func show() {
        plate.alpha = 0
        if reply.superview != nil { morphReply() }
        for (index, node) in nodes.enumerated() {
            let alpha: CGFloat = node.slot.isEnabled ? 1 : 0.4
            node.alpha = animated ? 0 : alpha
            guard animated else { continue }
            let delay = 0.04 + Double(abs(index - 1)) * 0.03
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak node] in
                guard let self, !self.closing, let node else { return }
                node.alpha = alpha
                node.layer.animateAlpha(from: 0, to: alpha, duration: 0.25)
                if !UIAccessibility.isReduceTransparencyEnabled {
                    ComponentTransition.easeInOut(duration: 0.3).animateBlur(layer: node.layer, fromRadius: 10, toRadius: 0)
                }
            }
        }
        guard animated else {
            render(size: capsuleSize, center: pinned, spread: 1)
            labelsReady = true
            updateLabels()
            return
        }
        plate.layer.animateAlpha(from: 1, to: 0, duration: 0.3)
        capsule.layer.animateAlpha(from: 0, to: 1, duration: 0.18)
        growing = true
        render(size: plate.bounds.size, center: pinned, spread: 0)
        animate(duration: 1) { rail, t in
            let progress = ChatSwipeMotion.growth(at: t)
            let width = 33 + (capsuleSize.width - 33) * progress.width
            let height = 33 + (capsuleSize.height - 33) * progress.height
            rail.render(size: CGSize(width: width, height: height), center: rail.pinned, spread: progress.height)
            if t >= 0.18 && !rail.labelsReady {
                rail.labelsReady = true
                rail.updateLabels()
            }
            if t >= 1 { rail.growing = false }
        }
    }

    private func updateLabels() {
        guard labelsReady, !closing else { return }
        for (index, node) in nodes.enumerated() {
            let visible = index == selected + 1
            if node.setLabelVisible(visible, animated: animated) && visible {
                feedback.tap()
            }
        }
    }

    func select(offset: Int) {
        guard !closing, selected != offset else { return }
        let start = thumb.layer.presentation()?.position.y ?? thumb.center.y
        selected = offset
        thumb.center = nodes[offset + 1].position
        let transition: ContainedViewLayoutTransition = animated ? .animated(duration: 0.3, curve: .custom(0, 0.4, 0, 1)) : .immediate
        transition.updateAlpha(layer: thumb.layer, alpha: 1)
        updateLabels()
        guard animated else { return }
        let slide = CABasicAnimation(keyPath: "position.y")
        slide.fromValue = start - thumb.center.y
        slide.toValue = 0.0
        slide.isAdditive = true
        slide.duration = 0.3
        slide.timingFunction = CAMediaTimingFunction(controlPoints: 0, 0.4, 0, 1)
        thumb.layer.add(slide, forKey: "slide")
        guard !growing else { return }
        animate(duration: 0.6) { rail, t in
            let factor = 1 + ChatSwipeMotion.pulse(at: t)
            rail.render(size: CGSize(width: capsuleSize.width, height: capsuleSize.height * factor), center: rail.pinned, spread: factor)
        }
    }

    func collapse(cancelled: Bool) {
        guard !closing else { return }
        closing = true
        guard animated else {
            removeFromSuperview()
            return
        }
        let duration = cancelled ? 0.35 : 0.3
        let startSize = capsule.bounds.size
        let startSpread = spread
        let startAlpha = CGFloat(capsule.layer.presentation()?.opacity ?? capsule.layer.opacity)
        plate.layer.removeAllAnimations()
        reply.layer.removeAllAnimations()
        reply.alpha = 0
        if cancelled { reply.layer.animateAlpha(from: 1, to: 0, duration: 0.3) }
        capsule.layer.removeAnimation(forKey: "opacity")
        let fade = ContainedViewLayoutTransition.animated(duration: duration * 0.5, curve: .linear)
        for node in nodes {
            fade.updateAlpha(node: node, alpha: 0)
            ContainedViewLayoutTransition.animated(duration: 0.12, curve: .easeInOut).updateAlpha(node: node.labelNode, alpha: 0)
            if !UIAccessibility.isReduceTransparencyEnabled {
                ComponentTransition.easeInOut(duration: duration).animateBlur(layer: node.layer, fromRadius: 0, toRadius: 5)
            }
        }
        if !UIAccessibility.isReduceTransparencyEnabled {
            ComponentTransition.easeInOut(duration: duration * 0.65).animateBlur(layer: capsule.layer, fromRadius: 0, toRadius: 8)
        }
        ContainedViewLayoutTransition.animated(duration: duration * 0.4, curve: .easeInOut).updateAlpha(layer: thumb.layer, alpha: 0)
        animate(duration: duration) { rail, elapsed in
            let t = CGFloat(elapsed / duration)
            let q = min(1, t / 0.45)
            let flight = 1 - 0.45 * t
            let size = CGSize(width: (startSize.width + (33 - startSize.width) * q) * flight,
                              height: (startSize.height + (33 - startSize.height) * q) * flight)
            var center = rail.pinned
            if let source = rail.source, source.window != nil, source.window === rail.window {
                if let layer = source.layer.presentation(), let target = rail.layer.presentation() {
                    center = layer.convert(rail.anchor, to: target)
                } else {
                    center = source.convert(rail.anchor, to: rail)
                }
                center.y = rail.pinned.y
            }
            rail.reply.center = center
            let alpha = max(0, 1 - t / 0.6)
            rail.capsule.alpha = startAlpha * alpha * alpha
            rail.render(size: size, center: center, spread: startSpread * (1 - q))
            if elapsed >= duration { rail.removeFromSuperview() }
        }
    }

    private func morphReply() {
        let shape = CAShapeLayer()
        shape.frame = reply.bounds
        shape.fillRule = .evenOdd
        shape.fillColor = foregroundColor.cgColor
        let end = Self.outlineMorphPath(innerScale: 1)
        shape.path = end
        reply.layer.addSublayer(shape)
        guard animated else {
            reply.image = nil
            return
        }
        let start = Self.outlineMorphPath(innerScale: 0.001)
        shape.path = start
        shape.animateAlpha(from: 0, to: 1, duration: 0.06)
        reply.layer.animateScale(from: 1.3, to: 1.43, duration: 0.2, completion: { [weak self] _ in
            guard let self, !self.closing else { return }
            self.reply.layer.animateScale(from: 1.43, to: 1.3, duration: 0.15)
        })
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self, weak shape] in
            guard let self, !self.closing, let shape else { return }
            self.reply.image = nil
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            shape.path = end
            CATransaction.commit()
            shape.animate(from: start, to: end, keyPath: "path", timingFunction: CAMediaTimingFunctionName.linear.rawValue, duration: 0.3, mediaTimingFunction: CAMediaTimingFunction(controlPoints: 0, 0.4, 0, 1))
        }
    }

    private static func outlineMorphPath(innerScale s: CGFloat) -> CGPath {
        let k: CGFloat = 22.0 / 24.0
        let origin: CGFloat = 5.5
        let o: (CGFloat, CGFloat) -> CGPoint = { x, y in
            return CGPoint(x: origin + x * k, y: origin + y * k)
        }
        let center = CGPoint(x: 12.0654, y: 12.3686)
        let i: (CGFloat, CGFloat) -> CGPoint = { x, y in
            return o(center.x + (x - center.x) * s, center.y + (y - center.y) * s)
        }
        let path = UIBezierPath()
        path.move(to: o(11.6650, 8.3493))
        path.addCurve(to: o(20.1893, 18.7208), controlPoint1: o(17.3842, 8.6001), controlPoint2: o(20.2782, 12.1420))
        path.addCurve(to: o(19.7529, 19.4603), controlPoint1: o(20.1852, 19.0272), controlPoint2: o(20.0191, 19.3086))
        path.addCurve(to: o(18.5908, 19.1668), controlPoint1: o(19.3480, 19.6913), controlPoint2: o(18.8351, 19.5591))
        path.addCurve(to: o(18.5731, 19.1375), controlPoint1: o(18.5847, 19.1572), controlPoint2: o(18.5788, 19.1475))
        path.addCurve(to: o(11.6650, 15.6776), controlPoint1: o(17.3358, 16.9674), controlPoint2: o(15.0610, 15.8090))
        path.addLine(to: o(11.6650, 18.3459))
        path.addCurve(to: o(11.3499, 19.1427), controlPoint1: o(11.6650, 18.6419), controlPoint2: o(11.5523, 18.9267))
        path.addCurve(to: o(9.7032, 19.1958), controlPoint1: o(10.9099, 19.6121), controlPoint2: o(10.1726, 19.6359))
        path.addLine(to: o(2.9343, 12.8499))
        path.addCurve(to: o(2.8811, 12.7968), controlPoint1: o(2.9071, 12.8239), controlPoint2: o(2.9071, 12.8239))
        path.addCurve(to: o(2.9343, 11.1501), controlPoint1: o(2.4411, 12.3274), controlPoint2: o(2.4649, 11.5901))
        path.addLine(to: o(9.7032, 4.8042))
        path.addCurve(to: o(10.5000, 4.4891), controlPoint1: o(9.9191, 4.6018), controlPoint2: o(10.2040, 4.4891))
        path.addCurve(to: o(11.6650, 5.6541), controlPoint1: o(11.1434, 4.4891), controlPoint2: o(11.6650, 5.0107))
        path.addLine(to: o(11.6650, 8.3493))
        path.close()
        // вырез
        path.move(to: i(11.0000, 9.6650))
        path.addCurve(to: i(10.3350, 9.0000), controlPoint1: i(10.6327, 9.6650), controlPoint2: i(10.3350, 9.3673))
        path.addLine(to: i(10.3350, 6.0350))
        path.addLine(to: i(3.9723, 12.0000))
        path.addLine(to: i(10.3350, 17.9650))
        path.addLine(to: i(10.3350, 15.0000))
        path.addCurve(to: i(11.0000, 14.3350), controlPoint1: i(10.3350, 14.6327), controlPoint2: i(10.6327, 14.3350))
        path.addCurve(to: i(18.8228, 17.2069), controlPoint1: i(14.5034, 14.3350), controlPoint2: i(17.1304, 15.2887))
        path.addCurve(to: i(11.0000, 9.6650), controlPoint1: i(18.4849, 12.1064), controlPoint2: i(15.9223, 9.6650))
        path.close()
        return path.cgPath
    }

}
