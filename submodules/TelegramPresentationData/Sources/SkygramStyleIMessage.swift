import UIKit
import Display

/// iMessage: a white canvas, grey incoming bubbles and the system blue for everything you send.
enum SkygramIMessageSpec {
    static func make(dark: Bool) -> SkygramStyleSpec {
        let accentColor = dark ? UIColor(rgb: 0x0a84ff) : UIColor(rgb: 0x007aff)
        let outgoingFill = dark ? UIColor(rgb: 0x0a72e0) : UIColor(rgb: 0x0069e0)
        return SkygramStyleSpec(
            background: dark ? UIColor(rgb: 0x000000) : UIColor(rgb: 0xf2f2f7),
            surface: dark ? UIColor(rgb: 0x1c1c1e) : UIColor(rgb: 0xffffff),
            raised: dark ? UIColor(rgb: 0x2c2c2e) : UIColor(rgb: 0xffffff),
            border: dark ? UIColor(rgb: 0x38383a) : UIColor(rgb: 0xc6c6c8),
            foreground: dark ? UIColor(rgb: 0xffffff) : UIColor(rgb: 0x000000),
            secondary: dark ? UIColor(rgb: 0xaeaeb2) : UIColor(rgb: 0x636366),
            accent: accentColor,
            outgoingFill: outgoingFill,
            outgoingText: .white,
            incomingFill: dark ? UIColor(rgb: 0x2c2c2e) : UIColor(rgb: 0xe9e9eb),
            incomingText: dark ? UIColor(rgb: 0xffffff) : UIColor(rgb: 0x000000),
            chatListBackground: dark ? UIColor(rgb: 0x000000) : UIColor(rgb: 0xffffff),
            chatListRowBackground: dark ? UIColor(rgb: 0x000000) : UIColor(rgb: 0xffffff),
            bubbleCorner: 21.0,
            bubbleAuxiliaryCorner: 5.0,
            bubbleTails: true,
            bubbleBorder: false,
            avatarDiameter: 52.0,
            titleWeight: .semibold,
            monospacedTitles: false,
            tabIndicator: .capsule,
            actionControlForeground: .white
        )
    }
}
