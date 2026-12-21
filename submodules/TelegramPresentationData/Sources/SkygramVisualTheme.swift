import UIKit
import Display
import SGSimpleSettings
import TelegramCore

public struct SkygramMaterialPalette {
    public let background: UIColor
    public let surface: UIColor
    public let raised: UIColor
    public let outgoing: UIColor
    public let accent: UIColor
}

/// Keeps text-bearing surfaces light or dark enough while allowing independent color adjustments.
public func skygramMaterialPalette(index: Int, dark: Bool, brightness: Int32, saturation: Int32) -> SkygramMaterialPalette {
    let hues: [CGFloat] = [0.75, 0.61, 0.38, 0.94, 0.13, 0.52, 0.06, 0.69]
    let hue = hues[max(0, min(hues.count - 1, index))]
    let light = CGFloat(max(0, min(100, brightness)) - 50) / 50.0
    let chroma = CGFloat(max(0, min(100, saturation))) / 100.0
    func color(_ sat: CGFloat, _ value: CGFloat) -> UIColor {
        return UIColor(hue: hue, saturation: max(0.0, min(1.0, sat)), brightness: max(0.0, min(1.0, value)), alpha: 1.0)
    }
    let cardSaturation = 0.015 + 0.12 * chroma
    let background = color(cardSaturation * 0.7, dark ? 0.08 + 0.025 * light : 0.96 + 0.02 * light)
    let surface = color(cardSaturation, dark ? 0.14 + 0.035 * light : 0.99 + 0.01 * light)
    let raised = color(cardSaturation * 1.3, dark ? 0.20 + 0.035 * light : 0.92 + 0.02 * light)
    let outgoing = color(cardSaturation * 2.0, dark ? 0.30 + 0.04 * light : 0.92 + 0.02 * light)
    let accent = color(0.38 + 0.32 * chroma, dark ? 0.96 : 0.56)
    return SkygramMaterialPalette(background: background, surface: surface, raised: raised, outgoing: outgoing, accent: accent)
}

/// A darker shade of a fill, used for the pressed state of a bubble.
func skygramStyleHighlight(_ color: UIColor, dark: Bool) -> UIColor {
    var red: CGFloat = 0.0
    var green: CGFloat = 0.0
    var blue: CGFloat = 0.0
    var alpha: CGFloat = 1.0
    guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
        return color
    }
    let amount: CGFloat = dark ? 0.78 : 0.88
    return UIColor(red: red * amount, green: green * amount, blue: blue * amount, alpha: alpha)
}

private func editedCorners(_ value: PresentationChatBubbleCorners) -> PresentationChatBubbleCorners {
    guard SkygramDetail.bubbleEditor.enabled, value.bubbleMode else { return value }
    var result = value
    let radii = [SkygramDetail.topLeft, .topRight, .bottomLeft, .bottomRight].map { Int($0.amount) }
    result.skygramCornerSignature = radii.reduce(1) { $0 * 101 + $1 }
    result.mainRadius = CGFloat(radii.max() ?? 0) * 0.16
    result.auxiliaryRadius = min(5, result.mainRadius)
    result.hasTails = SkygramDetail.bubbleTails.enabled
    result.skygramMessageGap = CGFloat(SkygramDetail.gap.amount) * 0.06
    return result
}

private func editedFill(_ fill: UIColor) -> [UIColor] {
    guard SkygramDetail.bubbleEditor.enabled else { return [fill] }
    let alpha = 0.7 + CGFloat(SkygramDetail.opacity.amount) * 0.003
    let base = fill.withAlphaComponent(alpha)
    guard SkygramDetail.bubbleGradient.enabled else { return [base] }
    return [base, skygramStyleHighlight(base, dark: false)]
}

func skygramVisualCorners(_ corners: PresentationChatBubbleCorners) -> PresentationChatBubbleCorners {
    var result = corners
    let style = SkygramDesignPart.messages.style.legacyStyle
    if style == .iMessage {
        result.serifMessageText = false
    }
    guard result.bubbleMode else {
        return result
    }
    if style == .material || style == .nothing || style == .iMessage || SkygramDesignPart.messages.style == .telegramX {
        let spacing = ThemeTokensProvider.current(dark: false, part: .messages).spacing
        result.skygramTextPadding = spacing.bubblePaddingHorizontal
        result.skygramVerticalPadding = spacing.bubblePaddingVertical
    }
    let shape = SkygramVisualStyle.bubbleShape
    if shape == .style && (style == .material || style == .nothing || style == .iMessage || SkygramDesignPart.messages.style == .telegramX) {
        let spec = SkygramStyleSpecs.current(dark: false, part: .messages)
        result.mainRadius = spec.bubbleCorner
        result.auxiliaryRadius = spec.bubbleAuxiliaryCorner
        result.mergeBubbleCorners = true
        result.hasTails = spec.bubbleTails
    } else if shape == .rounded {
        result.mergeBubbleCorners = true
        result.mainRadius = 21.0
        result.auxiliaryRadius = 8.0
        result.hasTails = false
    } else if shape == .square {
        result.mainRadius = 6.0
        result.auxiliaryRadius = 3.0
        result.hasTails = false
    }
    return editedCorners(result)
}

public func skygramStylePreviewData(_ data: PresentationData, dark: Bool) -> PresentationData {
    guard dark != data.theme.overallDarkAppearance else { return data }
    let base = dark ? defaultDarkPresentationTheme : defaultPresentationTheme
    let theme = skygramVisualTheme(base, bubbleless: !data.chatBubbleCorners.bubbleMode)
    return data.withUpdated(theme: theme).withUpdated(chatWallpaper: skygramVisualWallpaper(base.chat.defaultWallpaper, theme: theme))
}

func skygramVisualWallpaper(_ wallpaper: TelegramWallpaper, theme: PresentationTheme) -> TelegramWallpaper {
    let style = SkygramDesignPart.messages.style.legacyStyle
    if style == .material || style == .nothing {
        return .color(SkygramStyleSpecs.current(dark: theme.overallDarkAppearance, part: .messages).background.rgb)
    }
    if SkygramDesignPart.messages.style == .telegramX { return .color(theme.overallDarkAppearance ? 0x111c27 : 0xd8e6ef) }
    guard style == .iMessage else {
        return wallpaper
    }
    return .color(theme.overallDarkAppearance ? 0x000000 : 0xffffff)
}

private func skygramMaterialBlend(_ base: UIColor, _ overlay: UIColor, _ amount: CGFloat) -> UIColor {
    var baseRed: CGFloat = 0.0
    var baseGreen: CGFloat = 0.0
    var baseBlue: CGFloat = 0.0
    var baseAlpha: CGFloat = 1.0
    var overlayRed: CGFloat = 0.0
    var overlayGreen: CGFloat = 0.0
    var overlayBlue: CGFloat = 0.0
    var overlayAlpha: CGFloat = 1.0
    guard base.getRed(&baseRed, green: &baseGreen, blue: &baseBlue, alpha: &baseAlpha), overlay.getRed(&overlayRed, green: &overlayGreen, blue: &overlayBlue, alpha: &overlayAlpha) else {
        return base
    }
    let value = max(0.0, min(1.0, amount))
    return UIColor(
        red: baseRed + (overlayRed - baseRed) * value,
        green: baseGreen + (overlayGreen - baseGreen) * value,
        blue: baseBlue + (overlayBlue - baseBlue) * value,
        alpha: baseAlpha + (overlayAlpha - baseAlpha) * value
    )
}

private func skygramMaterialContrast(on color: UIColor) -> UIColor {
    var red: CGFloat = 0.0
    var green: CGFloat = 0.0
    var blue: CGFloat = 0.0
    var alpha: CGFloat = 1.0
    guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
        return .white
    }
    let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
    return luminance > 0.62 ? UIColor(white: 0.08, alpha: 1.0) : .white
}

/// Material 3 roles derived from the Material style's seed colour, shared by every NortGram surface.
public struct SkygramMaterialTokens {
    public let dark: Bool
    public let surface: UIColor
    public let surfaceContainerLowest: UIColor
    public let surfaceContainerLow: UIColor
    public let surfaceContainer: UIColor
    public let surfaceContainerHigh: UIColor
    public let surfaceContainerHighest: UIColor
    public let outline: UIColor
    public let outlineVariant: UIColor
    public let primary: UIColor
    public let onPrimary: UIColor
    public let primaryContainer: UIColor
    public let onPrimaryContainer: UIColor
    public let secondaryContainer: UIColor
    public let onSecondaryContainer: UIColor
    public let onSurface: UIColor
    public let onSurfaceVariant: UIColor

    public init(spec: SkygramStyleSpec, dark: Bool) {
        let surface = spec.surface
        let onSurface = spec.foreground
        let primary = spec.accent
        let primaryContainer = skygramMaterialBlend(surface, primary, 0.18)
        let secondaryContainer = skygramMaterialBlend(surface, primary, 0.12)
        self.dark = dark
        self.surface = surface
        self.onSurface = onSurface
        self.onSurfaceVariant = spec.secondary
        self.primary = primary
        self.onPrimary = skygramMaterialContrast(on: primary)
        self.primaryContainer = primaryContainer
        self.onPrimaryContainer = skygramMaterialContrast(on: primaryContainer)
        self.secondaryContainer = secondaryContainer
        self.onSecondaryContainer = skygramMaterialContrast(on: secondaryContainer)
        self.outlineVariant = spec.border
        self.outline = skygramMaterialBlend(spec.border, onSurface, 0.35)
        if dark {
            self.surfaceContainerLowest = skygramMaterialBlend(surface, .black, 0.30)
            self.surfaceContainerLow = skygramMaterialBlend(surface, onSurface, 0.04)
            self.surfaceContainer = skygramMaterialBlend(surface, onSurface, 0.07)
            self.surfaceContainerHigh = skygramMaterialBlend(surface, onSurface, 0.10)
            self.surfaceContainerHighest = skygramMaterialBlend(surface, onSurface, 0.13)
        } else {
            self.surfaceContainerLowest = skygramMaterialBlend(surface, .white, 0.50)
            self.surfaceContainerLow = skygramMaterialBlend(surface, onSurface, 0.03)
            self.surfaceContainer = skygramMaterialBlend(surface, onSurface, 0.05)
            self.surfaceContainerHigh = skygramMaterialBlend(surface, onSurface, 0.08)
            self.surfaceContainerHighest = skygramMaterialBlend(surface, onSurface, 0.11)
        }
    }
}

/// The Material 3 theme over the Material style's palette. Every surface has an M3 role, and
/// dividers exist only where a list or a sheet needs one: navigation, the tab bar and the input
/// panel use a tonal surface instead.
private func styledMediaPanel(_ panel: PresentationThemeInputMediaPanel, surface: UIColor, raised: UIColor, text: UIColor, secondary: UIColor, accent: UIColor, border: UIColor) -> PresentationThemeInputMediaPanel {
    // Preserve Telegram's vibrancy masks. Only the opaque surfaces use the section palette.
    return panel.withUpdated(
        panelSeparatorColor: border, panelIconColor: secondary,
        panelHighlightedIconBackgroundColor: accent.withAlphaComponent(0.14), panelHighlightedIconColor: accent,
        panelContentControlOpaqueOverlayColor: raised, panelContentControlOpaqueSelectionColor: accent.withAlphaComponent(0.18),
        panelContentOpaqueSearchOverlayColor: raised, panelContentOpaqueSearchOverlaySelectedColor: surface,
        panelContentOpaqueSearchOverlayHighlightColor: accent.withAlphaComponent(0.14),
        stickersBackgroundColor: surface, stickersSectionTextColor: secondary, stickersSearchBackgroundColor: raised,
        stickersSearchPlaceholderColor: secondary, stickersSearchPrimaryColor: text, stickersSearchControlColor: accent,
        gifsBackgroundColor: surface, backgroundColor: surface
    )
}

/// Applies the same semantic roles to the PresentationTheme surfaces that are not part of a
/// chat or list. Keeping this at the PresentationTheme boundary means native Telegram screens
/// such as passcode, charts, expanded notifications and free-form list fields receive the active
/// NortGram interface style without replacing their controllers.
private func skygramApplyGlobalSurfaces(_ theme: PresentationTheme, background: UIColor, surface: UIColor, raised: UIColor, text: UIColor, secondary: UIColor, accent: UIColor, border: UIColor, destructive: UIColor, dark: Bool) -> PresentationTheme {
    let intro = theme.intro.withUpdated(
        statusBarStyle: dark ? .white : .black,
        primaryTextColor: text,
        accentTextColor: accent,
        disabledTextColor: secondary.withAlphaComponent(0.65),
        startButtonColor: accent,
        dotColor: accent
    )
    let passcode = theme.passcode.withUpdated(
        backgroundColors: PresentationThemeGradientColors(topColor: background, bottomColor: surface),
        buttonColor: accent
    )

    let inputField = theme.list.itemInputField.withUpdated(
        backgroundColor: raised,
        strokeColor: border,
        placeholderColor: secondary,
        primaryColor: text,
        controlColor: accent
    )
    let freeInputField = theme.list.freeInputField.withUpdated(
        backgroundColor: raised,
        strokeColor: border,
        placeholderColor: secondary,
        primaryColor: text,
        controlColor: accent
    )
    let freePlainInputField = theme.list.freePlainInputField.withUpdated(
        backgroundColor: surface,
        strokeColor: border,
        placeholderColor: secondary,
        primaryColor: text,
        controlColor: accent
    )
    let disclosure = theme.list.itemDisclosureActions.withUpdated(
        neutral1: PresentationThemeFillForeground(fillColor: raised, foregroundColor: text),
        neutral2: PresentationThemeFillForeground(fillColor: surface, foregroundColor: text),
        destructive: PresentationThemeFillForeground(fillColor: destructive, foregroundColor: skygramMaterialContrast(on: destructive)),
        constructive: PresentationThemeFillForeground(fillColor: accent, foregroundColor: skygramMaterialContrast(on: accent)),
        accent: PresentationThemeFillForeground(fillColor: accent, foregroundColor: skygramMaterialContrast(on: accent)),
        warning: PresentationThemeFillForeground(fillColor: accent.withAlphaComponent(0.18), foregroundColor: accent),
        inactive: PresentationThemeFillForeground(fillColor: border, foregroundColor: secondary)
    )
    let list = theme.list.withUpdated(
        freeTextColor: text,
        freeTextErrorColor: destructive,
        freeTextSuccessColor: accent,
        freeMonoIconColor: secondary,
        itemDisclosureActions: disclosure,
        freeInputField: freeInputField,
        freePlainInputField: freePlainInputField,
        scrollIndicatorColor: secondary.withAlphaComponent(0.55),
        pageIndicatorInactiveColor: secondary.withAlphaComponent(0.45),
        inputClearButtonColor: secondary,
        itemBarChart: theme.list.itemBarChart.withUpdated(color1: accent, color2: accent.withAlphaComponent(0.72), color3: secondary),
        itemInputField: inputField
    )
    let accentGradient = PresentationThemeGradientColors(topColor: accent, bottomColor: accent.withAlphaComponent(0.72))
    let chatList = theme.chatList.withUpdated(
        secretTitleColor: text,
        dateTextColor: secondary,
        messageHighlightedTextColor: text,
        messageDraftTextColor: destructive,
        pendingIndicatorColor: accent,
        failedFillColor: destructive,
        failedForegroundColor: skygramMaterialContrast(on: destructive),
        muteIconColor: secondary,
        unreadBadgeInactiveBackgroundColor: border,
        unreadBadgeInactiveTextColor: secondary,
        reactionBadgeActiveBackgroundColor: accent,
        pinnedBadgeColor: accent,
        pinnedSearchBarColor: accent.withAlphaComponent(0.14),
        regularSearchBarColor: raised,
        sectionHeaderFillColor: surface,
        sectionHeaderTextColor: secondary,
        verifiedIconFillColor: accent,
        verifiedIconForegroundColor: skygramMaterialContrast(on: accent),
        secretIconColor: accent,
        pinnedArchiveAvatarColor: theme.chatList.pinnedArchiveAvatarColor.withUpdated(backgroundColors: accentGradient, foregroundColor: skygramMaterialContrast(on: accent)),
        unpinnedArchiveAvatarColor: theme.chatList.unpinnedArchiveAvatarColor.withUpdated(backgroundColors: PresentationThemeGradientColors(topColor: raised, bottomColor: surface), foregroundColor: secondary),
        onlineDotColor: accent,
        storyUnseenColors: accentGradient,
        storyUnseenPrivateColors: PresentationThemeGradientColors(topColor: accent, bottomColor: secondary),
        storySeenColors: PresentationThemeGradientColors(topColor: border, bottomColor: secondary)
    )

    let serviceDefault = theme.chat.serviceMessage.components.withDefaultWallpaper.withUpdated(
        fill: surface.withAlphaComponent(0.92),
        primaryText: secondary,
        linkHighlight: accent.withAlphaComponent(0.18),
        scam: destructive,
        dateFillStatic: raised,
        dateFillFloating: raised
    )
    let serviceCustom = theme.chat.serviceMessage.components.withCustomWallpaper.withUpdated(
        fill: surface.withAlphaComponent(0.92),
        primaryText: secondary,
        linkHighlight: accent.withAlphaComponent(0.18),
        scam: destructive,
        dateFillStatic: raised,
        dateFillFloating: raised
    )
    let serviceMessage = theme.chat.serviceMessage.withUpdated(
        components: theme.chat.serviceMessage.components.withUpdated(withDefaultWallpaper: serviceDefault, withCustomWallpaper: serviceCustom),
        unreadBarFillColor: accent,
        unreadBarStrokeColor: border,
        unreadBarTextColor: skygramMaterialContrast(on: accent),
        dateTextColor: PresentationThemeVariableColor(withWallpaper: secondary, withoutWallpaper: secondary)
    )
    let freeform = theme.chat.message.freeform.withUpdated(
        withWallpaper: theme.chat.message.freeform.withWallpaper.withUpdated(fill: [surface], highlightedFill: raised, stroke: border),
        withoutWallpaper: theme.chat.message.freeform.withoutWallpaper.withUpdated(fill: [surface], highlightedFill: raised, stroke: border)
    )
    let chatMessage = theme.chat.message.withUpdated(
        freeform: freeform,
        infoPrimaryTextColor: text,
        infoLinkTextColor: accent,
        mediaDateAndStatusFillColor: raised,
        mediaDateAndStatusTextColor: text,
        shareButtonFillColor: PresentationThemeVariableColor(withWallpaper: raised, withoutWallpaper: raised),
        shareButtonStrokeColor: PresentationThemeVariableColor(withWallpaper: border, withoutWallpaper: border),
        shareButtonForegroundColor: PresentationThemeVariableColor(withWallpaper: accent, withoutWallpaper: accent),
        mediaOverlayControlColors: PresentationThemeFillForeground(fillColor: raised, foregroundColor: text),
        selectionControlColors: PresentationThemeFillStrokeForeground(fillColor: accent, strokeColor: border, foregroundColor: skygramMaterialContrast(on: accent)),
        deliveryFailedColors: PresentationThemeFillForeground(fillColor: destructive, foregroundColor: skygramMaterialContrast(on: destructive)),
        mediaHighlightOverlayColor: accent.withAlphaComponent(0.18),
        stickerPlaceholderColor: PresentationThemeVariableColor(withWallpaper: raised, withoutWallpaper: raised),
        stickerPlaceholderShimmerColor: PresentationThemeVariableColor(withWallpaper: border, withoutWallpaper: border)
    )
    let chat = theme.chat.withUpdated(message: chatMessage, serviceMessage: serviceMessage)

    let expandedNavigation = theme.inAppNotification.expandedNotification.navigationBar.withUpdated(
        backgroundColor: surface,
        primaryTextColor: text,
        controlColor: accent,
        separatorColor: border
    )
    let expandedNotification = theme.inAppNotification.expandedNotification.withUpdated(
        backgroundType: dark ? .dark : .light,
        navigationBar: expandedNavigation
    )
    let notification = theme.inAppNotification.withUpdated(
        fillColor: raised,
        primaryTextColor: text,
        expandedNotification: expandedNotification
    )
    let chart = theme.chart.withUpdated(
        labelsColor: secondary,
        helperLinesColor: border.withAlphaComponent(0.7),
        strongLinesColor: border,
        barStrongLinesColor: accent,
        detailsTextColor: text,
        detailsArrowColor: accent,
        detailsViewColor: raised,
        rangeViewFrameColor: border,
        rangeViewMarkerColor: accent
    )

    let actionSheet = theme.actionSheet.withUpdated(
        dimColor: UIColor.black.withAlphaComponent(dark ? 0.55 : 0.30),
        destructiveActionTextColor: destructive,
        disabledActionTextColor: secondary.withAlphaComponent(0.55),
        inputHollowBackgroundColor: surface,
        inputBorderColor: border,
        inputClearButtonColor: secondary
    )
    let contextMenu = theme.contextMenu.withUpdated(
        destructiveColor: destructive
    )
    let rootController = theme.rootController.withUpdated(
        statusBarStyle: dark ? .white : .black,
        keyboardColor: dark ? .dark : .light
    )

    let result = PresentationTheme(
        name: theme.name,
        index: theme.index,
        referenceTheme: theme.referenceTheme,
        overallDarkAppearance: dark,
        intro: intro,
        passcode: passcode,
        rootController: rootController,
        list: list,
        chatList: chatList,
        chat: chat,
        actionSheet: actionSheet,
        contextMenu: contextMenu,
        inAppNotification: notification,
        chart: chart,
        preview: theme.preview
    )
    result.forceSync = theme.forceSync
    result.starGift = theme.starGift
    result.skygramMusicTheme = theme.skygramMusicTheme
    return result
}

private func skygramMaterialTheme(_ theme: PresentationTheme, dark: Bool, spec: SkygramStyleSpec) -> PresentationTheme {
    let t = SkygramMaterialTokens(spec: spec, dark: dark)

    let tab = theme.rootController.tabBar.withUpdated(backgroundColor: t.surfaceContainer, separatorColor: .clear, iconColor: t.onSurfaceVariant, selectedIconColor: t.onSecondaryContainer, textColor: t.onSurfaceVariant, selectedTextColor: t.onSurface, badgeBackgroundColor: t.primary, badgeTextColor: t.onPrimary)
    let navigation = theme.rootController.navigationBar.withUpdated(buttonColor: t.onSurfaceVariant, primaryTextColor: t.onSurface, secondaryTextColor: t.onSurfaceVariant, controlColor: t.onSurfaceVariant, accentTextColor: t.primary, blurredBackgroundColor: t.surface, opaqueBackgroundColor: t.surface, separatorColor: .clear, segmentedBackgroundColor: t.surfaceContainerHigh, segmentedForegroundColor: t.surface, segmentedTextColor: t.onSurface, segmentedDividerColor: t.outlineVariant, clearButtonBackgroundColor: t.surfaceContainerHighest, clearButtonForegroundColor: t.onSurfaceVariant)
    let search = theme.rootController.navigationSearchBar.withUpdated(backgroundColor: t.surface, accentColor: t.primary, inputFillColor: t.surfaceContainerHigh, inputTextColor: t.onSurface, inputPlaceholderTextColor: t.onSurfaceVariant, inputIconColor: t.onSurfaceVariant)
    let root = theme.rootController.withUpdated(tabBar: tab, navigationBar: navigation, navigationSearchBar: search)

    let switches = theme.list.itemSwitchColors.withUpdated(positiveColor: t.primary)
    let list = theme.list.withUpdated(blocksBackgroundColor: t.surface, modalBlocksBackgroundColor: t.surface, plainBackgroundColor: t.surface, modalPlainBackgroundColor: t.surface, itemPrimaryTextColor: t.onSurface, itemSecondaryTextColor: t.onSurfaceVariant, itemAccentColor: t.primary, itemBlocksBackgroundColor: t.surfaceContainerLow, itemModalBlocksBackgroundColor: t.surfaceContainerLow, itemHighlightedBackgroundColor: t.surfaceContainerHigh, itemBlocksSeparatorColor: t.outlineVariant, itemPlainSeparatorColor: t.outlineVariant, disclosureArrowColor: t.onSurfaceVariant, sectionHeaderTextColor: t.onSurfaceVariant, itemSwitchColors: switches,
        itemCheckColors: theme.list.itemCheckColors.withUpdated(fillColor: t.primary, strokeColor: t.outlineVariant, foregroundColor: t.onPrimary),
        controlSecondaryColor: t.onSurfaceVariant, mediaPlaceholderColor: t.surfaceContainerHigh, inputClearButtonColor: t.onSurfaceVariant,
        itemInputField: theme.list.itemInputField.withUpdated(backgroundColor: t.surfaceContainerHigh, strokeColor: t.outlineVariant, placeholderColor: t.onSurfaceVariant, primaryColor: t.onSurface, controlColor: t.primary))

    let chatList = theme.chatList.withUpdated(backgroundColor: t.surface, itemSeparatorColor: t.outlineVariant.withAlphaComponent(0.5), itemBackgroundColor: t.surfaceContainerLow, pinnedItemBackgroundColor: t.surfaceContainerLow, itemHighlightedBackgroundColor: t.surfaceContainerHigh, pinnedItemHighlightedBackgroundColor: t.surfaceContainerHigh, itemSelectedBackgroundColor: t.secondaryContainer, titleColor: t.onSurface, dateTextColor: t.onSurfaceVariant, authorNameColor: t.onSurface, messageTextColor: t.onSurfaceVariant, checkmarkColor: t.primary, unreadBadgeActiveBackgroundColor: t.primary, unreadBadgeActiveTextColor: t.onPrimary)

    func bubble(_ value: PresentationThemePartedColors, isOutgoing: Bool) -> PresentationThemePartedColors {
        let current = value.bubble
        let fill = isOutgoing ? spec.outgoingFill : spec.incomingFill
        let text = isOutgoing ? spec.outgoingText : spec.incomingText
        let highlight = skygramStyleHighlight(fill, dark: dark)
        let replacement = current.withUpdated(withWallpaper: current.withWallpaper.withUpdated(fill: editedFill(fill), highlightedFill: highlight, stroke: .clear), withoutWallpaper: current.withoutWallpaper.withUpdated(fill: editedFill(fill), highlightedFill: highlight, stroke: .clear))
        let detail = text.withAlphaComponent(0.86)
        let link = isOutgoing ? text : t.primary
        return value.withUpdated(bubble: replacement, primaryTextColor: text, secondaryTextColor: detail, linkTextColor: link, linkHighlightColor: link.withAlphaComponent(0.18), accentTextColor: link, accentControlColor: link, accentControlDisabledColor: link.withAlphaComponent(0.45), mediaActiveControlColor: text, mediaInactiveControlColor: text.withAlphaComponent(0.35), mediaControlInnerBackgroundColor: fill, pendingActivityColor: detail, fileTitleColor: text, fileDescriptionColor: detail, fileDurationColor: detail, textSelectionColor: link.withAlphaComponent(0.22), textSelectionKnobColor: link)
    }
    let message = theme.chat.message.withUpdated(incoming: bubble(theme.chat.message.incoming, isOutgoing: false), outgoing: bubble(theme.chat.message.outgoing, isOutgoing: true), outgoingCheckColor: spec.outgoingText.withAlphaComponent(0.86))
    let input = theme.chat.inputPanel.withUpdated(panelBackgroundColor: t.surface, panelBackgroundColorNoWallpaper: t.surface, panelSeparatorColor: .clear, panelControlAccentColor: t.primary, panelControlColor: t.onSurfaceVariant, inputBackgroundColor: t.surfaceContainerHigh, inputStrokeColor: .clear, inputPlaceholderColor: t.onSurfaceVariant, inputTextColor: t.onSurface, inputControlColor: t.primary, actionControlFillColor: t.primary, actionControlForegroundColor: t.onPrimary, primaryTextColor: t.onSurface, secondaryTextColor: t.onSurfaceVariant)
    let media = styledMediaPanel(theme.chat.inputMediaPanel, surface: t.surface, raised: t.surfaceContainerHigh, text: t.onSurface, secondary: t.onSurfaceVariant, accent: t.primary, border: t.outlineVariant)
    let buttons = theme.chat.inputButtonPanel.withUpdated(panelSeparatorColor: t.outlineVariant, panelBackgroundColor: t.surface, buttonFillColor: t.surfaceContainerHigh, buttonHighlightColor: t.primary.withAlphaComponent(0.15), buttonStrokeColor: t.outlineVariant, buttonHighlightedFillColor: t.surfaceContainerHigh, buttonHighlightedStrokeColor: t.primary, buttonTextColor: t.onSurface)
    let history = theme.chat.historyNavigation.withUpdated(fillColor: t.surface, strokeColor: t.outlineVariant, foregroundColor: t.primary, badgeBackgroundColor: t.primary, badgeStrokeColor: t.surface, badgeTextColor: t.onPrimary)
    let chat = theme.chat.withUpdated(message: message, inputPanel: input, inputMediaPanel: media, inputButtonPanel: buttons, historyNavigation: history)

    let actions = theme.actionSheet.withUpdated(opaqueItemBackgroundColor: t.surfaceContainerHigh, itemBackgroundColor: t.surfaceContainerHigh, opaqueItemHighlightedBackgroundColor: t.surfaceContainerHighest, itemHighlightedBackgroundColor: t.surfaceContainerHighest, opaqueItemSeparatorColor: t.outlineVariant, standardActionTextColor: t.primary, primaryTextColor: t.onSurface, secondaryTextColor: t.onSurfaceVariant, controlAccentColor: t.primary, inputBackgroundColor: t.surfaceContainerHighest, inputBorderColor: .clear, inputPlaceholderColor: t.onSurfaceVariant, inputTextColor: t.onSurface, inputClearButtonColor: t.onSurfaceVariant, checkContentColor: t.primary)
    let menu = theme.contextMenu.withUpdated(backgroundColor: t.surfaceContainerHigh, itemSeparatorColor: t.outlineVariant, sectionSeparatorColor: t.outlineVariant, itemBackgroundColor: t.surfaceContainerHigh, itemHighlightedBackgroundColor: t.surfaceContainerHighest, primaryColor: t.onSurface, secondaryColor: t.onSurfaceVariant)
    let notification = theme.inAppNotification.withUpdated(fillColor: t.surfaceContainerHigh, primaryTextColor: t.onSurface)

    let result = PresentationTheme(name: theme.name, index: theme.index, referenceTheme: theme.referenceTheme, overallDarkAppearance: dark, intro: theme.intro, passcode: theme.passcode, rootController: root, list: list, chatList: chatList, chat: chat, actionSheet: actions, contextMenu: menu, inAppNotification: notification, chart: theme.chart, preview: theme.preview)
    result.forceSync = theme.forceSync
    result.starGift = theme.starGift
    return skygramApplyGlobalSurfaces(result, background: t.surfaceContainerLowest, surface: t.surface, raised: t.surfaceContainerHigh, text: t.onSurface, secondary: t.onSurfaceVariant, accent: t.primary, border: t.outlineVariant, destructive: dark ? UIColor(rgb: 0xF2B8B5) : UIColor(rgb: 0xB3261E), dark: dark)
}

/// A palette over the user's light or dark Telegram theme. Layouts that use their own renderer keep their existing appearance.
func skygramVisualTheme(_ theme: PresentationTheme, bubbleless: Bool = false) -> PresentationTheme {
    // Bubbleless messages keep Telegram's native layout while the rest of the interface still uses
    // the selected NortGram palette.
    let global = DesignStyle.current
    let base = skygramPalette(theme, design: global)
    guard SkygramDesignPart.enabled || bubbleless else { return base }
    // Always resolve each palette from the original Telegram theme, including Classic.
    var palettes = [global: base]
    func resolve(_ part: SkygramDesignPart) -> PresentationTheme {
        if part == .menu && !SkygramStyledSurface.menu.enabled { return theme }
        if part == .navigation && !SkygramStyledSurface.navigation.enabled { return theme }
        let design = part.style
        if let palette = palettes[design] { return palette }
        let palette = skygramPalette(theme, design: design)
        palettes[design] = palette
        return palette
    }
    let tab = resolve(.tabBar).rootController.tabBar
    let messages: PresentationThemeChat
    if bubbleless {
        let accent = base.list.itemAccentColor
        let text = base.list.itemPrimaryTextColor
        let secondary = base.list.itemSecondaryTextColor
        let outgoing = theme.chat.message.outgoing.withUpdated(
            primaryTextColor: text, secondaryTextColor: secondary, linkTextColor: accent,
            linkHighlightColor: accent.withAlphaComponent(0.18), accentTextColor: accent,
            accentControlColor: accent, mediaActiveControlColor: accent,
            mediaInactiveControlColor: accent.withAlphaComponent(0.4), pendingActivityColor: secondary,
            fileTitleColor: accent, fileDescriptionColor: secondary, fileDurationColor: secondary
        )
        messages = theme.chat.withUpdated(message: theme.chat.message.withUpdated(outgoing: outgoing, outgoingCheckColor: accent))
    } else {
        messages = resolve(.messages).chat
    }
    let composer = resolve(.composer).chat
    let chat = messages.withUpdated(inputPanel: composer.inputPanel, inputMediaPanel: composer.inputMediaPanel, inputButtonPanel: composer.inputButtonPanel)
    let navigation = resolve(.navigation).rootController
    let menu = resolve(.menu)
    let list = resolve(.chatList).chatList
    let result = PresentationTheme(name: base.name, index: base.index, referenceTheme: base.referenceTheme, overallDarkAppearance: base.overallDarkAppearance, intro: base.intro, passcode: base.passcode, rootController: base.rootController.withUpdated(tabBar: tab, navigationBar: navigation.navigationBar, navigationSearchBar: navigation.navigationSearchBar), list: base.list, chatList: list, chat: chat, actionSheet: menu.actionSheet, contextMenu: menu.contextMenu, inAppNotification: base.inAppNotification, chart: base.chart, preview: base.preview)
    if SkygramDesignPart.music.style != global {
        result.skygramMusicTheme = resolve(.music)
    }
    result.forceSync = base.forceSync
    result.starGift = base.starGift
    return result
}

public func skygramDialogAppearance(_ data: PresentationData, design: DesignStyle) -> (PresentationTheme, PresentationChatBubbleCorners) {
    guard data.chatBubbleCorners.bubbleMode else { return (data.theme, data.chatBubbleCorners) }
    let palette = skygramPalette(data.theme, design: design)
    let spec = design == .telegramX ? SkygramStyleSpec(tokens: ThemeTokensProvider.tokens(style: .telegramX, dark: palette.overallDarkAppearance, seed: .purple)) : SkygramStyleSpecs.spec(for: design.legacyStyle, dark: palette.overallDarkAppearance, accent: SkygramVisualStyle.accent(for: design.legacyStyle), brightness: SkygramVisualStyle.materialBrightness, saturation: SkygramVisualStyle.materialSaturation)
    let spacing = ThemeTokensProvider.tokens(style: design, dark: palette.overallDarkAppearance, seed: MaterialSeed(rawValue: SkygramVisualStyle.accent(for: .material)) ?? .purple).spacing
    var corners = data.chatBubbleCorners
    corners.mainRadius = spec.bubbleCorner
    corners.auxiliaryRadius = spec.bubbleAuxiliaryCorner
    corners.mergeBubbleCorners = true
    corners.hasTails = spec.bubbleTails
    corners.skygramTextPadding = spacing.bubblePaddingHorizontal
    corners.skygramVerticalPadding = spacing.bubblePaddingVertical
    return (palette, editedCorners(corners))
}

private func skygramPalette(_ theme: PresentationTheme, design: DesignStyle) -> PresentationTheme {
    let style = design.legacyStyle
    guard style == .material || style == .nothing || style == .iMessage || design == .telegramX else {
        guard SkygramDetail.bubbleEditor.enabled else { return theme }
        func edit(_ part: PresentationThemePartedColors) -> PresentationThemePartedColors {
            let original = part.bubble
            guard let first = original.withWallpaper.fill.first, let second = original.withoutWallpaper.fill.first else { return part }
            return part.withUpdated(bubble: original.withUpdated(withWallpaper: original.withWallpaper.withUpdated(fill: editedFill(first)), withoutWallpaper: original.withoutWallpaper.withUpdated(fill: editedFill(second))))
        }
        let message = theme.chat.message.withUpdated(incoming: edit(theme.chat.message.incoming), outgoing: edit(theme.chat.message.outgoing))
        let result = PresentationTheme(name: theme.name, index: theme.index, referenceTheme: theme.referenceTheme, overallDarkAppearance: theme.overallDarkAppearance, intro: theme.intro, passcode: theme.passcode, rootController: theme.rootController, list: theme.list, chatList: theme.chatList, chat: theme.chat.withUpdated(message: message), actionSheet: theme.actionSheet, contextMenu: theme.contextMenu, inAppNotification: theme.inAppNotification, chart: theme.chart, preview: theme.preview)
        result.forceSync = theme.forceSync
        result.starGift = theme.starGift
        return result
    }
    let dark = theme.overallDarkAppearance
    let spec = design == .telegramX ? SkygramStyleSpec(tokens: ThemeTokensProvider.tokens(style: .telegramX, dark: dark, seed: .purple)) : SkygramStyleSpecs.spec(for: style, dark: dark, accent: SkygramVisualStyle.accent(for: style), brightness: SkygramVisualStyle.materialBrightness, saturation: SkygramVisualStyle.materialSaturation)
    if style == .material {
        return skygramMaterialTheme(theme, dark: dark, spec: spec)
    }
    let tab = theme.rootController.tabBar.withUpdated(backgroundColor: spec.surface, separatorColor: spec.border, iconColor: spec.secondary, selectedIconColor: spec.accent, textColor: spec.secondary, selectedTextColor: spec.accent, badgeBackgroundColor: spec.accent, badgeTextColor: spec.actionControlForeground)
    let navigation = theme.rootController.navigationBar.withUpdated(buttonColor: spec.accent, primaryTextColor: spec.foreground, secondaryTextColor: spec.secondary, controlColor: spec.accent, accentTextColor: spec.accent, blurredBackgroundColor: spec.surface, opaqueBackgroundColor: spec.surface, separatorColor: spec.border)
    let search = theme.rootController.navigationSearchBar.withUpdated(backgroundColor: spec.surface, accentColor: spec.accent, inputFillColor: spec.raised, inputTextColor: spec.foreground, inputPlaceholderTextColor: spec.secondary, inputIconColor: spec.secondary)
    let root = theme.rootController.withUpdated(tabBar: tab, navigationBar: navigation, navigationSearchBar: search)
    let switches = theme.list.itemSwitchColors.withUpdated(positiveColor: spec.accent)
    let list = theme.list.withUpdated(blocksBackgroundColor: spec.background, modalBlocksBackgroundColor: spec.background, plainBackgroundColor: spec.background, modalPlainBackgroundColor: spec.background, itemPrimaryTextColor: spec.foreground, itemSecondaryTextColor: spec.secondary, itemAccentColor: spec.accent, itemBlocksBackgroundColor: spec.surface, itemModalBlocksBackgroundColor: spec.surface, itemHighlightedBackgroundColor: spec.raised, itemBlocksSeparatorColor: spec.border, itemPlainSeparatorColor: spec.border, disclosureArrowColor: spec.secondary, sectionHeaderTextColor: spec.secondary, itemSwitchColors: switches,
        itemCheckColors: theme.list.itemCheckColors.withUpdated(fillColor: spec.accent, strokeColor: spec.border, foregroundColor: spec.actionControlForeground),
        controlSecondaryColor: spec.secondary, mediaPlaceholderColor: spec.raised, inputClearButtonColor: spec.secondary,
        itemInputField: theme.list.itemInputField.withUpdated(backgroundColor: spec.raised, strokeColor: spec.border, placeholderColor: spec.secondary, primaryColor: spec.foreground, controlColor: spec.accent))
    let chatList = theme.chatList.withUpdated(backgroundColor: spec.chatListBackground, itemSeparatorColor: spec.border, itemBackgroundColor: spec.chatListRowBackground, pinnedItemBackgroundColor: spec.chatListRowBackground, itemHighlightedBackgroundColor: spec.raised, pinnedItemHighlightedBackgroundColor: spec.raised, itemSelectedBackgroundColor: spec.raised, titleColor: spec.foreground, dateTextColor: spec.secondary, authorNameColor: spec.foreground, messageTextColor: spec.secondary, checkmarkColor: spec.accent, unreadBadgeActiveBackgroundColor: spec.accent, unreadBadgeActiveTextColor: spec.actionControlForeground)
    func bubble(_ value: PresentationThemePartedColors, isOutgoing: Bool) -> PresentationThemePartedColors {
        let current = value.bubble
        let fill = isOutgoing ? spec.outgoingFill : spec.incomingFill
        let text = isOutgoing ? spec.outgoingText : spec.incomingText
        let highlight = skygramStyleHighlight(fill, dark: dark)
        let stroke: UIColor = spec.bubbleBorder ? spec.border : .clear
        let replacement = current.withUpdated(withWallpaper: current.withWallpaper.withUpdated(fill: editedFill(fill), highlightedFill: highlight, stroke: stroke), withoutWallpaper: current.withoutWallpaper.withUpdated(fill: editedFill(fill), highlightedFill: highlight, stroke: stroke))
        let detail = text.withAlphaComponent(0.8)
        let link = isOutgoing ? text : spec.accent
        return value.withUpdated(bubble: replacement, primaryTextColor: text, secondaryTextColor: detail, linkTextColor: link, linkHighlightColor: link.withAlphaComponent(0.18), accentTextColor: link, accentControlColor: link, accentControlDisabledColor: link.withAlphaComponent(0.45), mediaActiveControlColor: text, mediaInactiveControlColor: text.withAlphaComponent(0.35), mediaControlInnerBackgroundColor: fill, pendingActivityColor: detail, fileTitleColor: text, fileDescriptionColor: detail, fileDurationColor: detail, textSelectionColor: link.withAlphaComponent(0.22), textSelectionKnobColor: link)
    }
    let message = theme.chat.message.withUpdated(incoming: bubble(theme.chat.message.incoming, isOutgoing: false), outgoing: bubble(theme.chat.message.outgoing, isOutgoing: true), outgoingCheckColor: spec.outgoingText.withAlphaComponent(0.8))
    let input = theme.chat.inputPanel.withUpdated(panelBackgroundColor: spec.surface, panelBackgroundColorNoWallpaper: spec.surface, panelSeparatorColor: spec.border, panelControlAccentColor: spec.accent, panelControlColor: spec.secondary, inputBackgroundColor: spec.surface, inputStrokeColor: spec.border, inputPlaceholderColor: spec.secondary, inputTextColor: spec.foreground, inputControlColor: spec.accent, actionControlFillColor: spec.accent, actionControlForegroundColor: spec.actionControlForeground, primaryTextColor: spec.foreground, secondaryTextColor: spec.secondary)
    let media = styledMediaPanel(theme.chat.inputMediaPanel, surface: spec.surface, raised: spec.raised, text: spec.foreground, secondary: spec.secondary, accent: spec.accent, border: spec.border)
    let buttons = theme.chat.inputButtonPanel.withUpdated(panelSeparatorColor: spec.border, panelBackgroundColor: spec.surface, buttonFillColor: spec.raised, buttonHighlightColor: spec.accent.withAlphaComponent(0.15), buttonStrokeColor: spec.border, buttonHighlightedFillColor: spec.raised, buttonHighlightedStrokeColor: spec.accent, buttonTextColor: spec.foreground)
    let history = theme.chat.historyNavigation.withUpdated(fillColor: spec.surface, strokeColor: spec.border, foregroundColor: spec.accent, badgeBackgroundColor: spec.accent, badgeStrokeColor: spec.surface, badgeTextColor: spec.actionControlForeground)
    let chat = theme.chat.withUpdated(message: message, inputPanel: input, inputMediaPanel: media, inputButtonPanel: buttons, historyNavigation: history)
    let actions = theme.actionSheet.withUpdated(opaqueItemBackgroundColor: spec.surface, itemBackgroundColor: spec.surface, opaqueItemHighlightedBackgroundColor: spec.raised, itemHighlightedBackgroundColor: spec.raised, opaqueItemSeparatorColor: spec.border, standardActionTextColor: spec.accent, primaryTextColor: spec.foreground, secondaryTextColor: spec.secondary, controlAccentColor: spec.accent)
    let menu = theme.contextMenu.withUpdated(backgroundColor: spec.surface, itemSeparatorColor: spec.border, sectionSeparatorColor: spec.border, itemBackgroundColor: spec.surface, itemHighlightedBackgroundColor: spec.raised, primaryColor: spec.foreground, secondaryColor: spec.secondary)
    let result = PresentationTheme(name: theme.name, index: theme.index, referenceTheme: theme.referenceTheme, overallDarkAppearance: dark, intro: theme.intro, passcode: theme.passcode, rootController: root, list: list, chatList: chatList, chat: chat, actionSheet: actions, contextMenu: menu, inAppNotification: theme.inAppNotification, chart: theme.chart, preview: theme.preview)
    result.forceSync = theme.forceSync
    result.starGift = theme.starGift
    return skygramApplyGlobalSurfaces(result, background: spec.background, surface: spec.surface, raised: spec.raised, text: spec.foreground, secondary: spec.secondary, accent: spec.accent, border: spec.border, destructive: theme.list.itemDestructiveColor, dark: dark)
}
