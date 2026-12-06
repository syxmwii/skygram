import UIKit
import Display

enum SkygramMaterialSpec {
    private enum Tone {
        case surface
        case primary
    }

    private static let hues: [CGFloat] = [0.75, 0.61, 0.38, 0.94, 0.13, 0.52, 0.06, 0.69]

    private static func lift(_ brightness: Int32) -> CGFloat {
        return max(-1.0, min(1.0, CGFloat(max(0, min(100, brightness))) / 100.0 * 0.5 - 0.5))
    }

    private static func chroma(_ saturation: Int32) -> CGFloat {
        return CGFloat(max(0, min(100, saturation))) / 100.0
    }

    private static func tone(_ role: Tone, hue: CGFloat, dark: Bool, brightness: Int32, saturation: Int32) -> UIColor {
        let chromaLevel = chroma(saturation)
        let step = lift(brightness)
        switch role {
        case .surface:
            return UIColor(
                hue: hue,
                saturation: 0.015 + 0.12 * chromaLevel,
                brightness: dark ? 0.145 + 0.03 * step : 0.97 + 0.02 * step,
                alpha: 1.0
            )
        case .primary:
            return UIColor(
                hue: hue,
                saturation: dark ? 0.34 + 0.06 * chromaLevel : 0.50 + 0.28 * chromaLevel,
                brightness: dark ? 0.78 + 0.01 * step : 0.42 + 0.04 * step,
                alpha: 1.0
            )
        }
    }

    static func make(dark: Bool, accent: Int, brightness: Int32, saturation: Int32) -> SkygramStyleSpec {
        let hue = hues[max(0, min(hues.count - 1, accent))]
        let background = dark ? UIColor(rgb: 0x141218) : UIColor(rgb: 0xFFFBFE)
        let foreground = dark ? UIColor(rgb: 0xE6E0E9) : UIColor(rgb: 0x1D1B20)
        let secondary = dark ? UIColor(rgb: 0xCAC4D0) : UIColor(rgb: 0x49454F)
        let outgoingText = dark ? UIColor(rgb: 0x141218) : UIColor(rgb: 0xFFFFFF)
        let surface = tone(.surface, hue: hue, dark: dark, brightness: brightness, saturation: saturation)
        let primary = tone(.primary, hue: hue, dark: dark, brightness: brightness, saturation: saturation)
        return SkygramStyleSpec(
            background: background,
            surface: surface,
            raised: dark ? UIColor(rgb: 0x2B2930) : UIColor(rgb: 0xECE6F0),
            border: dark ? UIColor(rgb: 0x49454F) : UIColor(rgb: 0xCAC4D0),
            foreground: foreground,
            secondary: secondary,
            accent: primary,
            outgoingFill: primary,
            outgoingText: outgoingText,
            incomingFill: dark ? UIColor(rgb: 0x2B2930) : UIColor(rgb: 0xE6E0E9),
            incomingText: foreground,
            chatListBackground: background,
            chatListRowBackground: background,
            bubbleCorner: 26.0,
            bubbleAuxiliaryCorner: 10.0,
            bubbleTails: false,
            bubbleBorder: true,
            avatarDiameter: 46.0,
            titleWeight: .semibold,
            monospacedTitles: false,
            tabIndicator: .capsule,
            actionControlForeground: outgoingText
        )
    }
}
