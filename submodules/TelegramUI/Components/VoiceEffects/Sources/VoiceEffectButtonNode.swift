import Foundation
import UIKit
import AsyncDisplayKit
import Display
import TelegramPresentationData
import GlassBackgroundComponent

/// The voice effects button of a voice message being recorded (locked) or reviewed: a glass circle like the "view once"
/// one above the lock. With no effect it shows a waveform with a sparkle; with one, the effect's color and icon.
public final class VoiceEffectButtonNode: HighlightTrackingButtonNode {
    public static let size = CGSize(width: 44.0, height: 44.0)
    static let glassSize = CGSize(width: 40.0, height: 40.0)
    public static let fillSize = CGSize(width: 34.0, height: 34.0)

    private let backgroundView: GlassBackgroundView
    private let fillView: UIView
    private let iconContainer: UIView
    private let waveformView: UIImageView
    private let sparkleView: UIImageView
    private let effectIconView: UIImageView

    private var theme: PresentationTheme?
    private var strings: PresentationStrings?
    public private(set) var effect: VoiceEffect = .none
    private var isWaveformAnimating = false
    /// Until when the button shows that the voice is being changed: it leaves only after that.
    private var applyingUntil: Double = 0.0

    public init() {
        self.backgroundView = GlassBackgroundView()
        self.backgroundView.isUserInteractionEnabled = false

        self.fillView = UIView()
        self.fillView.isUserInteractionEnabled = false
        self.fillView.layer.cornerRadius = VoiceEffectButtonNode.fillSize.width * 0.5
        self.fillView.alpha = 0.0

        self.iconContainer = UIView()
        self.iconContainer.isUserInteractionEnabled = false

        self.waveformView = UIImageView(image: VoiceEffectIcons.waveform(pointSize: 16.0))
        self.sparkleView = UIImageView(image: VoiceEffectIcons.sparkle(pointSize: 7.5))
        self.effectIconView = UIImageView()
        self.effectIconView.tintColor = .white
        self.effectIconView.alpha = 0.0

        super.init(pointerStyle: .default)

        self.view.addSubview(self.backgroundView)
        self.view.addSubview(self.fillView)
        self.view.addSubview(self.iconContainer)
        self.iconContainer.addSubview(self.waveformView)
        self.iconContainer.addSubview(self.sparkleView)
        self.iconContainer.addSubview(self.effectIconView)

        self.isAccessibilityElement = true
        self.accessibilityTraits = [.button]

        self.highligthedChanged = { [weak self] highlighted in
            guard let self, self.bounds.width > 0.0 else {
                return
            }
            // Pressed in like the other glass buttons, and springing back a little over.
            let topScale: CGFloat = (self.bounds.width - 8.0) / self.bounds.width
            let maxScale: CGFloat = (self.bounds.width + 3.0) / self.bounds.width
            if highlighted {
                self.layer.removeAnimation(forKey: "transform.scale")
                ContainedViewLayoutTransition.animated(duration: 0.18, curve: .easeInOut).updateTransformScale(node: self, scale: topScale)
            } else {
                ContainedViewLayoutTransition.immediate.updateTransformScale(node: self, scale: 1.0)
                self.layer.animateScale(from: topScale, to: maxScale, duration: 0.14, timingFunction: CAMediaTimingFunctionName.easeOut.rawValue, removeOnCompletion: false, completion: { [weak self] _ in
                    self?.layer.animateScale(from: maxScale, to: 1.0, duration: 0.12, timingFunction: CAMediaTimingFunctionName.easeIn.rawValue)
                })
            }
        }
    }

    public func update(theme: PresentationTheme, strings: PresentationStrings) -> CGSize {
        let size = VoiceEffectButtonNode.size
        let glassSize = VoiceEffectButtonNode.glassSize
        if self.theme !== theme {
            self.theme = theme
            self.waveformView.tintColor = theme.chat.inputPanel.panelControlColor
            self.sparkleView.tintColor = theme.chat.inputPanel.panelControlColor
        }
        self.strings = strings
        self.updateAccessibility()

        let glassFrame = CGRect(origin: CGPoint(x: floorToScreenPixels((size.width - glassSize.width) * 0.5), y: floorToScreenPixels((size.height - glassSize.height) * 0.5)), size: glassSize)
        self.backgroundView.frame = glassFrame
        self.backgroundView.update(size: glassSize, cornerRadius: glassSize.height * 0.5, isDark: theme.overallDarkAppearance, tintColor: .init(kind: .panel), transition: .immediate)

        let fillSize = VoiceEffectButtonNode.fillSize
        self.fillView.bounds = CGRect(origin: CGPoint(), size: fillSize)
        self.fillView.center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)

        self.iconContainer.frame = CGRect(origin: CGPoint(), size: size)
        if let image = self.waveformView.image {
            self.waveformView.bounds = CGRect(origin: CGPoint(), size: image.size)
            self.waveformView.center = CGPoint(x: size.width * 0.5 - 1.0, y: size.height * 0.5 + 1.0)
        }
        if let image = self.sparkleView.image {
            self.sparkleView.bounds = CGRect(origin: CGPoint(), size: image.size)
            self.sparkleView.center = CGPoint(x: self.waveformView.frame.maxX + 1.0, y: self.waveformView.frame.minY - 0.5)
        }
        self.layoutEffectIcon()
        return size
    }

    private func updateAccessibility() {
        guard let strings = self.strings else {
            return
        }
        self.accessibilityLabel = strings.VoiceEffect_Title
        self.accessibilityValue = self.effect == .none ? nil : self.effect.title(strings: strings)
    }

    private func layoutEffectIcon() {
        let size = VoiceEffectButtonNode.size
        if let image = self.effectIconView.image {
            self.effectIconView.bounds = CGRect(origin: CGPoint(), size: image.size)
            self.effectIconView.center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        }
    }

    /// The center of the colored circle of an effect, in this node.
    public var fillCenter: CGPoint {
        return CGPoint(x: VoiceEffectButtonNode.size.width * 0.5, y: VoiceEffectButtonNode.size.height * 0.5)
    }

    // MARK: - Appearance

    /// Comes in as the recording locks: out of a blur, growing from a dot past its size and settling, then the sparkle
    /// turns in.
    public func animateIn(delay: Double = 0.0) {
        self.layer.removeAllAnimations()
        self.alpha = 1.0
        self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.18, delay: delay)
        self.layer.animateSpring(from: 0.2 as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", duration: 0.62, delay: delay, initialVelocity: 0.0, damping: 80.0)
        animateBlurIn(self.layer, radius: 10.0, duration: 0.32, delay: delay)

        if self.effect == .none {
            self.waveformView.layer.animateSpring(from: 0.4 as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", duration: 0.6, delay: delay + 0.06, damping: 82.0)
            self.animateSparkleIn(delay: delay + 0.2)
        } else {
            bounceIcon(self.effectIconView, delay: delay + 0.15)
        }
    }

    /// Goes as the recording ends: shrinking into a blur (after the rings of a voice being changed have gone out).
    public func animateOut(completion: (() -> Void)? = nil) {
        let wait = self.applyingUntil - CACurrentMediaTime()
        if wait > 0.0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: { [weak self] in
                guard let self else {
                    return
                }
                self.applyingUntil = 0.0
                self.animateOut(completion: completion)
            })
            return
        }
        self.layer.animateScale(from: 1.0, to: 0.3, duration: 0.22, timingFunction: CAMediaTimingFunctionName.easeIn.rawValue, removeOnCompletion: false)
        self.layer.animateAlpha(from: self.alpha, to: 0.0, duration: 0.2, removeOnCompletion: false, completion: { [weak self] _ in
            guard let self else {
                return
            }
            self.alpha = 0.0
            self.layer.removeAllAnimations()
            self.layer.filters = nil
            completion?()
        })
        animateBlurOut(self.layer, radius: 8.0, duration: 0.2)
    }

    private func animateSparkleIn(delay: Double) {
        self.sparkleView.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.15, delay: delay)
        self.sparkleView.layer.animateSpring(from: 0.0 as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", duration: 0.55, delay: delay, damping: 60.0)
        self.sparkleView.layer.animateSpring(from: (-CGFloat.pi * 0.5) as NSNumber, to: 0.0 as NSNumber, keyPath: "transform.rotation.z", duration: 0.6, delay: delay, damping: 95.0)
    }

    /// While the voice is recording and no effect is picked, the bars of the waveform light up one after another.
    public func updateIsRecording(_ isRecording: Bool) {
        let animate = isRecording && self.effect == .none
        if animate == self.isWaveformAnimating {
            return
        }
        self.isWaveformAnimating = animate
        if #available(iOS 17.0, *) {
            if animate {
                self.waveformView.addSymbolEffect(.variableColor.iterative.dimInactiveLayers.nonReversing, options: .repeating)
            } else {
                self.waveformView.removeSymbolEffect(ofType: .variableColor)
            }
        }
    }

    /// The voice is being changed as it is sent: rings of the effect's color go out from the button, its circle
    /// gives a beat and its icon bounces.
    public func animateApplying() {
        guard self.effect != .none else {
            return
        }
        self.applyingUntil = CACurrentMediaTime() + 0.55
        let size = VoiceEffectButtonNode.fillSize
        let color = self.effect.color
        let center = self.fillCenter
        for index in 0 ..< 3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(index) * 0.16, execute: { [weak self] in
                guard let self else {
                    return
                }
                let ring = CAShapeLayer()
                ring.bounds = CGRect(origin: CGPoint(), size: size)
                ring.position = center
                ring.path = UIBezierPath(ovalIn: CGRect(origin: CGPoint(), size: size).insetBy(dx: 1.0, dy: 1.0)).cgPath
                ring.fillColor = UIColor.clear.cgColor
                ring.strokeColor = color.cgColor
                ring.lineWidth = 2.0
                ring.opacity = 0.0
                self.layer.insertSublayer(ring, below: self.fillView.layer)
                ring.animateScale(from: 1.0, to: 2.2, duration: 0.62, timingFunction: CAMediaTimingFunctionName.easeOut.rawValue, removeOnCompletion: false)
                ring.animateKeyframes(values: [0.0, 0.85, 0.0].map { $0 as NSNumber }, keyTimes: [0.0, 0.15, 1.0].map { $0 as NSNumber }, duration: 0.62, keyPath: "opacity", timingFunction: CAMediaTimingFunctionName.easeOut.rawValue, removeOnCompletion: false, completion: { [weak ring] _ in
                    ring?.removeFromSuperlayer()
                })
            })
        }
        self.fillView.layer.animateKeyframes(values: [1.0, 0.84, 1.08, 1.0].map { $0 as NSNumber }, keyTimes: [0.0, 0.3, 0.65, 1.0].map { $0 as NSNumber }, duration: 0.45, keyPath: "transform.scale", timingFunction: CAMediaTimingFunctionName.easeInEaseOut.rawValue)
        bounceIcon(self.effectIconView, delay: 0.05)
    }

    // MARK: - Effect

    /// Empty glass, waiting for the badge of the effect just picked to fly in (`update(effect:animated:fromPanel:)`).
    public func prepareForIncomingBadge() {
        self.fillView.layer.removeAllAnimations()
        self.effectIconView.layer.removeAllAnimations()
        self.fillView.alpha = 0.0
        self.effectIconView.alpha = 0.0
        self.waveformView.alpha = 0.0
        self.sparkleView.alpha = 0.0
    }

    /// Shows `effect`. `fromPanel`: its badge is flying in from the panel and lands in the circle (`badgeLanded`); else
    /// the color spreads out from the center.
    public func update(effect: VoiceEffect, animated: Bool, fromPanel: Bool = false) {
        let previous = self.effect
        self.effect = effect
        self.updateAccessibility()
        if effect != .none {
            self.updateIsRecording(false)
        }
        if previous == effect && animated {
            return
        }

        let previousIconView: UIImageView?
        if previous == .none {
            previousIconView = nil
        } else {
            previousIconView = self.effectIconView
        }

        if effect == .none {
            // The color draws back into the center, the waveform comes back.
            if animated {
                self.fillView.layer.animateScale(from: 1.0, to: 0.2, duration: 0.25, timingFunction: CAMediaTimingFunctionName.easeIn.rawValue, removeOnCompletion: false)
                self.fillView.layer.animateAlpha(from: self.fillView.alpha, to: 0.0, duration: 0.25, removeOnCompletion: false, completion: { [weak self] _ in
                    self?.fillView.layer.removeAllAnimations()
                })
                if let previousIconView {
                    previousIconView.layer.animateScale(from: 1.0, to: 0.4, duration: 0.18, removeOnCompletion: false)
                    previousIconView.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.18, removeOnCompletion: false, completion: { [weak previousIconView] _ in
                        previousIconView?.layer.removeAllAnimations()
                    })
                }
                self.waveformView.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.2, delay: 0.08)
                self.waveformView.layer.animateSpring(from: 0.4 as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", duration: 0.6, delay: 0.08, damping: 82.0)
                self.animateSparkleIn(delay: 0.22)
            }
            self.fillView.alpha = 0.0
            self.effectIconView.alpha = 0.0
            self.waveformView.alpha = 1.0
            self.sparkleView.alpha = 1.0
            return
        }

        let previousColor = self.fillView.backgroundColor
        self.fillView.backgroundColor = effect.color
        self.effectIconView.image = VoiceEffectIcons.image(for: effect, pointSize: 15.0)
        self.layoutEffectIcon()

        if animated {
            if previous == .none {
                // The waveform makes way.
                self.waveformView.layer.animateScale(from: 1.0, to: 0.4, duration: 0.18, removeOnCompletion: false, completion: { [weak self] _ in
                    self?.waveformView.layer.removeAllAnimations()
                })
                self.waveformView.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false)
                self.sparkleView.layer.animateScale(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false, completion: { [weak self] _ in
                    self?.sparkleView.layer.removeAllAnimations()
                })
            }
            if fromPanel {
                // The badge lands: the circle takes it over at once and gives a little bounce.
                self.fillView.layer.animateSpring(from: 0.88 as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", duration: 0.5, damping: 45.0)
                bounceIcon(self.effectIconView, delay: 0.02)
            } else {
                if previous == .none {
                    self.fillView.layer.animateSpring(from: 0.1 as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", duration: 0.55, damping: 80.0)
                    self.fillView.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.15)
                } else if let previousColor {
                    self.fillView.layer.animate(from: previousColor.cgColor, to: effect.color.cgColor, keyPath: "backgroundColor", timingFunction: CAMediaTimingFunctionName.easeInEaseOut.rawValue, duration: 0.25)
                }
                self.effectIconView.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.15, delay: 0.06)
                self.effectIconView.layer.animateSpring(from: 0.3 as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", duration: 0.55, delay: 0.06, damping: 72.0)
            }
        }
        self.fillView.alpha = 1.0
        self.effectIconView.alpha = 1.0
        self.waveformView.alpha = 0.0
        self.sparkleView.alpha = 0.0
    }
}
