import UIKit
import Display

/// iMessage: a white (black in dark mode) canvas, grey incoming bubbles, the system blue for everything you send,
/// 18 pt continuously rounded bubbles with a tail and no tab bar indicator.
enum SkygramIMessageSpec {
    static func make(dark: Bool) -> SkygramStyleSpec {
        let accentColor = dark ? UIColor(rgb: 0x0a84ff) : UIColor(rgb: 0x007aff)
        let outgoingFill = dark ? UIColor(rgb: 0x0a84ff) : UIColor(rgb: 0x007aff)
        return SkygramStyleSpec(
            background: dark ? UIColor(rgb: 0x000000) : UIColor(rgb: 0xffffff),
            surface: dark ? UIColor(rgb: 0x1c1c1e) : UIColor(rgb: 0xffffff),
            raised: dark ? UIColor(rgb: 0x2c2c2e) : UIColor(rgb: 0xf2f2f7),
            border: dark ? UIColor(rgb: 0x3a3a3c) : UIColor(rgb: 0xd1d1d6),
            foreground: dark ? UIColor(rgb: 0xffffff) : UIColor(rgb: 0x000000),
            secondary: dark ? UIColor(rgb: 0x8e8e93) : UIColor(rgb: 0x8e8e93),
            accent: accentColor,
            outgoingFill: outgoingFill,
            outgoingText: .white,
            incomingFill: dark ? UIColor(rgb: 0x2c2c2e) : UIColor(rgb: 0xe9e9eb),
            incomingText: dark ? UIColor(rgb: 0xffffff) : UIColor(rgb: 0x000000),
            chatListBackground: dark ? UIColor(rgb: 0x000000) : UIColor(rgb: 0xffffff),
            chatListRowBackground: dark ? UIColor(rgb: 0x000000) : UIColor(rgb: 0xffffff),
            bubbleCorner: 18.0,
            bubbleAuxiliaryCorner: 18.0,
            bubbleTails: true,
            bubbleBorder: false,
            avatarDiameter: 40.0,
            titleWeight: .semibold,
            monospacedTitles: false,
            tabIndicator: .none,
            actionControlForeground: .white
        )
    }
}
