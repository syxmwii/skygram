import Foundation

/// The interface design family. `classic` is the current Telegram look and the rollback path.
public enum DesignStyle: String, CaseIterable {
    case materialExpressive
    case nothing
    case iMessage
    case classic
    case telegramX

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
        SkygramVisualStyle.select(style.legacyStyle, preserving: style)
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
        case .classic, .telegramX:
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
        case .telegramX:
            return "Telegram X"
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
        chatList.style == .materialExpressive || chatList.style == .iMessage || chatCardRoundness != nil
    }

    public static func reset() {
        UserDefaults.standard.removeObject(forKey: "skygram.chatCardRoundness")
        UserDefaults.standard.removeObject(forKey: "skygram.composerRoundness")
        for part in allCases { UserDefaults.standard.removeObject(forKey: part.key) }
        for surface in ["title", "menu", "reaction", "navigation"] {
            UserDefaults.standard.removeObject(forKey: "skygram.style.surface." + surface)
        }
        notify()
    }

    private static func notify() {
        NotificationCenter.default.post(name: DesignStyle.didChange, object: nil)
    }
}

public enum SkygramDetail: String, CaseIterable {
    public static let previewIsland = Notification.Name("Skygram.Island.Preview")
    case islandPrivate
    case bubbleEditor, bubbleTails, bubbleGradient, scrollGradient, swapComposer, reverseAccessories, islandAlerts, islandActivities, topLeft, topRight, bottomLeft, bottomRight, opacity, gap
    case centerPortrait, hidePresence, largeTitle, wallpaperAccent, headerSearch, reverseHeaderButtons
    case panelSpeed, panelBounce, typingSpeed, typingTravel, playerSpeed, playerBounce

    private var key: String { "skygram.detail." + rawValue }
    public var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: key); notify() }
    }

    public static let motionChanged = Notification.Name("Skygram.DetailMotionChanged")
    public var amount: Int32 {
        get { Int32(max(0, min(100, UserDefaults.standard.object(forKey: key) as? Int ?? (self == .opacity ? 100 : self == .gap ? 0 : 50)))) }
        nonmutating set {
            let clamped = max(0, min(100, newValue))
            guard clamped != amount else { return }
            UserDefaults.standard.set(Int(clamped), forKey: key)
            NotificationCenter.default.post(name: Self.motionChanged, object: nil)
            guard Self.bubbleControls.contains(self) else { return }
            // Redraw the local preview immediately. Rebuild the app theme once the slider settles.
            DispatchQueue.main.async {
                Self.pendingBubbleUpdate?.cancel()
                let work = DispatchWorkItem { self.notify() }
                Self.pendingBubbleUpdate = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: work)
            }
        }
    }

    public var durationFactor: Double { 1.5 - Double(amount) / 100 }
    public var strength: CGFloat { CGFloat(amount) / 50 }

    private func notify() {
        NotificationCenter.default.post(name: DesignStyle.didChange, object: nil)
    }

    private static var pendingBubbleUpdate: DispatchWorkItem?
    private static let bubbleControls: [SkygramDetail] = [.topLeft, .topRight, .bottomLeft, .bottomRight, .opacity, .gap]
    public static var sendStyle: Int { UserDefaults.standard.integer(forKey: "skygram.sendStyle") }
    public static var iconPack: Int { UserDefaults.standard.integer(forKey: "skygram.iconPack") }

    public static func resetMotion() {
        for setting in [Self.panelSpeed, .panelBounce, .typingSpeed, .typingTravel, .playerSpeed, .playerBounce] {
            UserDefaults.standard.removeObject(forKey: setting.key)
        }
        NotificationCenter.default.post(name: DesignStyle.didChange, object: nil)
    }
}
