import UIKit
import Display

/// Nothing: black and white, gray containers, one spot accent and sharp 1 px edges.
enum SkygramNothingSpec {
    static func make(dark: Bool, accent: Int) -> SkygramStyleSpec {
        let accentColors: [UInt32] = dark ? [0xff6b61, 0xffffff, 0xffc257] : [0xb3261e, 0x222222, 0x8a5000]
        let accentColor = UIColor(rgb: accentColors[max(0, min(accentColors.count - 1, accent))])
        let accentIndex = max(0, min(accentColors.count - 1, accent))
        let actionControlForeground: UIColor
        switch accentIndex {
        case 1 where !dark:
            actionControlForeground = UIColor(rgb: 0xffffff)
        case 0:
            actionControlForeground = dark ? UIColor(rgb: 0x000000) : UIColor(rgb: 0xffffff)
        case 1:
            actionControlForeground = UIColor(rgb: 0x000000)
        default:
            actionControlForeground = dark ? UIColor(rgb: 0x000000) : UIColor(rgb: 0xffffff)
        }
        let background = UIColor(rgb: dark ? 0x000000 : 0xf2f2f2)
        let surface = UIColor(rgb: dark ? 0x141414 : 0xffffff)
        return SkygramStyleSpec(
            background: background,
            surface: surface,
            raised: UIColor(rgb: dark ? 0x1f1f1f : 0xe3e3e3),
            border: UIColor(rgb: dark ? 0x3a3a3a : 0xc4c4c4),
            foreground: UIColor(rgb: dark ? 0xf5f5f5 : 0x111111),
            secondary: UIColor(rgb: dark ? 0xa8a8a8 : 0x555555),
            accent: accentColor,
            outgoingFill: UIColor(rgb: dark ? 0xd4d4d4 : 0x3a3a3a),
            outgoingText: UIColor(rgb: dark ? 0x111111 : 0xf5f5f5),
            incomingFill: surface,
            incomingText: UIColor(rgb: dark ? 0xf5f5f5 : 0x111111),
            chatListBackground: background,
            chatListRowBackground: background,
            bubbleCorner: 6.0,
            bubbleAuxiliaryCorner: 3.0,
            bubbleTails: false,
            bubbleBorder: true,
            avatarDiameter: nil,
            titleWeight: .medium,
            monospacedTitles: true,
            tabIndicator: .underline,
            actionControlForeground: actionControlForeground
        )
    }
}
