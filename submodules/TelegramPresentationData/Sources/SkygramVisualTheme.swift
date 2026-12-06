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

func skygramVisualCorners(_ corners: PresentationChatBubbleCorners) -> PresentationChatBubbleCorners {
    var result = corners
    let style = SkygramVisualStyle.atLaunch
    if style == .iMessage {
        result.bubbleMode = true
        result.serifMessageText = false
    }
    guard result.bubbleMode else {
        return result
    }
    let shape = SkygramVisualStyle.bubbleShapeAtLaunch
    if shape == .style && (style == .material || style == .nothing || style == .iMessage) {
        let spec = SkygramStyleSpecs.current(dark: false)
        result.mainRadius = spec.bubbleCorner
        result.auxiliaryRadius = spec.bubbleAuxiliaryCorner
        result.mergeBubbleCorners = style == .iMessage
        result.hasTails = spec.bubbleTails
    } else if shape == .rounded {
        result.mainRadius = 21.0
        result.auxiliaryRadius = 8.0
        result.hasTails = false
    } else if shape == .square || (shape == .style && style == .nothing) {
        result.mainRadius = 6.0
        result.auxiliaryRadius = 3.0
        result.hasTails = false
    }
    return result
}

func skygramVisualWallpaper(_ wallpaper: TelegramWallpaper, theme: PresentationTheme) -> TelegramWallpaper {
    guard SkygramVisualStyle.atLaunch == .iMessage else {
        return wallpaper
    }
    return .color(theme.overallDarkAppearance ? 0x000000 : 0xffffff)
}

/// A palette over the user's light or dark Telegram theme. Layouts that use their own renderer keep their existing appearance.
func skygramVisualTheme(_ theme: PresentationTheme) -> PresentationTheme {
    let style = SkygramVisualStyle.atLaunch
    guard style == .material || style == .nothing || style == .iMessage else {
        return theme
    }
    let dark = theme.overallDarkAppearance
    let spec = SkygramStyleSpecs.current(dark: dark)
    let tab = theme.rootController.tabBar.withUpdated(backgroundColor: spec.surface, separatorColor: spec.border, iconColor: spec.secondary, selectedIconColor: spec.accent, textColor: spec.secondary, selectedTextColor: spec.accent, badgeBackgroundColor: spec.accent, badgeTextColor: spec.actionControlForeground)
    let navigation = theme.rootController.navigationBar.withUpdated(buttonColor: spec.accent, primaryTextColor: spec.foreground, secondaryTextColor: spec.secondary, controlColor: spec.accent, accentTextColor: spec.accent, blurredBackgroundColor: spec.surface, opaqueBackgroundColor: spec.surface, separatorColor: spec.border)
    let search = theme.rootController.navigationSearchBar.withUpdated(backgroundColor: spec.surface, accentColor: spec.accent, inputFillColor: spec.raised, inputTextColor: spec.foreground, inputPlaceholderTextColor: spec.secondary, inputIconColor: spec.secondary)
    let root = theme.rootController.withUpdated(tabBar: tab, navigationBar: navigation, navigationSearchBar: search)
    let switches = theme.list.itemSwitchColors.withUpdated(positiveColor: spec.accent)
    let list = theme.list.withUpdated(blocksBackgroundColor: spec.background, modalBlocksBackgroundColor: spec.background, plainBackgroundColor: spec.background, modalPlainBackgroundColor: spec.background, itemPrimaryTextColor: spec.foreground, itemSecondaryTextColor: spec.secondary, itemAccentColor: spec.accent, itemBlocksBackgroundColor: spec.surface, itemModalBlocksBackgroundColor: spec.surface, itemHighlightedBackgroundColor: spec.raised, itemBlocksSeparatorColor: spec.border, itemPlainSeparatorColor: spec.border, disclosureArrowColor: spec.secondary, sectionHeaderTextColor: spec.secondary, itemSwitchColors: switches)
    let chatList = theme.chatList.withUpdated(backgroundColor: spec.chatListBackground, itemSeparatorColor: spec.border, itemBackgroundColor: spec.chatListRowBackground, pinnedItemBackgroundColor: spec.chatListRowBackground, itemHighlightedBackgroundColor: spec.raised, pinnedItemHighlightedBackgroundColor: spec.raised, itemSelectedBackgroundColor: spec.raised, titleColor: spec.foreground, dateTextColor: spec.secondary, authorNameColor: spec.foreground, messageTextColor: spec.secondary, checkmarkColor: spec.accent, unreadBadgeActiveBackgroundColor: spec.accent, unreadBadgeActiveTextColor: spec.actionControlForeground)
    func bubble(_ value: PresentationThemePartedColors, isOutgoing: Bool) -> PresentationThemePartedColors {
        let current = value.bubble
        let fill = isOutgoing ? spec.outgoingFill : spec.incomingFill
        let text = isOutgoing ? spec.outgoingText : spec.incomingText
        let highlight = skygramStyleHighlight(fill, dark: dark)
        let stroke: UIColor = spec.bubbleBorder ? spec.border : .clear
        let replacement = current.withUpdated(withWallpaper: current.withWallpaper.withUpdated(fill: [fill], highlightedFill: highlight, stroke: stroke), withoutWallpaper: current.withoutWallpaper.withUpdated(fill: [fill], highlightedFill: highlight, stroke: stroke))
        let detail = text.withAlphaComponent(0.8)
        let link = isOutgoing ? text : spec.accent
        return value.withUpdated(bubble: replacement, primaryTextColor: text, secondaryTextColor: detail, linkTextColor: link, accentTextColor: link, accentControlColor: link, mediaActiveControlColor: text, fileTitleColor: text, fileDescriptionColor: detail, fileDurationColor: detail)
    }
    let message = theme.chat.message.withUpdated(incoming: bubble(theme.chat.message.incoming, isOutgoing: false), outgoing: bubble(theme.chat.message.outgoing, isOutgoing: true), outgoingCheckColor: spec.outgoingText.withAlphaComponent(0.8))
    let input = theme.chat.inputPanel.withUpdated(panelBackgroundColor: spec.surface, panelBackgroundColorNoWallpaper: spec.surface, panelSeparatorColor: spec.border, panelControlAccentColor: spec.accent, panelControlColor: spec.secondary, inputBackgroundColor: spec.surface, inputStrokeColor: spec.border, inputPlaceholderColor: spec.secondary, inputTextColor: spec.foreground, inputControlColor: spec.accent, actionControlFillColor: spec.accent, actionControlForegroundColor: spec.actionControlForeground, primaryTextColor: spec.foreground, secondaryTextColor: spec.secondary)
    let chat = theme.chat.withUpdated(message: message, inputPanel: input)
    let actions = theme.actionSheet.withUpdated(opaqueItemBackgroundColor: spec.surface, itemBackgroundColor: spec.surface, opaqueItemHighlightedBackgroundColor: spec.raised, itemHighlightedBackgroundColor: spec.raised, opaqueItemSeparatorColor: spec.border, standardActionTextColor: spec.accent, primaryTextColor: spec.foreground, secondaryTextColor: spec.secondary, controlAccentColor: spec.accent)
    let menu = theme.contextMenu.withUpdated(backgroundColor: spec.surface, itemSeparatorColor: spec.border, sectionSeparatorColor: spec.border, itemBackgroundColor: spec.surface, itemHighlightedBackgroundColor: spec.raised, primaryColor: spec.foreground, secondaryColor: spec.secondary)
    let result = PresentationTheme(name: theme.name, index: theme.index, referenceTheme: theme.referenceTheme, overallDarkAppearance: dark, intro: theme.intro, passcode: theme.passcode, rootController: root, list: list, chatList: chatList, chat: chat, actionSheet: actions, contextMenu: menu, inAppNotification: theme.inAppNotification, chart: theme.chart, preview: theme.preview)
    result.forceSync = theme.forceSync
    result.starGift = theme.starGift
    return result
}
