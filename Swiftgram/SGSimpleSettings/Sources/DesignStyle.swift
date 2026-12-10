import Foundation

/// The interface design family. `classic` is the current Telegram look and the rollback path.
public enum DesignStyle: String, CaseIterable {
    case materialExpressive
    case nothing
    case iMessage
    case classic

    private static let key = "skygram.designStyle.v1"
    public static let didChange = Notification.Name("Skygram.DesignStyle.didChange")

    public static var current: DesignStyle {
        if let raw = UserDefaults.standard.string(forKey: key), let value = DesignStyle(rawValue: raw) {
            return value
        }
        // Migration from the launch-time visual style of earlier builds.
        switch SkygramVisualStyle.selected {
        case .material:
            return .materialExpressive
        case .nothing:
            return .nothing
        case .iMessage:
            return .iMessage
        case .skygram, .classic:
            return .classic
        }
    }

    public static func select(_ style: DesignStyle) {
        UserDefaults.standard.set(style.rawValue, forKey: key)
        // Keep the launch-time style in sync for the parts of the fork that still read it.
        SkygramVisualStyle.select(style.legacyStyle)
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    /// The `SkygramVisualStyle` case whose layout rules this design uses.
    public var legacyStyle: SkygramVisualStyle {
        switch self {
        case .materialExpressive:
            return .material
        case .nothing:
            return .nothing
        case .iMessage:
            return .iMessage
        case .classic:
            return .skygram
        }
    }

    public var title: String {
        switch self {
        case .materialExpressive:
            return "Material Expressive"
        case .nothing:
            return "Nothing OS"
        case .iMessage:
            return "iMessage"
        case .classic:
            return "Classic Telegram"
        }
    }
}

public extension SkygramVisualStyle {
    /// The style currently selected, not the one the process started with: switching applies live.
    static var current: SkygramVisualStyle {
        return DesignStyle.current.legacyStyle
    }
}
