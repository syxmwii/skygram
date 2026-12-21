import Foundation
import UIKit
import Display
import TelegramPresentationData

/// A voice effect for a voice message, picked while recording. The recording is changed on the device when it is sent
/// (`processVoice`), so the other side hears the effect in any Telegram app.
public enum VoiceEffect: Int32, CaseIterable {
    case none = 0
    case chipmunk = 1
    case robot = 2
    case echo = 3
    case giant = 4
    case walkieTalkie = 5
    case cave = 6

    public func title(strings: PresentationStrings) -> String {
        switch self {
        case .none:
            return strings.VoiceEffect_None
        case .chipmunk:
            return strings.VoiceEffect_Chipmunk
        case .robot:
            return strings.VoiceEffect_Robot
        case .echo:
            return strings.VoiceEffect_Echo
        case .giant:
            return strings.VoiceEffect_Giant
        case .walkieTalkie:
            return strings.VoiceEffect_WalkieTalkie
        case .cave:
            return strings.VoiceEffect_Cave
        }
    }

    /// The SF Symbol of the effect; the robot has no symbol and is drawn (`VoiceEffectIcons`).
    var symbolName: String? {
        switch self {
        case .none:
            return "waveform"
        case .chipmunk:
            return "hare.fill"
        case .robot:
            return nil
        case .echo:
            return "dot.radiowaves.left.and.right"
        case .giant:
            return "tortoise.fill"
        case .walkieTalkie:
            return "antenna.radiowaves.left.and.right"
        case .cave:
            return "mountain.2.fill"
        }
    }

    /// The color of the effect's badge, from the system palette.
    public var color: UIColor {
        switch self {
        case .none:
            return UIColor(rgb: 0x8e8e93)
        case .chipmunk:
            return UIColor(rgb: 0xff9500)
        case .robot:
            return UIColor(rgb: 0x30b0c7)
        case .echo:
            return UIColor(rgb: 0xaf52de)
        case .giant:
            return UIColor(rgb: 0xa2845e)
        case .walkieTalkie:
            return UIColor(rgb: 0x34c759)
        case .cave:
            return UIColor(rgb: 0x5856d6)
        }
    }
}
