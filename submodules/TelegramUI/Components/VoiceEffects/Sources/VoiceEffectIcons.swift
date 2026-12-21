import Foundation
import UIKit
import Display

enum VoiceEffectIcons {
    /// The icon of an effect, a template image: the SF Symbol, or the drawn robot.
    static func image(for effect: VoiceEffect, pointSize: CGFloat) -> UIImage? {
        if let name = effect.symbolName {
            let configuration = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
            // The mountains are iOS 16; before that a plain peak.
            let image = UIImage(systemName: name, withConfiguration: configuration) ?? UIImage(systemName: "triangle.fill", withConfiguration: configuration)
            return image?.withRenderingMode(.alwaysTemplate)
        } else {
            return self.robot(height: pointSize * 1.12)
        }
    }

    /// A robot's head with an antenna and ears, the eyes and the mouth cut out; as heavy as a semibold symbol.
    private static func robot(height: CGFloat) -> UIImage? {
        let size = CGSize(width: ceil(height * 1.1), height: ceil(height))
        return generateImage(size, rotatedContext: { size, context in
            context.clear(CGRect(origin: CGPoint(), size: size))
            context.setFillColor(UIColor.white.cgColor)
            let w = size.width
            let h = size.height
            let head = CGRect(x: w * 0.14, y: h * 0.3, width: w * 0.72, height: h * 0.62)
            context.addPath(UIBezierPath(roundedRect: head, cornerRadius: head.height * 0.3).cgPath)
            context.fillPath()
            // The antenna.
            let stemWidth = max(1.5, w * 0.075)
            context.fill(CGRect(x: w * 0.5 - stemWidth * 0.5, y: h * 0.1, width: stemWidth, height: head.minY - h * 0.1 + 1.0))
            let ball = h * 0.17
            context.fillEllipse(in: CGRect(x: w * 0.5 - ball * 0.5, y: 0.0, width: ball, height: ball))
            // The ears.
            let earSize = CGSize(width: w * 0.1, height: head.height * 0.38)
            context.addPath(UIBezierPath(roundedRect: CGRect(x: head.minX - earSize.width * 0.75, y: head.midY - earSize.height * 0.5, width: earSize.width, height: earSize.height), cornerRadius: earSize.width * 0.4).cgPath)
            context.addPath(UIBezierPath(roundedRect: CGRect(x: head.maxX - earSize.width * 0.25, y: head.midY - earSize.height * 0.5, width: earSize.width, height: earSize.height), cornerRadius: earSize.width * 0.4).cgPath)
            context.fillPath()
            // The eyes and the mouth.
            context.setBlendMode(.clear)
            let eye = head.height * 0.26
            context.fillEllipse(in: CGRect(x: head.minX + head.width * 0.27 - eye * 0.5, y: head.minY + head.height * 0.4 - eye * 0.5, width: eye, height: eye))
            context.fillEllipse(in: CGRect(x: head.maxX - head.width * 0.27 - eye * 0.5, y: head.minY + head.height * 0.4 - eye * 0.5, width: eye, height: eye))
            let mouth = CGRect(x: head.minX + head.width * 0.3, y: head.minY + head.height * 0.68, width: head.width * 0.4, height: max(1.5, head.height * 0.11))
            context.addPath(UIBezierPath(roundedRect: mouth, cornerRadius: mouth.height * 0.5).cgPath)
            context.fillPath()
        })?.withRenderingMode(.alwaysTemplate)
    }

    static func checkmark(pointSize: CGFloat) -> UIImage? {
        return UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold))?.withRenderingMode(.alwaysTemplate)
    }

    /// The button's "voice effects": a waveform with a sparkle at its corner.
    static func waveform(pointSize: CGFloat) -> UIImage? {
        return UIImage(systemName: "waveform", withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize, weight: .medium))?.withRenderingMode(.alwaysTemplate)
    }

    static func sparkle(pointSize: CGFloat) -> UIImage? {
        return UIImage(systemName: "sparkle", withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize, weight: .bold))?.withRenderingMode(.alwaysTemplate)
    }
}

// MARK: - Animations shared by the button and the panel

/// The bounce of an icon that has just been picked: the symbol's own bounce, or a springy scale for a drawn icon.
func bounceIcon(_ imageView: UIImageView, delay: Double = 0.0) {
    let perform = {
        if #available(iOS 17.0, *), imageView.image?.isSymbolImage == true {
            imageView.addSymbolEffect(.bounce, options: .nonRepeating)
        } else {
            imageView.layer.animateKeyframes(values: [1.0, 1.2, 0.92, 1.03, 1.0].map { $0 as NSNumber }, keyTimes: [0.0, 0.3, 0.6, 0.82, 1.0].map { $0 as NSNumber }, duration: 0.5, keyPath: "transform.scale", timingFunction: CAMediaTimingFunctionName.easeInEaseOut.rawValue)
        }
    }
    if delay > 0.0 {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: perform)
    } else {
        perform()
    }
}

/// A layer coming into focus: from `radius` points of blur to sharp.
func animateBlurIn(_ layer: CALayer, radius: CGFloat, duration: Double, delay: Double = 0.0) {
    guard let blur = CALayer.blur() else {
        return
    }
    blur.setValue(0.0 as NSNumber, forKey: "inputRadius")
    layer.filters = [blur]
    layer.animate(from: radius as NSNumber, to: 0.0 as NSNumber, keyPath: "filters.gaussianBlur.inputRadius", timingFunction: CAMediaTimingFunctionName.easeOut.rawValue, duration: duration, delay: delay, removeOnCompletion: true, completion: { [weak layer] finished in
        if finished {
            layer?.filters = nil
        }
    })
}

/// A layer going out of focus, to `radius` points of blur; it stays blurred (the caller removes or hides it).
func animateBlurOut(_ layer: CALayer, radius: CGFloat, duration: Double) {
    guard let blur = CALayer.blur() else {
        return
    }
    blur.setValue(radius as NSNumber, forKey: "inputRadius")
    layer.filters = [blur]
    layer.animate(from: 0.0 as NSNumber, to: radius as NSNumber, keyPath: "filters.gaussianBlur.inputRadius", timingFunction: CAMediaTimingFunctionName.easeIn.rawValue, duration: duration)
}
