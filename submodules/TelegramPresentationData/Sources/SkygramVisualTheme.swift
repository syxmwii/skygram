import UIKit
import Display
import SGSimpleSettings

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

func skygramVisualCorners(_ corners: PresentationChatBubbleCorners) -> PresentationChatBubbleCorners {
    guard corners.bubbleMode else { return corners }
    var result = corners
    let shape = SkygramVisualStyle.bubbleShapeAtLaunch
    if shape == .rounded || (shape == .style && SkygramVisualStyle.atLaunch == .material) {
        result.mainRadius = 21.0
        result.auxiliaryRadius = 8.0
        result.hasTails = false
    } else if shape == .square || (shape == .style && SkygramVisualStyle.atLaunch == .nothing) {
        result.mainRadius = 6.0
        result.auxiliaryRadius = 3.0
        result.hasTails = false
    }
    return result
}

/// A palette over the user's light or dark Telegram theme. Layouts that use their own renderer keep their existing appearance.
func skygramVisualTheme(_ theme: PresentationTheme) -> PresentationTheme {
    let style = SkygramVisualStyle.atLaunch
    guard style == .material || style == .nothing else { return theme }
    let dark = theme.overallDarkAppearance
    let material = style == .material
    let palette = skygramMaterialPalette(index: SkygramVisualStyle.accentAtLaunch, dark: dark, brightness: SkygramVisualStyle.materialBrightnessAtLaunch, saturation: SkygramVisualStyle.materialSaturationAtLaunch)
    let background = material ? palette.background : UIColor(rgb: dark ? 0x101010 : 0xf4f4f4)
    let surface = material ? palette.surface : UIColor(rgb: dark ? 0x202020 : 0xffffff)
    let raised = material ? palette.raised : UIColor(rgb: dark ? 0x2d2d2d : 0xe9e9e9)
    let foreground = UIColor(rgb: dark ? 0xf4f1f5 : 0x1b1b1d)
    let secondary = UIColor(rgb: dark ? 0xbfb8c3 : 0x68636e)
    let accentColors: [UInt32] = dark ? [0xff6b61, 0xffffff, 0xffc257] : [0xc52e24, 0x222222, 0x8c5300]
    let accent = material ? palette.accent : UIColor(rgb: accentColors[max(0, min(2, SkygramVisualStyle.accentAtLaunch))])
    let border = UIColor(rgb: dark ? 0x4a454d : 0xdfdae1)
    let outgoing = material ? palette.outgoing : UIColor(rgb: dark ? 0x373737 : 0xe3e3e3)
    let tab = theme.rootController.tabBar.withUpdated(backgroundColor: background, separatorColor: border, iconColor: secondary, selectedIconColor: accent, textColor: secondary, selectedTextColor: accent, badgeBackgroundColor: accent, badgeTextColor: dark ? .black : .white)
    let navigation = theme.rootController.navigationBar.withUpdated(buttonColor: accent, primaryTextColor: foreground, secondaryTextColor: secondary, controlColor: accent, accentTextColor: accent, blurredBackgroundColor: background, opaqueBackgroundColor: background, separatorColor: border)
    let search = theme.rootController.navigationSearchBar.withUpdated(backgroundColor: background, accentColor: accent, inputFillColor: raised, inputTextColor: foreground, inputPlaceholderTextColor: secondary, inputIconColor: secondary)
    let root = theme.rootController.withUpdated(tabBar: tab, navigationBar: navigation, navigationSearchBar: search)
    let switches = theme.list.itemSwitchColors.withUpdated(positiveColor: accent)
    let list = theme.list.withUpdated(blocksBackgroundColor: background, modalBlocksBackgroundColor: background, plainBackgroundColor: background, modalPlainBackgroundColor: background, itemPrimaryTextColor: foreground, itemSecondaryTextColor: secondary, itemAccentColor: accent, itemBlocksBackgroundColor: surface, itemModalBlocksBackgroundColor: surface, itemHighlightedBackgroundColor: raised, itemBlocksSeparatorColor: border, itemPlainSeparatorColor: border, disclosureArrowColor: secondary, sectionHeaderTextColor: secondary, itemSwitchColors: switches)
    let chatList = theme.chatList.withUpdated(backgroundColor: background, itemSeparatorColor: border, itemBackgroundColor: material ? surface : background, pinnedItemBackgroundColor: surface, itemHighlightedBackgroundColor: raised, pinnedItemHighlightedBackgroundColor: raised, itemSelectedBackgroundColor: raised, titleColor: foreground, dateTextColor: secondary, authorNameColor: foreground, messageTextColor: secondary, checkmarkColor: accent, unreadBadgeActiveBackgroundColor: accent, unreadBadgeActiveTextColor: dark ? .black : .white)
    func bubble(_ value: PresentationThemePartedColors, fill: UIColor) -> PresentationThemePartedColors {
        let current = value.bubble
        let replacement = current.withUpdated(withWallpaper: current.withWallpaper.withUpdated(fill: [fill], highlightedFill: raised, stroke: border), withoutWallpaper: current.withoutWallpaper.withUpdated(fill: [fill], highlightedFill: raised, stroke: border))
        return value.withUpdated(bubble: replacement, primaryTextColor: foreground, secondaryTextColor: secondary, linkTextColor: accent, accentTextColor: accent, accentControlColor: accent)
    }
    let message = theme.chat.message.withUpdated(incoming: bubble(theme.chat.message.incoming, fill: surface), outgoing: bubble(theme.chat.message.outgoing, fill: outgoing), outgoingCheckColor: accent)
    let input = theme.chat.inputPanel.withUpdated(panelBackgroundColor: background, panelBackgroundColorNoWallpaper: background, panelSeparatorColor: border, panelControlAccentColor: accent, panelControlColor: secondary, inputBackgroundColor: surface, inputStrokeColor: border, inputPlaceholderColor: secondary, inputTextColor: foreground, inputControlColor: accent, actionControlFillColor: accent, actionControlForegroundColor: dark ? .black : .white, primaryTextColor: foreground, secondaryTextColor: secondary)
    let chat = theme.chat.withUpdated(message: message, inputPanel: input)
    let actions = theme.actionSheet.withUpdated(opaqueItemBackgroundColor: surface, itemBackgroundColor: surface, opaqueItemHighlightedBackgroundColor: raised, itemHighlightedBackgroundColor: raised, opaqueItemSeparatorColor: border, standardActionTextColor: accent, primaryTextColor: foreground, secondaryTextColor: secondary, controlAccentColor: accent)
    let menu = theme.contextMenu.withUpdated(backgroundColor: surface, itemSeparatorColor: border, sectionSeparatorColor: border, itemBackgroundColor: surface, itemHighlightedBackgroundColor: raised, primaryColor: foreground, secondaryColor: secondary)
    let result = PresentationTheme(name: theme.name, index: theme.index, referenceTheme: theme.referenceTheme, overallDarkAppearance: dark, intro: theme.intro, passcode: theme.passcode, rootController: root, list: list, chatList: chatList, chat: chat, actionSheet: actions, contextMenu: menu, inAppNotification: theme.inAppNotification, chart: theme.chart, preview: theme.preview)
    result.forceSync = theme.forceSync
    result.starGift = theme.starGift
    return result
}
