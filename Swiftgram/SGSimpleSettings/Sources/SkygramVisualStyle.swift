import Foundation

public enum SkygramBubbleShape: String, CaseIterable {
    case style, rounded, square
}

public enum SkygramVisualStyle: String, CaseIterable {
    case skygram, material, nothing, classic, iMessage

    private static let key = "skygram.visualStyle.v1"
    private static let accentKey = "skygram.visualStyle.accent.v1"
    private static let bubbleShapeKey = "skygram.visualStyle.bubbleShape.v1"
    private static let brightnessKey = "skygram.visualStyle.materialBrightness.v1"
    private static let saturationKey = "skygram.visualStyle.materialSaturation.v1"
    public static let didChange = Notification.Name("Skygram.VisualStyle.didChange")
    private static let launchSnapshot = (style: selected, accent: accent, bubbleShape: bubbleShape, brightness: materialBrightness, saturation: materialSaturation)
    public static var atLaunch: SkygramVisualStyle { return launchSnapshot.style }
    public static var accentAtLaunch: Int { return launchSnapshot.accent }
    public static var bubbleShapeAtLaunch: SkygramBubbleShape { return launchSnapshot.bubbleShape }
    public static var materialBrightnessAtLaunch: Int32 { return launchSnapshot.brightness }
    public static var materialSaturationAtLaunch: Int32 { return launchSnapshot.saturation }

    public static var selected: SkygramVisualStyle {
        return UserDefaults.standard.string(forKey: key).flatMap(SkygramVisualStyle.init(rawValue:)) ?? .skygram
    }

    public static var accent: Int { accent(for: selected) }

    private static let wallpaperSeed = "skygram.material.wallpaperSeed"
    public static func updateWallpaperAccent(_ seed: Int?) {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: wallpaperSeed) as? Int != seed else { return }
        defaults.set(seed, forKey: wallpaperSeed)
    }

    public static func accent(for selected: SkygramVisualStyle) -> Int {
        if selected == .material, SkygramDetail.wallpaperAccent.enabled,
           let seed = UserDefaults.standard.object(forKey: wallpaperSeed) as? Int, (0 ... 7).contains(seed) {
            return seed
        }
        let defaults = UserDefaults.standard
        let key = accentKey + "." + selected.rawValue
        let value = defaults.object(forKey: key) as? Int ?? defaults.integer(forKey: accentKey)
        return max(0, min(selected == .material ? 7 : 2, value))
    }

    public static func selectAccent(_ value: Int, for selected: SkygramVisualStyle = SkygramVisualStyle.selected) {
        UserDefaults.standard.set(max(0, min(selected == .material ? 7 : 2, value)), forKey: accentKey + "." + selected.rawValue)
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    public static var materialBrightness: Int32 {
        return Int32(max(0, min(100, (UserDefaults.standard.object(forKey: brightnessKey) as? Int) ?? 50)))
    }

    public static var materialSaturation: Int32 {
        return Int32(max(0, min(100, (UserDefaults.standard.object(forKey: saturationKey) as? Int) ?? 50)))
    }

    public static func setMaterialBrightness(_ value: Int32) {
        UserDefaults.standard.set(max(0, min(100, value)), forKey: brightnessKey)
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    public static func setMaterialSaturation(_ value: Int32) {
        UserDefaults.standard.set(max(0, min(100, value)), forKey: saturationKey)
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    public static var bubbleShape: SkygramBubbleShape {
        return UserDefaults.standard.string(forKey: bubbleShapeKey).flatMap(SkygramBubbleShape.init(rawValue:)) ?? .style
    }

    public static func selectBubbleShape(_ shape: SkygramBubbleShape) {
        UserDefaults.standard.set(shape.rawValue, forKey: bubbleShapeKey)
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    public static func select(_ style: SkygramVisualStyle, preserving selectedDesign: DesignStyle? = nil) {
        UserDefaults.standard.set(style.rawValue, forKey: key)
        // "Disable Liquid Glass" is its own toggle in Appearance. The design picker never yields `.classic`,
        // so only the legacy classic pick may turn it on; picking a design must not silently reset it.
        if style == .classic {
            AyuGramSettings.shared.updateExtra { $0.disableLiquidGlass = true }
        }
        // One source of truth for the design: the legacy style maps back into it.
        let design: DesignStyle
        switch style {
        case .material:
            design = .materialExpressive
        case .nothing:
            design = .nothing
        case .iMessage:
            design = .iMessage
        case .skygram, .classic:
            design = .classic
        }
        UserDefaults.standard.set((selectedDesign ?? design).rawValue, forKey: "skygram.designStyle.v1")
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}
