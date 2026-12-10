import UIKit

/// Semantic colour roles every screen reads instead of hard-coding a theme check.
public struct DesignColors {
    public var background: UIColor
    public var secondaryBackground: UIColor
    public var raisedSurface: UIColor
    public var surfaceContainerLow: UIColor
    public var surfaceContainer: UIColor
    public var surfaceContainerHigh: UIColor
    public var surfaceContainerHighest: UIColor
    public var text: UIColor
    public var secondaryText: UIColor
    public var tertiaryText: UIColor
    public var accent: UIColor
    public var accentContainer: UIColor
    public var onAccent: UIColor
    public var onAccentContainer: UIColor
    public var incomingBubble: UIColor
    public var outgoingBubble: UIColor
    public var outgoingBubbleContainer: UIColor
    public var incomingBubbleText: UIColor
    public var outgoingBubbleText: UIColor
    public var unreadBadge: UIColor
    public var unreadBadgeText: UIColor
    public var separator: UIColor
    public var outline: UIColor
    public var overlay: UIColor
    public var destructive: UIColor
    public var destructiveContainer: UIColor
    public var success: UIColor

    public init(background: UIColor, secondaryBackground: UIColor, raisedSurface: UIColor, surfaceContainerLow: UIColor, surfaceContainer: UIColor, surfaceContainerHigh: UIColor, surfaceContainerHighest: UIColor, text: UIColor, secondaryText: UIColor, tertiaryText: UIColor, accent: UIColor, accentContainer: UIColor, onAccent: UIColor, onAccentContainer: UIColor, incomingBubble: UIColor, outgoingBubble: UIColor, outgoingBubbleContainer: UIColor, incomingBubbleText: UIColor, outgoingBubbleText: UIColor, unreadBadge: UIColor, unreadBadgeText: UIColor, separator: UIColor, outline: UIColor, overlay: UIColor, destructive: UIColor, destructiveContainer: UIColor, success: UIColor) {
        self.background = background
        self.secondaryBackground = secondaryBackground
        self.raisedSurface = raisedSurface
        self.surfaceContainerLow = surfaceContainerLow
        self.surfaceContainer = surfaceContainer
        self.surfaceContainerHigh = surfaceContainerHigh
        self.surfaceContainerHighest = surfaceContainerHighest
        self.text = text
        self.secondaryText = secondaryText
        self.tertiaryText = tertiaryText
        self.accent = accent
        self.accentContainer = accentContainer
        self.onAccent = onAccent
        self.onAccentContainer = onAccentContainer
        self.incomingBubble = incomingBubble
        self.outgoingBubble = outgoingBubble
        self.outgoingBubbleContainer = outgoingBubbleContainer
        self.incomingBubbleText = incomingBubbleText
        self.outgoingBubbleText = outgoingBubbleText
        self.unreadBadge = unreadBadge
        self.unreadBadgeText = unreadBadgeText
        self.separator = separator
        self.outline = outline
        self.overlay = overlay
        self.destructive = destructive
        self.destructiveContainer = destructiveContainer
        self.success = success
    }
}

public enum DesignAvatarShape {
    case circle
    case rounded
    case square
}

/// Bubble geometry, including the grouped variants of consecutive messages.
public struct DesignBubbleShape {
    public var corner: CGFloat
    public var groupedCorner: CGFloat
    public var tailRadius: CGFloat
    public var hasTail: Bool
    public var isAsymmetric: Bool

    public init(corner: CGFloat, groupedCorner: CGFloat, tailRadius: CGFloat, hasTail: Bool, isAsymmetric: Bool) {
        self.corner = corner
        self.groupedCorner = groupedCorner
        self.tailRadius = tailRadius
        self.hasTail = hasTail
        self.isAsymmetric = isAsymmetric
    }
}

/// Every radius the interface draws with, from the M3 shape scale to the concrete surfaces.
public struct DesignShapes {
    public var none: CGFloat
    public var extraSmall: CGFloat
    public var small: CGFloat
    public var medium: CGFloat
    public var large: CGFloat
    public var extraLarge: CGFloat
    public var full: CGFloat
    public var incomingBubble: DesignBubbleShape
    public var outgoingBubble: DesignBubbleShape
    public var cell: CGFloat
    public var card: CGFloat
    public var input: CGFloat
    public var search: CGFloat
    public var avatar: CGFloat
    public var avatarShape: DesignAvatarShape
    public var badge: CGFloat
    public var button: CGFloat
    public var tabIndicator: CGFloat
    public var menu: CGFloat
    public var actionSheet: CGFloat
    public var modal: CGFloat

    public init(none: CGFloat, extraSmall: CGFloat, small: CGFloat, medium: CGFloat, large: CGFloat, extraLarge: CGFloat, full: CGFloat, incomingBubble: DesignBubbleShape, outgoingBubble: DesignBubbleShape, cell: CGFloat, card: CGFloat, input: CGFloat, search: CGFloat, avatar: CGFloat, avatarShape: DesignAvatarShape, badge: CGFloat, button: CGFloat, tabIndicator: CGFloat, menu: CGFloat, actionSheet: CGFloat, modal: CGFloat) {
        self.none = none
        self.extraSmall = extraSmall
        self.small = small
        self.medium = medium
        self.large = large
        self.extraLarge = extraLarge
        self.full = full
        self.incomingBubble = incomingBubble
        self.outgoingBubble = outgoingBubble
        self.cell = cell
        self.card = card
        self.input = input
        self.search = search
        self.avatar = avatar
        self.avatarShape = avatarShape
        self.badge = badge
        self.button = button
        self.tabIndicator = tabIndicator
        self.menu = menu
        self.actionSheet = actionSheet
        self.modal = modal
    }
}

public struct DesignTextStyle {
    public var font: UIFont
    public var weight: UIFont.Weight
    public var isMonospaced: Bool
    public var tracking: CGFloat
    public var lineHeight: CGFloat
    public var isUppercased: Bool

    public init(size: CGFloat, weight: UIFont.Weight, tracking: CGFloat = 0.0, lineHeight: CGFloat = 0.0, monospaced: Bool = false, isUppercased: Bool = false) {
        if monospaced {
            self.font = UIFont.monospacedSystemFont(ofSize: size, weight: weight)
        } else {
            self.font = UIFont.systemFont(ofSize: size, weight: weight)
        }
        self.weight = weight
        self.isMonospaced = monospaced
        self.tracking = tracking
        self.lineHeight = lineHeight
        self.isUppercased = isUppercased
    }
}

/// Named text styles: screens pick a role, not a size.
public struct DesignTypography {
    public var largeTitle: DesignTextStyle
    public var screenTitle: DesignTextStyle
    public var chatTitle: DesignTextStyle
    public var listName: DesignTextStyle
    public var listPreview: DesignTextStyle
    public var messageBody: DesignTextStyle
    public var metadata: DesignTextStyle
    public var footnote: DesignTextStyle
    public var button: DesignTextStyle
    public var emphasizedTitle: DesignTextStyle
    public var emphasizedAction: DesignTextStyle
    public var monospacedMetadata: Bool

    public init(largeTitle: DesignTextStyle, screenTitle: DesignTextStyle, chatTitle: DesignTextStyle, listName: DesignTextStyle, listPreview: DesignTextStyle, messageBody: DesignTextStyle, metadata: DesignTextStyle, footnote: DesignTextStyle, button: DesignTextStyle, emphasizedTitle: DesignTextStyle, emphasizedAction: DesignTextStyle, monospacedMetadata: Bool) {
        self.largeTitle = largeTitle
        self.screenTitle = screenTitle
        self.chatTitle = chatTitle
        self.listName = listName
        self.listPreview = listPreview
        self.messageBody = messageBody
        self.metadata = metadata
        self.footnote = footnote
        self.button = button
        self.emphasizedTitle = emphasizedTitle
        self.emphasizedAction = emphasizedAction
        self.monospacedMetadata = monospacedMetadata
    }
}

public struct DesignSpacing {
    public var unit: CGFloat
    public var screenMargin: CGFloat
    public var rowHorizontal: CGFloat
    public var rowVertical: CGFloat
    public var cardPadding: CGFloat
    public var sectionGap: CGFloat
    public var bubblePaddingHorizontal: CGFloat
    public var bubblePaddingVertical: CGFloat
    public var bubbleMaxWidthRatio: CGFloat

    public init(unit: CGFloat, screenMargin: CGFloat, rowHorizontal: CGFloat, rowVertical: CGFloat, cardPadding: CGFloat, sectionGap: CGFloat, bubblePaddingHorizontal: CGFloat, bubblePaddingVertical: CGFloat, bubbleMaxWidthRatio: CGFloat) {
        self.unit = unit
        self.screenMargin = screenMargin
        self.rowHorizontal = rowHorizontal
        self.rowVertical = rowVertical
        self.cardPadding = cardPadding
        self.sectionGap = sectionGap
        self.bubblePaddingHorizontal = bubblePaddingHorizontal
        self.bubblePaddingVertical = bubblePaddingVertical
        self.bubbleMaxWidthRatio = bubbleMaxWidthRatio
    }
}

public struct DesignBorders {
    public var width: CGFloat
    public var color: UIColor
    public var shadowRadius: CGFloat
    public var shadowOpacity: Float
    public var shadowOffset: CGSize
    public var blurRadius: CGFloat
    public var usesShadows: Bool
    public var usesBlur: Bool

    public init(width: CGFloat, color: UIColor, shadowRadius: CGFloat, shadowOpacity: Float, shadowOffset: CGSize, blurRadius: CGFloat, usesShadows: Bool, usesBlur: Bool) {
        self.width = width
        self.color = color
        self.shadowRadius = shadowRadius
        self.shadowOpacity = shadowOpacity
        self.shadowOffset = shadowOffset
        self.blurRadius = blurRadius
        self.usesShadows = usesShadows
        self.usesBlur = usesBlur
    }
}

/// A spring described the way M3 Expressive does: response (period) and damping ratio.
public struct DesignSpring {
    public var response: CGFloat
    public var damping: CGFloat
    /// No overshoot when the system asks for reduced motion.
    public func timing(reducedMotion: Bool) -> UISpringTimingParameters {
        if reducedMotion {
            return UISpringTimingParameters(dampingRatio: 1.0)
        }
        return UISpringTimingParameters(dampingRatio: self.damping, initialVelocity: .zero)
    }

    public init(response: CGFloat, damping: CGFloat) {
        self.response = response
        self.damping = damping
    }
}

public struct DesignMotion {
    public var spatialFast: DesignSpring
    public var spatialDefault: DesignSpring
    public var spatialSlow: DesignSpring
    public var effectsFast: Double
    public var effectsDefault: Double
    public var effectsEmphasized: Double
    public var cornerMorphDuration: Double
    public var usesOvershoot: Bool

    public init(spatialFast: DesignSpring, spatialDefault: DesignSpring, spatialSlow: DesignSpring, effectsFast: Double, effectsDefault: Double, effectsEmphasized: Double, cornerMorphDuration: Double, usesOvershoot: Bool) {
        self.spatialFast = spatialFast
        self.spatialDefault = spatialDefault
        self.spatialSlow = spatialSlow
        self.effectsFast = effectsFast
        self.effectsDefault = effectsDefault
        self.effectsEmphasized = effectsEmphasized
        self.cornerMorphDuration = cornerMorphDuration
        self.usesOvershoot = usesOvershoot
    }
}

public struct ThemeTokens {
    public var style: DesignStyle
    public var isDark: Bool
    public var colors: DesignColors
    public var shapes: DesignShapes
    public var typography: DesignTypography
    public var spacing: DesignSpacing
    public var borders: DesignBorders
    public var motion: DesignMotion

    public init(style: DesignStyle, isDark: Bool, colors: DesignColors, shapes: DesignShapes, typography: DesignTypography, spacing: DesignSpacing, borders: DesignBorders, motion: DesignMotion) {
        self.style = style
        self.isDark = isDark
        self.colors = colors
        self.shapes = shapes
        self.typography = typography
        self.spacing = spacing
        self.borders = borders
        self.motion = motion
    }
}
