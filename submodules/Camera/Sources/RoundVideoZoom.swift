import Foundation
import AVFoundation

// The format maximum includes extreme digital crops (e.g. 61×). Allow a
// modest digital crop and keep real lens transitions within reach.
public func roundVideoZoomLimit(available: CGFloat, threshold: CGFloat, lenses: [CGFloat]) -> CGFloat {
    let optical = lenses.filter { $0.isFinite && $0 >= 1 && $0 <= available }.max() ?? 1
    let crop = threshold.isFinite ? min(5, max(3, threshold * 1.5)) : 3
    return min(available, max(optical, crop))
}

public func roundVideoMaximumZoom(_ device: AVCaptureDevice, neutral: CGFloat) -> CGFloat {
    let scale = max(1, neutral)
    var lenses: [CGFloat] = []
    if #available(iOS 13.0, *), device.isVirtualDevice {
        lenses = device.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat($0.doubleValue) / scale }
    }
    let limit = roundVideoZoomLimit(available: device.maxAvailableVideoZoomFactor / scale, threshold: device.activeFormat.videoZoomFactorUpscaleThreshold / scale, lenses: lenses)
    return max(device.minAvailableVideoZoomFactor, limit * scale)
}

// AVFoundation ramp rates are measured in doublings per second.
public func roundVideoRampRate(from: CGFloat, to: CGFloat) -> Float {
    let distance = abs(log2(max(1, to) / max(1, from)))
    return Float(max(0.1, distance / min(0.44, 0.18 + 0.09 * distance)))
}
