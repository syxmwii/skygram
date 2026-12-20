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

/// Everything a NortGram interface style may change on top of the user's Telegram theme.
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
    public var bubbleTailRadius: CGFloat

    public init(background: UIColor, surface: UIColor, raised: UIColor, border: UIColor, foreground: UIColor, secondary: UIColor, accent: UIColor, outgoingFill: UIColor, outgoingText: UIColor, incomingFill: UIColor, incomingText: UIColor, chatListBackground: UIColor, chatListRowBackground: UIColor, bubbleCorner: CGFloat, bubbleAuxiliaryCorner: CGFloat, bubbleTails: Bool, bubbleBorder: Bool, avatarDiameter: CGFloat?, titleWeight: SkygramTitleWeight, monospacedTitles: Bool, tabIndicator: SkygramTabIndicator, actionControlForeground: UIColor, bubbleTailRadius: CGFloat = 0.0) {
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
        self.bubbleTailRadius = bubbleTailRadius
    }

    /// The bridge from the design tokens to the palette the existing theme builder consumes.
    /// Shapes and motion are read from the tokens directly by the screens as they are migrated.
    public init(tokens: ThemeTokens) {
        let colors = tokens.colors
        let titleWeight: SkygramTitleWeight
        switch tokens.typography.listName.font.fontDescriptor.symbolicTraits.contains(.traitBold) {
        case true:
            titleWeight = .bold
        case false:
            let size = tokens.typography.listName.font.pointSize
            titleWeight = size >= 17.0 ? .semibold : .regular
        }
        self.init(
            background: colors.background,
            surface: colors.raisedSurface,
            raised: colors.surfaceContainerHigh,
            border: colors.separator,
            foreground: colors.text,
            secondary: colors.secondaryText,
            accent: colors.accent,
            outgoingFill: colors.outgoingBubble,
            outgoingText: colors.outgoingBubbleText,
            incomingFill: colors.incomingBubble,
            incomingText: colors.incomingBubbleText,
            chatListBackground: colors.background,
            chatListRowBackground: tokens.style == .nothing ? colors.raisedSurface : colors.background,
            bubbleCorner: tokens.shapes.outgoingBubble.corner,
            bubbleAuxiliaryCorner: tokens.shapes.outgoingBubble.groupedCorner,
            bubbleTails: tokens.shapes.outgoingBubble.hasTail,
            bubbleBorder: tokens.borders.width > 0.0,
            avatarDiameter: tokens.style == .nothing ? 44.0 : 48.0,
            titleWeight: titleWeight,
            monospacedTitles: tokens.typography.monospacedMetadata,
            tabIndicator: tokens.style == .nothing ? .underline : (tokens.shapes.tabIndicator > 0.0 ? .capsule : .none),
            actionControlForeground: colors.onAccent,
            bubbleTailRadius: tokens.shapes.outgoingBubble.tailRadius
        )
    }
}

public enum SkygramStyleSpecs {
    public static func spec(for style: SkygramVisualStyle, dark: Bool, accent: Int, brightness: Int32, saturation: Int32) -> SkygramStyleSpec {
        switch style {
        case .material:
            return SkygramStyleSpec(tokens: ThemeTokensProvider.tokens(style: .materialExpressive, dark: dark, seed: MaterialSeed(rawValue: accent) ?? .purple, brightness: brightness, saturation: saturation))
        case .nothing:
            return SkygramStyleSpec(tokens: ThemeTokensProvider.tokens(style: .nothing, dark: dark, seed: .purple))
        case .iMessage:
            return SkygramStyleSpec(tokens: ThemeTokensProvider.tokens(style: .iMessage, dark: dark, seed: .purple))
        case .skygram, .classic:
            return SkygramDefaultSpec.make(dark: dark, accent: accent)
        }
    }

    public static func current(dark: Bool, part: SkygramDesignPart) -> SkygramStyleSpec {
        if part.style == .telegramX { return SkygramStyleSpec(tokens: ThemeTokensProvider.current(dark: dark, part: part)) }
        let style = part.style.legacyStyle
        return spec(for: style, dark: dark, accent: SkygramVisualStyle.accent(for: style), brightness: SkygramVisualStyle.materialBrightness, saturation: SkygramVisualStyle.materialSaturation)
    }

    public static func current(dark: Bool) -> SkygramStyleSpec {
        if DesignStyle.current == .telegramX { return SkygramStyleSpec(tokens: ThemeTokensProvider.current(dark: dark)) }
        return SkygramStyleSpecs.spec(for: SkygramVisualStyle.current, dark: dark, accent: SkygramVisualStyle.accent, brightness: SkygramVisualStyle.materialBrightness, saturation: SkygramVisualStyle.materialSaturation)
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

/// Optional component overrides. Falling back leaves the original Telegram geometry intact.
public enum SkygramStyledSurface: String, Equatable, Codable {
    case title, menu, reaction, navigation, motion

    private var key: String { "skygram.style.surface." + self.rawValue }

    public var enabled: Bool {
        get {
            if self != .motion && !SkygramDesignPart.enabled { return true }
            return UserDefaults.standard.object(forKey: self.key) as? Bool ?? true
        }
        nonmutating set {
            UserDefaults.standard.set(newValue, forKey: self.key)
            NotificationCenter.default.post(name: DesignStyle.didChange, object: nil)
        }
    }

    public func radius(_ original: CGFloat) -> CGFloat {
        guard self.enabled else { return original }
        let part: SkygramDesignPart
        switch self {
        case .title: part = .chatTitle
        case .menu: part = .menu
        case .reaction: part = .reactions
        case .navigation: part = .navigation
        case .motion: return original
        }
        guard let shapes = ThemeTokensProvider.shapes(for: part.style) else { return original }
        switch self {
        case .menu: return shapes.menu
        case .reaction: return min(original, shapes.badge)
        case .motion: return original
        case .navigation: return min(original, shapes.button == shapes.full ? shapes.full : min(shapes.medium, shapes.button))
        case .title: return part.style == .classic ? original : min(original, max(8, shapes.input))
        }
    }
}

private let nortGramTabImageCache = NSCache<NSString, UIImage>()

// Both tab bars keep Telegram's item identity, badges, avatar and gesture handling.
public func nortGramTabGlyphs(_ item: UITabBarItem) -> (normal: UIImage, selected: UIImage)? {
    let style = SkygramDesignPart.tabBar.style
    let pack = SkygramDetail.iconPack
    guard pack != 0 || style != .classic, let id = AyuGramTabBarLayout.id(of: item) else { return nil }
    let symbol: String
    switch id {
    case AyuGramTabBarLayout.contacts: symbol = "person.2"
    case AyuGramTabBarLayout.calls: symbol = "phone"
    case AyuGramTabBarLayout.news: symbol = "newspaper"
    case AyuGramTabBarLayout.chats: symbol = style == .iMessage ? "message" : "bubble.left.and.bubble.right"
    case "ai": symbol = "sparkles"
    case "music": symbol = "music.note"
    default: return nil
    }
    let material = pack == 2 || (pack == 0 && style == .materialExpressive)
    let nothing = pack == 3 || (pack == 0 && style == .nothing)
    let configuration = UIImage.SymbolConfiguration(pointSize: material ? 21 : 20, weight: material ? .bold : (nothing ? .light : .regular))
    func glyph(_ selected: Bool) -> UIImage? {
        let name = selected && !nothing ? symbol + ".fill" : symbol
        let key = "\(pack).\(style.rawValue).\(name)" as NSString
        if pack != 4, let cached = nortGramTabImageCache.object(forKey: key) { return cached }
        var image: UIImage?
        if pack == 4 {
            if let bytes = SkygramIconPack.bitmap(name) ?? SkygramIconPack.bitmap(symbol) {
                image = UIImage(data: bytes, scale: 3)
            } else if let names = SkygramIconPack.installed?.symbols, let custom = names[name] ?? names[symbol] {
                image = UIImage(systemName: custom, withConfiguration: configuration)
            }
        }
        guard let source = image ?? UIImage(systemName: name, withConfiguration: configuration) ?? UIImage(systemName: symbol, withConfiguration: configuration),
              source.size.width > 0, source.size.height > 0 else { return nil }
        let scale = min(26 / source.size.width, 24 / source.size.height)
        let size = CGSize(width: source.size.width * scale, height: source.size.height * scale)
        let result = UIGraphicsImageRenderer(size: CGSize(width: 28, height: 28)).image { _ in
            source.draw(in: CGRect(x: (28 - size.width) / 2, y: (28 - size.height) / 2, width: size.width, height: size.height))
        }.withRenderingMode(.alwaysTemplate)
        if pack != 4 { nortGramTabImageCache.setObject(result, forKey: key) }
        return result
    }
    guard let normal = glyph(false), let selected = glyph(true) else { return nil }
    return (normal, selected)
}
