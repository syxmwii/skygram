import Foundation
import CoreFoundation

/// Only portable UI preferences may be captured. Account-specific keys, file paths,
/// chat contents, authentication, network routing and privacy controls stay local.
public enum SkygramSettingsProfiles {
    public enum Slot: String, CaseIterable {
        case work, home, night
        fileprivate var key: String { "skygram.profile.v1." + rawValue }

        fileprivate var initial: [String: Any] {
            switch self {
            case .work:
                return ["skygram.widgets.enabled": false, "skygram.messageTime.showSeconds": true,
                        "skygram.typingAnimation.enabled": false, "skygram.tapSound.preset": 0,
                        "skygram.style.surface.motion": false, "skygram.snippets.enabled": true]
            case .home:
                return ["skygram.widgets.enabled": true, "skygram.messageTime.showSeconds": false,
                        "skygram.typingAnimation.enabled": true, "skygram.tapSound.preset": 1,
                        "skygram.style.surface.motion": true]
            case .night:
                return ["skygram.widgets.enabled": false, "skygram.messageTime.showSeconds": false,
                        "skygram.typingAnimation.enabled": false, "skygram.tapSound.preset": 0,
                        "skygram.style.surface.motion": false]
            }
        }
    }

    private static let undoKey = "skygram.profile.undo.v1"
    public static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "skygram.profiles.enabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "skygram.profiles.enabled") }
    }
    public static var transferEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "skygram.transfer.enabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "skygram.transfer.enabled") }
    }

    private static let flags: Set<String> = [
        "skygram.detail.bubbleEditor", "skygram.detail.bubbleTails", "skygram.detail.bubbleGradient", "skygram.detail.scrollGradient", "skygram.detail.swapComposer", "skygram.detail.reverseAccessories", "skygram.detail.islandAlerts", "skygram.detail.islandActivities",
        "skygram.charts.light",
        "skygram.designMix.enabled", "skygram.typingAnimation.enabled", "skygram.interface.classicTabHighlight",
        "skygram.cancelSendingButton", "skygram.folderShortcut", "skygram.folderTabs", "skygram.messageTime.showSeconds",
        "skygram.glass.giftProgress", "skygram.glass.inlineButtons", "skygram.glass.inlineButtonsTint",
        "skygram.detail.centerPortrait", "skygram.detail.hidePresence", "skygram.detail.largeTitle",
        "skygram.detail.headerSearch", "skygram.detail.reverseHeaderButtons", "skygram.detail.wallpaperAccent",
        "skygram.glass.profilePills", "skygram.glass.systemInlineButtons", "skygram.style.surface.motion",
        "skygram.style.surface.title", "skygram.style.surface.menu", "skygram.style.surface.reaction",
        "skygram.style.surface.navigation", "skygram.snippets.enabled", "skygram.snippets.suggestions", "skygram.swipes.enabled",
        "skygram.widgets.events", "skygram.widgets.contacts", "skygram.widgets.music",
        "skygram.widgets.enabled", "skygram.widgets.clock", "skygram.widgets.calendar", "skygram.widgets.wind", "skygram.widgets.rain", "skygram.widgets.currency", "skygram.widgets.weather", "skygram.widgets.hideInSearch"
    ]
    private static let transferOnly: Set<String> = [
        "skygram.quickLock", "skygram.alwaysHD", "skygram.streak.enabled", "skygram.forward.remember", "skygram.forward.hideNames",
        "skygram.forward.hideCaptions", "skygram.features.unifiedChats", "skygram.features.localPins", "skygram.features.localFolders",
        "skygram.features.voiceSequence", "skygram.features.pollPreview", "skygram.features.miniAuthors", "skygram.features.chatSnow", "skygram.features.roundSlider", "skygram.features.roundFlip", "skygram.features.timedSpeech",
        "skygram.features.businessPanel", "skygram.features.businessAttribution",
        "skygram.features.assistantStar", "skygram.features.autoFormat", "skygram.features.unlimitedStickers",
        "skygram.features.groupAccounts", "skygram.features.titlePortrait", "skygram.features.smartFolders", "skygram.features.notes", "skygram.features.wrapped"
    ]
    private static let styles: Set<String> = ["classic", "materialExpressive", "nothing", "iMessage", "telegramX"]
    private static let actions: Set<String> = ["reply", "select", "contextMenu", "quickReaction", "none"]
    private static let options: [String: Set<String>] = [
        "skygram.typingAnimation.style": ["rise", "fade", "pop", "slide", "tilt"],
        "skygram.designStyle.v1": styles, "skygram.visualStyle.v1": ["skygram", "material", "nothing", "classic", "iMessage"],
        "skygram.designMix.tabBar": styles.union(["inherit"]), "skygram.designMix.messages": styles.union(["inherit"]),
        "skygram.designMix.menu": styles.union(["inherit"]), "skygram.designMix.reactions": styles.union(["inherit"]),
        "skygram.designMix.navigation": styles.union(["inherit"]),
        "skygram.designMix.chatTitle": styles.union(["inherit"]), "skygram.designMix.composer": styles.union(["inherit"]),
        "skygram.designMix.music": styles.union(["inherit"]), "skygram.designMix.player": styles.union(["inherit"]),
        "skygram.designMix.chatList": styles.union(["inherit"]), "skygram.designMix.profile": styles.union(["inherit"]),
        "skygram.visualStyle.bubbleShape.v1": ["style", "rounded", "square"],
        "skygram.swipe.up": actions, "skygram.swipe.down": actions, "skygram.swipe.right": actions
    ]
    private static let ranges: [String: ClosedRange<Int>] = [
        "skygram.sendStyle": 0...4, "skygram.iconPack": 0...3,
        "skygram.detail.topLeft": 0...100, "skygram.detail.topRight": 0...100, "skygram.detail.bottomLeft": 0...100, "skygram.detail.bottomRight": 0...100, "skygram.detail.opacity": 0...100, "skygram.detail.gap": 0...100,
        "skygram.detail.panelSpeed": 0...100, "skygram.detail.panelBounce": 0...100,
        "skygram.detail.playerSpeed": 0...100, "skygram.detail.playerBounce": 0...100,
        "skygram.detail.typingSpeed": 0...100, "skygram.detail.typingTravel": 0...100,
        "skygram.composerRoundness": 0...100, "skygram.chatCardRoundness": 0...100,
        "skygram.tapSound.preset": 0...4, "skygram.glass.replacement": 0...2,
        "skygram.visualStyle.materialBrightness.v1": 0...100, "skygram.visualStyle.materialSaturation.v1": 0...100,
        "skygram.visualStyle.accent.v1": 0...7, "skygram.visualStyle.accent.v1.material": 0...7,
        "skygram.visualStyle.accent.v1.nothing": 0...2, "skygram.visualStyle.accent.v1.iMessage": 0...2,
        "skygram.visualStyle.accent.v1.skygram": 0...2, "skygram.visualStyle.accent.v1.classic": 0...2
    ]
    public static let reactionChoices = ["👍", "❤", "🔥", "🥰", "👏", "😁", "🤔", "🤯", "😢", "🎉", "🤩", "🙏", "👌", "😍", "🤣", "💯", "👎"]
    private static let reactionKey = "skygram.reactions.template"
    public static var reactionTemplate: [String] {
        get {
            let value = UserDefaults.standard.stringArray(forKey: reactionKey) ?? []
            return valid(value, key: reactionKey) ? value : []
        }
        set {
            guard valid(newValue, key: reactionKey) else { return }
            UserDefaults.standard.set(newValue, forKey: reactionKey)
        }
    }

    private static let widgetSizes = Set(SkygramWidgetsSettings.identifiers.map { "skygram.widgets.size." + $0 })
    private static let layoutKeys = widgetSizes.union(["skygram.widgets.order", reactionKey])
    private static let keys = flags.union(options.keys).union(ranges.keys).union(["skygram.swipe.order"]).union(layoutKeys)

    private static func valid(_ value: Any, key: String) -> Bool {
        if key == reactionKey, let emojis = value as? [String] {
            return emojis.count <= 6 && Set(emojis).count == emojis.count && emojis.allSatisfy(reactionChoices.contains)
        }
        if let options = options[key], let string = value as? String { return options.contains(string) }
        if key == "skygram.widgets.order", let order = value as? [String] {
            return order.count == SkygramWidgetsSettings.identifiers.count && Set(order) == Set(SkygramWidgetsSettings.identifiers)
        }
        if key == "skygram.swipe.order", let order = value as? [String] {
            return order.count == Set(order).count && Set(order).isSubset(of: actions)
        }
        guard let number = value as? NSNumber else { return false }
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return flags.contains(key) || transferOnly.contains(key) }
        if widgetSizes.contains(key), let size = value as? Int { return (0...2).contains(size) }
        guard let range = ranges[key], let integer = value as? Int else { return false }
        return range.contains(integer)
    }

    private static var themeKeys: Set<String> {
        let prefixes = ["skygram.design", "skygram.visualStyle.", "skygram.style.", "skygram.detail.", "skygram.glass.", "skygram.typingAnimation."]
        return Set(keys.filter { key in prefixes.contains(where: { key.hasPrefix($0) }) })
            .union(layoutKeys)
            .union(["skygram.sendStyle", "skygram.iconPack", "skygram.composerRoundness", "skygram.chatCardRoundness"])
    }

    public static func themeData() -> Data? {
        var values = snapshot().filter { themeKeys.contains($0.key) }
        values[reactionKey] = reactionTemplate
        values["skygram.widgets.order"] = SkygramWidgetsSettings.order
        for id in SkygramWidgetsSettings.identifiers { values["skygram.widgets.size." + id] = SkygramWidgetsSettings.size(id) }
        return try? JSONSerialization.data(withJSONObject: ["format": "Skygram/1", "values": values], options: [.sortedKeys])
    }

    private static func decodeTheme(_ data: Data) -> [String: Any]? {
        guard data.count <= 32768, let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root.count == 2, root["format"] as? String == "Skygram/1",
              let values = checked(root["values"]), Set(values.keys).isSubset(of: themeKeys) else { return nil }
        return values
    }

    public static func validTheme(_ data: Data) -> Bool { decodeTheme(data) != nil }

    public static func applyTheme(_ data: Data) {
        guard let values = decodeTheme(data), let previous = themeData() else { return }
        UserDefaults.standard.set(previous, forKey: "skygram.theme.previous")
        // Preserve the layout and reaction template when importing older themes.
        for key in themeKeys where !layoutKeys.contains(key) || values[key] != nil {
            UserDefaults.standard.set(values[key], forKey: key)
        }
        notify()
    }

    private static func checked(_ object: Any?) -> [String: Any]? {
        guard let values = object as? [String: Any], values.count <= keys.count,
              values.allSatisfy({ keys.contains($0.key) && valid($0.value, key: $0.key) }) else { return nil }
        return values
    }

    static func canTransfer(_ key: String, value: Any) -> Bool {
        if key == "skygram.schedule.v1" {
            guard let data = value as? Data, data.count <= 1024,
                  let schedule = try? JSONDecoder().decode(SkygramSchedule.self, from: data) else { return false }
            return schedule.valid
        }
        if Slot.allCases.contains(where: { $0.key == key }) { return checked(value) != nil }
        return valid(value, key: key)
    }

    private static func snapshot() -> [String: Any] {
        var result: [String: Any] = [reactionKey: reactionTemplate]
        for key in keys {
            if let value = UserDefaults.standard.object(forKey: key), valid(value, key: key) { result[key] = value }
        }
        return result
    }

    private static func restore(_ values: [String: Any]) {
        let defaults = UserDefaults.standard
        for key in keys {
            if let value = values[key] {
                if key == "skygram.tapSound.preset", value as? Int == 4, defaults.string(forKey: "skygram.tapSound.customFile") == nil {
                    defaults.set(1, forKey: key)
                } else {
                    defaults.set(value, forKey: key)
                }
            } else if !layoutKeys.contains(key) {
                defaults.removeObject(forKey: key)
            }
        }
        notify()
    }

    static func notify() {
        for name in [SkygramWidgetsSettings.didChange, SkygramSwipeSettings.didChange, SkygramGlassSettings.didChange,
                     SkygramLocalFolders.didChange, SkygramVisualStyle.didChange, DesignStyle.didChange, AyuGramSettings.didChange] {
            NotificationCenter.default.post(name: name, object: nil)
        }
    }

    public static func isSaved(_ slot: Slot) -> Bool {
        return checked(UserDefaults.standard.object(forKey: slot.key)) != nil
    }
    public static func save(_ slot: Slot) {
        guard enabled else { return }
        UserDefaults.standard.set(snapshot(), forKey: slot.key)
    }
    public static func reset(_ slot: Slot) {
        guard enabled else { return }
        UserDefaults.standard.removeObject(forKey: slot.key)
    }
    public static func apply(_ slot: Slot) {
        guard enabled else { return }
        let previous = snapshot()
        UserDefaults.standard.set(previous, forKey: undoKey)
        let saved = checked(UserDefaults.standard.object(forKey: slot.key))
        restore(saved ?? previous.merging(slot.initial) { _, preset in preset })
    }
    public static var canUndo: Bool { checked(UserDefaults.standard.object(forKey: undoKey)) != nil }
    public static func undo() {
        guard enabled, let values = checked(UserDefaults.standard.object(forKey: undoKey)) else { return }
        UserDefaults.standard.removeObject(forKey: undoKey)
        restore(values)
    }
}
