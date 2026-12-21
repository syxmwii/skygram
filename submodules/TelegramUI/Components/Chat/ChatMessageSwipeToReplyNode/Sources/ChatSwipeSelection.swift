import Foundation

/// Offsets are measured from the first crossing of Telegram's reply threshold.
/// A partial withdrawal keeps the visible action selected until the rail closes.
struct ChatSwipeSelection {
    private var anchorY: CGFloat?
    private(set) var offset = 0
    var isOpen: Bool { anchorY != nil }

    mutating func update(translation: CGPoint, threshold: CGFloat) {
        let distance = -translation.x
        guard let anchorY else {
            if distance >= threshold {
                self.anchorY = translation.y
                offset = 0
            }
            return
        }
        if distance < threshold - 6 {
            self = ChatSwipeSelection()
            return
        }
        let dy = translation.y - anchorY
        if dy <= -14 || (offset == -1 && dy <= -8) {
            offset = -1
        } else if dy >= 14 || (offset == 1 && dy >= 8) {
            offset = 1
        } else {
            offset = 0
        }
    }

    func releasedIndex(ended: Bool, horizontal: CGFloat, threshold: CGFloat) -> Int? {
        guard ended, -horizontal >= threshold - (isOpen ? 6 : 0) else { return nil }
        return offset + 1
    }
}

/// Original iOS concept spring. Width is critically damped, height overshoots.
/// The slot centers and glass always use the same height sample.
enum ChatSwipeMotion {
    static func growth(at t: Double) -> CGSize {
        if t >= 1 { return CGSize(width: 1, height: 1) }
        let omega = Double(200).squareRoot()
        let zeta = 0.55
        let wd = omega * (1 - zeta * zeta).squareRoot()
        let width = 1 - (1 + omega * t) * exp(-omega * t)
        let height = 1 - exp(-zeta * omega * t) * (cos(wd * t) + zeta * omega / wd * sin(wd * t))
        return CGSize(width: CGFloat(width), height: CGFloat(height))
    }

    static func pulse(at t: Double) -> CGFloat {
        return t >= 0.6 ? 0 : CGFloat(0.11 * exp(-7 * t) * sin(12.2 * t))
    }
}
