import UIKit

public enum MaterialSeed: Int, CaseIterable {
    case purple, blue, green, pink, gold, teal, coral, indigo

    public var color: UIColor {
        switch self {
        case .purple: return UIColor(sgRGB: 0x6750A4)
        case .blue: return UIColor(sgRGB: 0x1D6FE0)
        case .green: return UIColor(sgRGB: 0x3A7D44)
        case .pink: return UIColor(sgRGB: 0xB4446B)
        case .gold: return UIColor(sgRGB: 0xB58A00)
        case .teal: return UIColor(sgRGB: 0x00696D)
        case .coral: return UIColor(sgRGB: 0xB5432F)
        case .indigo: return UIColor(sgRGB: 0x3F51B5)
        }
    }

    public var title: String {
        switch self {
        case .purple: return "Purple"
        case .blue: return "Blue"
        case .green: return "Green"
        case .pink: return "Pink"
        case .gold: return "Gold"
        case .teal: return "Teal"
        case .coral: return "Coral"
        case .indigo: return "Indigo"
        }
    }
}

/// Seeded CIELAB tonal palette. Match perceptual lightness across hues,
/// reducing chroma near the sRGB boundary rather than clipping channels.
struct DesignTonalPalette {
    private let a: Double
    private let b: Double

    init(seed: UIColor, chroma: CGFloat = 1.0) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        seed.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func linear(_ value: CGFloat) -> Double {
            let v = Double(value)
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        let r = linear(red), g = linear(green), b = linear(blue)
        func f(_ t: Double) -> Double { t > 0.008856 ? cbrt(t) : 7.787 * t + 16 / 116.0 }
        let x = f((0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047)
        let y = f(0.2126729 * r + 0.7151522 * g + 0.0721750 * b)
        let z = f((0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883)
        self.a = 500 * (x - y) * Double(chroma)
        self.b = 200 * (y - z) * Double(chroma)
    }

    func tone(_ tone: CGFloat, chroma: Double = 1) -> UIColor {
        let fy = (Double(max(0, min(100, tone))) + 16) / 116
        func inverse(_ x: Double) -> Double { x > 6 / 29.0 ? x * x * x : (x - 16 / 116.0) / 7.787 }
        let y = inverse(fy)
        func rgb(_ scale: Double) -> (Double, Double, Double) {
            let x = 0.95047 * inverse(fy + a * scale / 500)
            let z = 1.08883 * inverse(fy - b * scale / 200)
            return (3.2404542 * x - 1.5371385 * y - 0.4985314 * z,
                    -0.9692660 * x + 1.8760108 * y + 0.0415560 * z,
                    0.0556434 * x - 0.2040259 * y + 1.0572252 * z)
        }
        var lo = 0.0, hi = chroma
        for _ in 0 ..< 10 {
            let mid = (lo + hi) / 2
            let (r, g, b) = rgb(mid)
            if min(r, g, b) >= 0 && max(r, g, b) <= 1 { lo = mid } else { hi = mid }
        }
        func gamma(_ value: Double) -> CGFloat {
            let v = min(1, max(0, value))
            return CGFloat(v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055)
        }
        let (r, g, blue) = rgb(lo)
        return UIColor(red: gamma(r), green: gamma(g), blue: gamma(blue), alpha: 1)
    }
}

enum ThemeTokensPresets {
    static func classic(dark: Bool) -> ThemeTokens {
        let background = dark ? UIColor(sgRGB: 0x263442) : UIColor(sgRGB: 0xddeaf5)
        let surface = dark ? UIColor(sgRGB: 0x252525) : UIColor(sgRGB: 0xffffff)
        let text = dark ? UIColor(sgRGB: 0xf4f1f5) : UIColor(sgRGB: 0x1b1b1d)
        let colors = DesignColors(
            background: background,
            secondaryBackground: surface,
            raisedSurface: dark ? UIColor(sgRGB: 0x3a3a3a) : UIColor(sgRGB: 0xf1f1f1),
            surfaceContainerLow: background,
            surfaceContainer: surface,
            surfaceContainerHigh: dark ? UIColor(sgRGB: 0x3a3a3a) : UIColor(sgRGB: 0xf1f1f1),
            surfaceContainerHighest: surface,
            text: text,
            secondaryText: dark ? UIColor(sgRGB: 0xbfb8c3) : UIColor(sgRGB: 0x68636e),
            tertiaryText: dark ? UIColor(sgRGB: 0x8e8a92) : UIColor(sgRGB: 0x8f8a95),
            accent: UIColor(sgRGB: 0x2481cc),
            accentContainer: UIColor(sgRGB: 0xd7e8f8),
            onAccent: .white,
            onAccentContainer: UIColor(sgRGB: 0x0e3d63),
            incomingBubble: surface,
            outgoingBubble: UIColor(sgRGB: dark ? 0x3f657e : 0xd0edc2),
            outgoingBubbleContainer: surface,
            incomingBubbleText: text,
            outgoingBubbleText: text,
            unreadBadge: UIColor(sgRGB: 0xff3b30),
            unreadBadgeText: .white,
            separator: UIColor(sgRGB: dark ? 0x4a454d : 0xdfdae1),
            outline: UIColor(sgRGB: dark ? 0x4a454d : 0xdfdae1),
            overlay: UIColor(sgRGB: 0x000000, alpha: 0.3),
            destructive: UIColor(sgRGB: 0xff3b30),
            destructiveContainer: UIColor(sgRGB: 0xffe1de),
            success: UIColor(sgRGB: 0x34c759)
        )
        return ThemeTokens(style: .classic, isDark: dark, colors: colors, shapes: Shapes.classicShapes(), typography: Typography.system(), spacing: Spacing.standard(), borders: Borders.classic(), motion: Motion.classic())
    }

    /// `brightness` and `saturation` are the 0…100 sliders from the style screen; 50 is the neutral M3 scheme.
    /// Saturation scales the chroma of every role, brightness lifts or lowers the surface tones only,
    /// so text and accent contrast stay on the M3 scale.
    static func material(dark: Bool, seed: MaterialSeed, brightness: Int32 = 50, saturation: Int32 = 50) -> ThemeTokens {
        let chroma = 0.3 + CGFloat(max(0, min(100, saturation))) / 100.0 * 1.4
        let lift = (CGFloat(max(0, min(100, brightness))) - 50.0) / 50.0 * (dark ? 6.0 : 3.0)
        let palette = DesignTonalPalette(seed: seed.color, chroma: chroma)
        // A low-chroma surface ramp keeps the seed visible without tinting body text.
        func surface(_ tone: CGFloat) -> UIColor {
            return palette.tone(tone, chroma: dark ? 0.12 : 0.08)
        }

        let primary = palette.tone(dark ? 80 : 40)
        let onPrimary = dark ? palette.tone(20) : UIColor.white
        let primaryContainer = palette.tone(dark ? 30 : 90, chroma: 0.68)
        let onPrimaryContainer = palette.tone(dark ? 98 : 10)

        let background = dark ? surface(6 + lift) : surface(98 + lift)
        let surfaceLow = dark ? surface(10 + lift) : surface(96 + lift)
        let surfaceContainer = dark ? surface(12 + lift) : surface(94 + lift)
        let surfaceHigh = dark ? surface(17 + lift) : surface(92 + lift)
        let surfaceHighest = dark ? surface(22 + lift) : surface(90 + lift)
        let text = dark ? surface(96) : surface(10)
        let secondaryText = dark ? surface(78) : surface(30)
        let tertiaryText = dark ? surface(60) : surface(50)
        let outline = dark ? surface(60) : surface(50)
        let outlineVariant = dark ? surface(30) : surface(80)

        let colors = DesignColors(
            background: background,
            secondaryBackground: surfaceLow,
            raisedSurface: surfaceContainer,
            surfaceContainerLow: surfaceLow,
            surfaceContainer: surfaceContainer,
            surfaceContainerHigh: surfaceHigh,
            surfaceContainerHighest: surfaceHighest,
            text: text,
            secondaryText: secondaryText,
            tertiaryText: tertiaryText,
            accent: primary,
            accentContainer: primaryContainer,
            onAccent: onPrimary,
            onAccentContainer: onPrimaryContainer,
            incomingBubble: dark ? surfaceHigh : surfaceHighest,
            outgoingBubble: dark ? primaryContainer : primary,
            outgoingBubbleContainer: primaryContainer,
            incomingBubbleText: text,
            outgoingBubbleText: dark ? onPrimaryContainer : onPrimary,
            unreadBadge: primary,
            unreadBadgeText: onPrimary,
            separator: outlineVariant,
            outline: outline,
            overlay: UIColor(sgRGB: 0x000000, alpha: 0.32),
            destructive: dark ? UIColor(sgRGB: 0xF2B8B5) : UIColor(sgRGB: 0xB3261E),
            destructiveContainer: dark ? UIColor(sgRGB: 0x8C1D18) : UIColor(sgRGB: 0xF9DEDC),
            success: dark ? UIColor(sgRGB: 0x6DD58C) : UIColor(sgRGB: 0x386A20)
        )
        var shapes = Shapes.materialShapes()
        shapes.tabIndicator = 24.0
        let typography = Typography.material()
        return ThemeTokens(style: .materialExpressive, isDark: dark, colors: colors, shapes: shapes, typography: typography, spacing: Spacing.standard(), borders: Borders.material(tokens: colors), motion: Motion.material())
    }

    static func nothing(dark: Bool) -> ThemeTokens {
        let black = UIColor(sgRGB: 0x000000)
        let white = UIColor(sgRGB: 0xFFFFFF)
        let windowGrey = UIColor(sgRGB: 0xB1B3B3)
        let nGrey = UIColor(sgRGB: 0xDCD7D2)
        let red = dark ? UIColor(sgRGB: 0xFF6875) : UIColor(sgRGB: 0xB91029)

        let background = dark ? black : UIColor(sgRGB: 0xF1F1EF)
        let card = dark ? UIColor(sgRGB: 0x161618) : white
        let inset = dark ? UIColor(sgRGB: 0x262629) : UIColor(sgRGB: 0xE6E6E4)
        let text = dark ? white : black
        let secondary = dark ? windowGrey : UIColor(sgRGB: 0x5A5C5C)
        let separator = dark ? windowGrey.withAlphaComponent(0.28) : nGrey
        let incomingFill = dark ? UIColor(sgRGB: 0x19191B) : UIColor(sgRGB: 0xEFEEEB)
        let outgoingFill = dark ? white : black
        let outgoingText = dark ? black : white

        let colors = DesignColors(
            background: background,
            secondaryBackground: card,
            raisedSurface: card,
            surfaceContainerLow: card,
            surfaceContainer: card,
            surfaceContainerHigh: inset,
            surfaceContainerHighest: inset,
            text: text,
            secondaryText: secondary,
            tertiaryText: dark ? windowGrey.withAlphaComponent(0.7) : UIColor(sgRGB: 0x8C8E8E),
            accent: red,
            accentContainer: dark ? red.withAlphaComponent(0.18) : red.withAlphaComponent(0.12),
            onAccent: dark ? black : white,
            onAccentContainer: red,
            incomingBubble: incomingFill,
            outgoingBubble: outgoingFill,
            outgoingBubbleContainer: outgoingFill,
            incomingBubbleText: text,
            outgoingBubbleText: outgoingText,
            unreadBadge: red,
            unreadBadgeText: dark ? black : white,
            separator: separator,
            outline: dark ? windowGrey : UIColor(sgRGB: 0x5A5C5C),
            overlay: UIColor(sgRGB: 0x000000, alpha: 0.55),
            destructive: red,
            destructiveContainer: red.withAlphaComponent(0.18),
            success: dark ? white : black
        )
        return ThemeTokens(style: .nothing, isDark: dark, colors: colors, shapes: Shapes.nothingShapes(), typography: Typography.nothing(), spacing: Spacing.nothing(), borders: Borders.nothing(colors: colors), motion: Motion.nothing())
    }

    static func iMessage(dark: Bool) -> ThemeTokens {
        let blue = dark ? UIColor(sgRGB: 0x5EADFF) : UIColor(sgRGB: 0x0064CE)
        let bubbleBlue = dark ? UIColor(sgRGB: 0x0065D1) : blue
        let incoming = dark ? UIColor(sgRGB: 0x26262A) : UIColor(sgRGB: 0xE9E9EB)
        let background = dark ? UIColor(sgRGB: 0x000000) : UIColor(sgRGB: 0xFFFFFF)
        let text = dark ? UIColor(sgRGB: 0xFFFFFF) : UIColor(sgRGB: 0x000000)
        let secondary = dark ? UIColor(sgRGB: 0xAAAAB1) : UIColor(sgRGB: 0x63636B)
        let separator = dark ? UIColor(sgRGB: 0x3A3A3C) : UIColor(sgRGB: 0xC6C6C8)

        let colors = DesignColors(
            background: background,
            secondaryBackground: dark ? UIColor(sgRGB: 0x1C1C1E) : UIColor(sgRGB: 0xF2F2F7),
            raisedSurface: dark ? UIColor(sgRGB: 0x1C1C1E) : UIColor(sgRGB: 0xFFFFFF),
            surfaceContainerLow: dark ? UIColor(sgRGB: 0x111113) : UIColor(sgRGB: 0xF7F7F9),
            surfaceContainer: dark ? UIColor(sgRGB: 0x1C1C1E) : UIColor(sgRGB: 0xFFFFFF),
            surfaceContainerHigh: dark ? UIColor(sgRGB: 0x2C2C2E) : UIColor(sgRGB: 0xEFEFF1),
            surfaceContainerHighest: dark ? UIColor(sgRGB: 0x3A3A3C) : UIColor(sgRGB: 0xE9E9EB),
            text: text,
            secondaryText: secondary,
            tertiaryText: dark ? UIColor(sgRGB: 0x636366) : UIColor(sgRGB: 0xAEAEB2),
            accent: blue,
            accentContainer: blue.withAlphaComponent(dark ? 0.24 : 0.12),
            onAccent: .white,
            onAccentContainer: blue,
            incomingBubble: incoming,
            outgoingBubble: bubbleBlue,
            outgoingBubbleContainer: bubbleBlue,
            incomingBubbleText: text,
            outgoingBubbleText: .white,
            unreadBadge: bubbleBlue,
            unreadBadgeText: .white,
            separator: separator,
            outline: separator,
            overlay: UIColor(sgRGB: 0x000000, alpha: 0.2),
            destructive: UIColor(sgRGB: 0xFF3B30),
            destructiveContainer: UIColor(sgRGB: 0xFF3B30).withAlphaComponent(0.16),
            success: UIColor(sgRGB: 0x34C759)
        )
        return ThemeTokens(style: .iMessage, isDark: dark, colors: colors, shapes: Shapes.iMessageShapes(), typography: Typography.iMessage(), spacing: Spacing.iMessage(), borders: Borders.iMessage(colors: colors), motion: Motion.iMessage())
    }
}

public enum ThemeTokensProvider {
    // Row layout also runs on background queues. Only the lookup and insertion take the lock.
    private struct PaletteKey: Hashable {
        let style: DesignStyle
        let dark: Bool
        let seed: MaterialSeed
        let brightness: Int32
        let saturation: Int32
    }
    private static let paletteLock = NSLock()
    private static var palettes: [PaletteKey: ThemeTokens] = [:]

    public static func tokens(style: DesignStyle, dark: Bool, seed: MaterialSeed, brightness: Int32 = 50, saturation: Int32 = 50) -> ThemeTokens {
        let material = style == .materialExpressive
        let key = PaletteKey(style: style, dark: dark, seed: material ? seed : .purple,
                             brightness: material ? brightness : 50, saturation: material ? saturation : 50)
        paletteLock.lock()
        let cached = palettes[key]
        paletteLock.unlock()
        if let cached { return cached }
        let value = buildTokens(style: style, dark: dark, seed: seed, brightness: brightness, saturation: saturation)
        paletteLock.lock()
        if palettes.count >= 32 { palettes.removeAll(keepingCapacity: true) }
        palettes[key] = value
        paletteLock.unlock()
        return value
    }

    private static func buildTokens(style: DesignStyle, dark: Bool, seed: MaterialSeed, brightness: Int32, saturation: Int32) -> ThemeTokens {
        switch style {
        case .materialExpressive:
            return ThemeTokensPresets.material(dark: dark, seed: seed, brightness: brightness, saturation: saturation)
        case .nothing:
            return ThemeTokensPresets.nothing(dark: dark)
        case .iMessage:
            return ThemeTokensPresets.iMessage(dark: dark)
        case .telegramX:
            // Telegram X Blue and Night Blue, adapted to the iOS palette.
            var tokens = ThemeTokensPresets.classic(dark: dark)
            tokens.style = .telegramX
            tokens.colors.background = UIColor(sgRGB: dark ? 0x18232e : 0xffffff)
            tokens.colors.raisedSurface = UIColor(sgRGB: dark ? 0x1c2733 : 0xffffff)
            tokens.colors.surfaceContainerHigh = UIColor(sgRGB: dark ? 0x2a3c4e : 0xe9f1f7)
            tokens.colors.accent = UIColor(sgRGB: dark ? 0x77bced : 0x2674aa)
            tokens.colors.onAccent = dark ? .black : .white
            tokens.colors.incomingBubble = UIColor(sgRGB: dark ? 0x1c2733 : 0xffffff)
            tokens.colors.outgoingBubble = UIColor(sgRGB: dark ? 0x456a93 : 0xe4f4fe)
            tokens.colors.outgoingBubbleText = dark ? .white : UIColor(sgRGB: 0x172b3b)
            tokens.colors.incomingBubbleText = tokens.colors.outgoingBubbleText
            tokens.shapes = Shapes.telegramXShapes()
            return tokens
        case .classic:
            return ThemeTokensPresets.classic(dark: dark)
        }
    }

    public static func current(dark: Bool, part: SkygramDesignPart) -> ThemeTokens {
        let style = part.style
        return tokens(style: style, dark: dark, seed: MaterialSeed(rawValue: SkygramVisualStyle.accent(for: style.legacyStyle)) ?? .purple, brightness: SkygramVisualStyle.materialBrightness, saturation: SkygramVisualStyle.materialSaturation)
    }

    public static func current(dark: Bool) -> ThemeTokens {
        return tokens(style: DesignStyle.current, dark: dark, seed: MaterialSeed(rawValue: SkygramVisualStyle.accent) ?? .purple, brightness: SkygramVisualStyle.materialBrightness, saturation: SkygramVisualStyle.materialSaturation)
    }
}

private enum Shapes {
    static func telegramXShapes() -> DesignShapes {
        var shapes = classicShapes()
        let bubble = DesignBubbleShape(corner: 18, groupedCorner: 6, tailRadius: 0, hasTail: false, isAsymmetric: false)
        shapes.incomingBubble = bubble
        shapes.outgoingBubble = bubble
        shapes.input = 20
        shapes.search = 20
        shapes.avatar = 1000
        shapes.avatarShape = .circle
        return shapes
    }

    static func classicShapes() -> DesignShapes {
        return DesignShapes(none: 0.0, extraSmall: 4.0, small: 8.0, medium: 12.0, large: 16.0, extraLarge: 28.0, full: 1000.0, incomingBubble: DesignBubbleShape(corner: 14.0, groupedCorner: 8.0, tailRadius: 4.0, hasTail: true, isAsymmetric: true), outgoingBubble: DesignBubbleShape(corner: 14.0, groupedCorner: 8.0, tailRadius: 4.0, hasTail: true, isAsymmetric: true), cell: 10.0, card: 10.0, input: 18.0, search: 10.0, avatar: 22.0, avatarShape: .circle, badge: 9.0, button: 10.0, tabIndicator: 0.0, menu: 14.0, actionSheet: 14.0, modal: 14.0)
    }

    static func materialShapes() -> DesignShapes {
        return DesignShapes(none: 0.0, extraSmall: 4.0, small: 8.0, medium: 12.0, large: 16.0, extraLarge: 28.0, full: 1000.0, incomingBubble: DesignBubbleShape(corner: 22.0, groupedCorner: 5.0, tailRadius: 8.0, hasTail: false, isAsymmetric: true), outgoingBubble: DesignBubbleShape(corner: 22.0, groupedCorner: 5.0, tailRadius: 8.0, hasTail: false, isAsymmetric: true), cell: 20.0, card: 24.0, input: 28.0, search: 28.0, avatar: 14.0, avatarShape: .rounded, badge: 8.0, button: 20.0, tabIndicator: 20.0, menu: 20.0, actionSheet: 28.0, modal: 28.0)
    }

    static func nothingShapes() -> DesignShapes {
        return DesignShapes(none: 0.0, extraSmall: 2.0, small: 4.0, medium: 6.0, large: 8.0, extraLarge: 8.0, full: 8.0, incomingBubble: DesignBubbleShape(corner: 4.0, groupedCorner: 2.0, tailRadius: 0.0, hasTail: false, isAsymmetric: false), outgoingBubble: DesignBubbleShape(corner: 4.0, groupedCorner: 2.0, tailRadius: 0.0, hasTail: false, isAsymmetric: false), cell: 12.0, card: 16.0, input: 18.0, search: 18.0, avatar: 0.0, avatarShape: .square, badge: 8.0, button: 8.0, tabIndicator: 0.0, menu: 12.0, actionSheet: 16.0, modal: 20.0)
    }

    static func iMessageShapes() -> DesignShapes {
        return DesignShapes(none: 0.0, extraSmall: 4.0, small: 8.0, medium: 12.0, large: 16.0, extraLarge: 19.0, full: 1000.0, incomingBubble: DesignBubbleShape(corner: 19.0, groupedCorner: 8.0, tailRadius: 6.0, hasTail: true, isAsymmetric: true), outgoingBubble: DesignBubbleShape(corner: 19.0, groupedCorner: 8.0, tailRadius: 6.0, hasTail: true, isAsymmetric: true), cell: 0.0, card: 10.0, input: 22.0, search: 10.0, avatar: 1000.0, avatarShape: .circle, badge: 1000.0, button: 1000.0, tabIndicator: 0.0, menu: 20.0, actionSheet: 14.0, modal: 14.0)
    }
}

private enum Typography {
    static func system() -> DesignTypography {
        return DesignTypography(largeTitle: DesignTextStyle(size: 34.0, weight: .bold), screenTitle: DesignTextStyle(size: 20.0, weight: .semibold), chatTitle: DesignTextStyle(size: 17.0, weight: .semibold), listName: DesignTextStyle(size: 17.0, weight: .semibold), listPreview: DesignTextStyle(size: 15.0, weight: .regular), messageBody: DesignTextStyle(size: 17.0, weight: .regular), metadata: DesignTextStyle(size: 12.0, weight: .regular), footnote: DesignTextStyle(size: 11.0, weight: .regular), button: DesignTextStyle(size: 15.0, weight: .semibold), emphasizedTitle: DesignTextStyle(size: 28.0, weight: .bold), emphasizedAction: DesignTextStyle(size: 17.0, weight: .semibold), monospacedMetadata: false)
    }

    static func material() -> DesignTypography {
        return DesignTypography(largeTitle: DesignTextStyle(size: 36.0, weight: .semibold, tracking: -0.8, lineHeight: 1.15), screenTitle: DesignTextStyle(size: 24.0, weight: .semibold, tracking: -0.4), chatTitle: DesignTextStyle(size: 22.0, weight: .semibold, tracking: -0.3), listName: DesignTextStyle(size: 17.0, weight: .medium), listPreview: DesignTextStyle(size: 14.0, weight: .regular), messageBody: DesignTextStyle(size: 17.0, weight: .regular, lineHeight: 1.28), metadata: DesignTextStyle(size: 12.0, weight: .medium), footnote: DesignTextStyle(size: 12.0, weight: .regular), button: DesignTextStyle(size: 15.0, weight: .medium), emphasizedTitle: DesignTextStyle(size: 40.0, weight: .bold, tracking: -1.0, lineHeight: 1.1), emphasizedAction: DesignTextStyle(size: 18.0, weight: .semibold), monospacedMetadata: false)
    }

    static func nothing() -> DesignTypography {
        return DesignTypography(largeTitle: DesignTextStyle(size: 40.0, weight: .heavy, tracking: -0.8, lineHeight: 0.8), screenTitle: DesignTextStyle(size: 24.0, weight: .heavy, tracking: -0.4, lineHeight: 0.9), chatTitle: DesignTextStyle(size: 20.0, weight: .heavy, tracking: -0.3), listName: DesignTextStyle(size: 17.0, weight: .regular, tracking: 0.17, lineHeight: 1.15), listPreview: DesignTextStyle(size: 15.0, weight: .regular, tracking: 0.15, lineHeight: 1.15), messageBody: DesignTextStyle(size: 17.0, weight: .regular, tracking: 0.17, lineHeight: 1.15), metadata: DesignTextStyle(size: 12.0, weight: .regular, tracking: 0.0, lineHeight: 1.4, monospaced: true), footnote: DesignTextStyle(size: 12.0, weight: .regular, tracking: 0.0, lineHeight: 1.1, monospaced: true), button: DesignTextStyle(size: 15.0, weight: .regular, tracking: 0.15, lineHeight: 1.15), emphasizedTitle: DesignTextStyle(size: 34.0, weight: .heavy, tracking: -0.6, lineHeight: 0.85), emphasizedAction: DesignTextStyle(size: 15.0, weight: .regular, tracking: 0.0, lineHeight: 1.1, monospaced: true, isUppercased: true), monospacedMetadata: true)
    }

    static func iMessage() -> DesignTypography {
        return DesignTypography(largeTitle: DesignTextStyle(size: 34.0, weight: .bold), screenTitle: DesignTextStyle(size: 20.0, weight: .semibold), chatTitle: DesignTextStyle(size: 17.0, weight: .semibold), listName: DesignTextStyle(size: 17.0, weight: .semibold), listPreview: DesignTextStyle(size: 15.0, weight: .regular), messageBody: DesignTextStyle(size: 17.0, weight: .regular, lineHeight: 1.3), metadata: DesignTextStyle(size: 12.0, weight: .regular), footnote: DesignTextStyle(size: 11.0, weight: .regular), button: DesignTextStyle(size: 17.0, weight: .regular), emphasizedTitle: DesignTextStyle(size: 22.0, weight: .bold), emphasizedAction: DesignTextStyle(size: 17.0, weight: .semibold), monospacedMetadata: false)
    }
}

private enum Spacing {
    static func standard() -> DesignSpacing {
        return DesignSpacing(unit: 4.0, screenMargin: 16.0, rowHorizontal: 16.0, rowVertical: 8.0, cardPadding: 16.0, sectionGap: 16.0, bubblePaddingHorizontal: 12.0, bubblePaddingVertical: 7.0, bubbleMaxWidthRatio: 0.78)
    }

    static func nothing() -> DesignSpacing {
        return DesignSpacing(unit: 4.0, screenMargin: 9.0, rowHorizontal: 9.0, rowVertical: 8.0, cardPadding: 9.0, sectionGap: 12.0, bubblePaddingHorizontal: 10.0, bubblePaddingVertical: 7.0, bubbleMaxWidthRatio: 0.76)
    }

    static func iMessage() -> DesignSpacing {
        return DesignSpacing(unit: 4.0, screenMargin: 16.0, rowHorizontal: 16.0, rowVertical: 10.0, cardPadding: 16.0, sectionGap: 20.0, bubblePaddingHorizontal: 14.0, bubblePaddingVertical: 8.0, bubbleMaxWidthRatio: 0.75)
    }
}

private enum Borders {
    static func classic() -> DesignBorders {
        return DesignBorders(width: 0.0, color: .clear, shadowRadius: 0.0, shadowOpacity: 0.0, shadowOffset: .zero, blurRadius: 0.0, usesShadows: false, usesBlur: false)
    }

    static func material(tokens: DesignColors) -> DesignBorders {
        return DesignBorders(width: 0.0, color: .clear, shadowRadius: 12.0, shadowOpacity: 0.10, shadowOffset: CGSize(width: 0.0, height: 4.0), blurRadius: 24.0, usesShadows: true, usesBlur: true)
    }

    static func nothing(colors: DesignColors) -> DesignBorders {
        return DesignBorders(width: 1.0, color: colors.outline, shadowRadius: 0.0, shadowOpacity: 0.0, shadowOffset: .zero, blurRadius: 0.0, usesShadows: false, usesBlur: false)
    }

    static func iMessage(colors: DesignColors) -> DesignBorders {
        return DesignBorders(width: 0.0, color: .clear, shadowRadius: 8.0, shadowOpacity: 0.08, shadowOffset: CGSize(width: 0.0, height: 2.0), blurRadius: 20.0, usesShadows: true, usesBlur: true)
    }
}

private enum Motion {
    static func classic() -> DesignMotion {
        return DesignMotion(spatialFast: DesignSpring(response: 0.25, damping: 0.86), spatialDefault: DesignSpring(response: 0.35, damping: 0.86), spatialSlow: DesignSpring(response: 0.45, damping: 0.9), effectsFast: 0.12, effectsDefault: 0.2, effectsEmphasized: 0.3, cornerMorphDuration: 0.2, usesOvershoot: false)
    }

    static func material() -> DesignMotion {
        return DesignMotion(spatialFast: DesignSpring(response: 0.24, damping: 0.78), spatialDefault: DesignSpring(response: 0.38, damping: 0.72), spatialSlow: DesignSpring(response: 0.55, damping: 0.8), effectsFast: 0.12, effectsDefault: 0.2, effectsEmphasized: 0.35, cornerMorphDuration: 0.32, usesOvershoot: true)
    }

    static func nothing() -> DesignMotion {
        return DesignMotion(spatialFast: DesignSpring(response: 0.18, damping: 1.0), spatialDefault: DesignSpring(response: 0.22, damping: 1.0), spatialSlow: DesignSpring(response: 0.3, damping: 1.0), effectsFast: 0.1, effectsDefault: 0.16, effectsEmphasized: 0.22, cornerMorphDuration: 0.16, usesOvershoot: false)
    }

    static func iMessage() -> DesignMotion {
        return DesignMotion(spatialFast: DesignSpring(response: 0.22, damping: 0.92), spatialDefault: DesignSpring(response: 0.32, damping: 0.9), spatialSlow: DesignSpring(response: 0.42, damping: 0.94), effectsFast: 0.12, effectsDefault: 0.2, effectsEmphasized: 0.28, cornerMorphDuration: 0.24, usesOvershoot: true)
    }
}


extension UIColor {
    /// The fork's hex helper is defined in Display; SGSimpleSettings does not depend on it.
    convenience init(sgRGB value: UInt32, alpha: CGFloat = 1.0) {
        self.init(
            red: CGFloat((value >> 16) & 0xFF) / 255.0,
            green: CGFloat((value >> 8) & 0xFF) / 255.0,
            blue: CGFloat(value & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}

public extension ThemeTokensProvider {
    /// Shape-only drawing paths run on background queues and do not need fonts or palettes.
    static var customShapes: DesignShapes? {
        return shapes(for: DesignStyle.current)
    }

    static func shapes(for style: DesignStyle) -> DesignShapes? {
        switch style {
        case .telegramX: return Shapes.telegramXShapes()
        case .classic: return nil
        case .materialExpressive: return Shapes.materialShapes()
        case .nothing: return Shapes.nothingShapes()
        case .iMessage: return Shapes.iMessageShapes()
        }
    }
}
