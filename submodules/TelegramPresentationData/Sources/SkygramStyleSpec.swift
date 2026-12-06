import UIKit
import Display
import SGSimpleSettings

public enum SkygramTitleWeight: Equatable {
    case regular
    case medium
    case semibold
    case bold

    public var uiFontWeight: UIFont.Weight {
        switch self {
        case .regular:
            return .regular
        case .medium:
            return .medium
        case .semibold:
            return .semibold
        case .bold:
            return .bold
        }
    }
}

public extension SkygramTitleWeight {
    var displayWeight: Font.Weight {
        switch self {
        case .regular:
            return .regular
        case .medium:
            return .medium
        case .semibold:
            return .semibold
        case .bold:
            return .bold
        }
    }
}

public enum SkygramTabIndicator: Equatable {
    case capsule
    case underline
    case none
}

/// Everything a Skygram interface style may change on top of the user's Telegram theme.
/// Each style owns one file and returns its own tokens for the light and the dark appearance.
public struct SkygramStyleSpec {
    public var background: UIColor
    public var surface: UIColor
    public var raised: UIColor
    public var border: UIColor
    public var foreground: UIColor
    public var secondary: UIColor
    public var accent: UIColor
    public var outgoingFill: UIColor
    public var outgoingText: UIColor
    public var incomingFill: UIColor
    public var incomingText: UIColor
    public var chatListBackground: UIColor
    public var chatListRowBackground: UIColor
    public var bubbleCorner: CGFloat
    public var bubbleAuxiliaryCorner: CGFloat
    public var bubbleTails: Bool
    public var bubbleBorder: Bool
    public var avatarDiameter: CGFloat?
    public var titleWeight: SkygramTitleWeight
    public var monospacedTitles: Bool
    public var tabIndicator: SkygramTabIndicator
    public var actionControlForeground: UIColor

    public init(background: UIColor, surface: UIColor, raised: UIColor, border: UIColor, foreground: UIColor, secondary: UIColor, accent: UIColor, outgoingFill: UIColor, outgoingText: UIColor, incomingFill: UIColor, incomingText: UIColor, chatListBackground: UIColor, chatListRowBackground: UIColor, bubbleCorner: CGFloat, bubbleAuxiliaryCorner: CGFloat, bubbleTails: Bool, bubbleBorder: Bool, avatarDiameter: CGFloat?, titleWeight: SkygramTitleWeight, monospacedTitles: Bool, tabIndicator: SkygramTabIndicator, actionControlForeground: UIColor) {
        self.background = background
        self.surface = surface
        self.raised = raised
        self.border = border
        self.foreground = foreground
        self.secondary = secondary
        self.accent = accent
        self.outgoingFill = outgoingFill
        self.outgoingText = outgoingText
        self.incomingFill = incomingFill
        self.incomingText = incomingText
        self.chatListBackground = chatListBackground
        self.chatListRowBackground = chatListRowBackground
        self.bubbleCorner = bubbleCorner
        self.bubbleAuxiliaryCorner = bubbleAuxiliaryCorner
        self.bubbleTails = bubbleTails
        self.bubbleBorder = bubbleBorder
        self.avatarDiameter = avatarDiameter
        self.titleWeight = titleWeight
        self.monospacedTitles = monospacedTitles
        self.tabIndicator = tabIndicator
        self.actionControlForeground = actionControlForeground
    }
}

public enum SkygramStyleSpecs {
    public static func spec(for style: SkygramVisualStyle, dark: Bool, accent: Int, brightness: Int32, saturation: Int32) -> SkygramStyleSpec {
        switch style {
        case .material:
            return SkygramMaterialSpec.make(dark: dark, accent: accent, brightness: brightness, saturation: saturation)
        case .nothing:
            return SkygramNothingSpec.make(dark: dark, accent: accent)
        case .iMessage:
            return SkygramIMessageSpec.make(dark: dark)
        case .skygram, .classic:
            return SkygramDefaultSpec.make(dark: dark, accent: accent)
        }
    }

    /// The tokens of the style that was selected when the app launched.
    public static func current(dark: Bool) -> SkygramStyleSpec {
        return SkygramStyleSpecs.spec(for: SkygramVisualStyle.atLaunch, dark: dark, accent: SkygramVisualStyle.accentAtLaunch, brightness: SkygramVisualStyle.materialBrightnessAtLaunch, saturation: SkygramVisualStyle.materialSaturationAtLaunch)
    }

    public static var currentAccent: UIColor {
        return SkygramStyleSpecs.current(dark: false).accent
    }
}

/// The out-of-the-box Telegram look: only the few style-aware surfaces are touched.
enum SkygramDefaultSpec {
    static func make(dark: Bool, accent: Int) -> SkygramStyleSpec {
        let accentColors: [UInt32] = dark ? [0xff6b61, 0xffffff, 0xffc257] : [0xc52e24, 0x222222, 0x8c5300]
        let accentColor = UIColor(rgb: accentColors[max(0, min(accentColors.count - 1, accent))])
        let background = UIColor(rgb: dark ? 0x263442 : 0xddeaf5)
        let surface = UIColor(rgb: dark ? 0x252525 : 0xffffff)
        return SkygramStyleSpec(
            background: background,
            surface: surface,
            raised: UIColor(rgb: dark ? 0x3a3a3a : 0xf1f1f1),
            border: UIColor(rgb: dark ? 0x4a454d : 0xdfdae1),
            foreground: UIColor(rgb: dark ? 0xf4f1f5 : 0x1b1b1d),
            secondary: UIColor(rgb: dark ? 0xbfb8c3 : 0x68636e),
            accent: accentColor,
            outgoingFill: UIColor(rgb: dark ? 0x3f657e : 0xd0edc2),
            outgoingText: UIColor(rgb: dark ? 0xf4f1f5 : 0x1b1b1d),
            incomingFill: surface,
            incomingText: UIColor(rgb: dark ? 0xf4f1f5 : 0x1b1b1d),
            chatListBackground: background,
            chatListRowBackground: background,
            bubbleCorner: 11.0,
            bubbleAuxiliaryCorner: 6.0,
            bubbleTails: true,
            bubbleBorder: true,
            avatarDiameter: nil,
            titleWeight: .medium,
            monospacedTitles: false,
            tabIndicator: .capsule,
            actionControlForeground: dark ? .black : .white
        )
    }
}
