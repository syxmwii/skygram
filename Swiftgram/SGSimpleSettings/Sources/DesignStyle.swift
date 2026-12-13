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

/// These overrides never replace the global design. Disabling them is reversible.
public enum SkygramDesignPart: String, CaseIterable {
    case tabBar, messages, profile, chatList, music, player, chatTitle, composer, menu, reactions, navigation

    private static let enabledKey = "skygram.designMix.enabled"
    private var key: String { "skygram.designMix." + self.rawValue }

    public static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: enabledKey)
            notify()
        }
    }

    public var selection: DesignStyle? {
        get { UserDefaults.standard.string(forKey: key).flatMap(DesignStyle.init(rawValue:)) }
        nonmutating set {
            UserDefaults.standard.set(newValue?.rawValue, forKey: key)
            Self.notify()
        }
    }

    public var style: DesignStyle {
        if Self.enabled, let selection { return selection }
        if self == .composer { return Self.messages.style }
        return DesignStyle.current
    }

    public static var composerRoundness: Int32? {
        get {
            guard enabled, let value = UserDefaults.standard.object(forKey: "skygram.composerRoundness") as? Int else { return nil }
            return Int32(max(0, min(100, value)))
        }
        set {
            if let value = newValue {
                UserDefaults.standard.set(Int(max(0, min(100, value))), forKey: "skygram.composerRoundness")
            } else {
                UserDefaults.standard.removeObject(forKey: "skygram.composerRoundness")
            }
            notify()
        }
    }

    public static var chatCardRoundness: Int32? {
        get {
            guard enabled, let value = UserDefaults.standard.object(forKey: "skygram.chatCardRoundness") as? Int else { return nil }
            return Int32(max(0, min(100, value)))
        }
        set {
            if let value = newValue {
                UserDefaults.standard.set(Int(max(0, min(100, value))), forKey: "skygram.chatCardRoundness")
            } else {
                UserDefaults.standard.removeObject(forKey: "skygram.chatCardRoundness")
            }
            notify()
        }
    }

    public static var usesChatCards: Bool {
        chatList.style == .materialExpressive || chatCardRoundness != nil
    }

    public static func reset() {
        UserDefaults.standard.removeObject(forKey: "skygram.chatCardRoundness")
        UserDefaults.standard.removeObject(forKey: "skygram.composerRoundness")
        for part in allCases { UserDefaults.standard.removeObject(forKey: part.key) }
        notify()
    }

    private static func notify() {
        NotificationCenter.default.post(name: DesignStyle.didChange, object: nil)
    }
}
