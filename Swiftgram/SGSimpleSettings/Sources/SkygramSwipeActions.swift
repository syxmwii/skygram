import Foundation

/// What a swipe on a message does. The order defines the slots: up, right, down.
public enum SkygramSwipeAction: String, CaseIterable {
    case reply
    case forward, copyOrSave
    case select
    case contextMenu
    case quickReaction
    case none

    public var symbol: String {
        switch self {
        case .reply: return "arrowshape.turn.up.left.fill"
        case .forward: return "arrowshape.turn.up.right.fill"
        case .copyOrSave: return "doc.on.doc.fill"
        case .select: return "checkmark.circle.fill"
        case .contextMenu: return "ellipsis"
        case .quickReaction: return "heart.fill"
        case .none: return "minus"
        }
    }

    public static func title(_ action: SkygramSwipeAction, russian: Bool) -> String {
        switch action {
        case .reply:
            return russian ? "Ответить" : "Reply"
        case .forward: return russian ? "Переслать" : "Forward"
        case .copyOrSave: return russian ? "Копировать или сохранить" : "Copy or save"
        case .select:
            return russian ? "Выбрать" : "Select"
        case .contextMenu:
            return russian ? "Меню сообщения" : "Message menu"
        case .quickReaction:
            return russian ? "Быстрая реакция ❤" : "Quick reaction ❤"
        case .none:
            return russian ? "Нет" : "None"
        }
    }
}

public enum SkygramSwipeSettings {
    public static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "skygram.swipes.enabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "skygram.swipes.enabled"); post() }
    }

    // A small dead band prevents flicker as the finger rests on a boundary.
    public static func slot(verticalOffset: Double, previous: Int) -> Int {
        if verticalOffset < -36 || (previous == -1 && verticalOffset < -28) { return -1 }
        if verticalOffset > 36 || (previous == 1 && verticalOffset > 28) { return 1 }
        return 0
    }

    public static func action(verticalOffset: Double) -> SkygramSwipeAction {
        guard enabled else { return .reply }
        let position = slot(verticalOffset: verticalOffset, previous: 0)
        if position < 0 { return up }
        if position > 0 { return down }
        return right
    }

    public static let didChange = Notification.Name("Skygram.SwipeSettings.didChange")

    private static let upKey = "skygram.swipe.up"
    private static let rightKey = "skygram.swipe.right"
    private static let downKey = "skygram.swipe.down"
    private static let orderKey = "skygram.swipe.order"

    public static var up: SkygramSwipeAction {
        get { SkygramSwipeAction(rawValue: UserDefaults.standard.string(forKey: upKey) ?? "") ?? .forward }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: upKey); post() }
    }

    public static var right: SkygramSwipeAction {
        get { SkygramSwipeAction(rawValue: UserDefaults.standard.string(forKey: rightKey) ?? "") ?? .reply }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: rightKey); post() }
    }

    public static var down: SkygramSwipeAction {
        get { SkygramSwipeAction(rawValue: UserDefaults.standard.string(forKey: downKey) ?? "") ?? .copyOrSave }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: downKey); post() }
    }

    /// The order the actions are listed in the picker; the user reorders this list.
    public static var order: [SkygramSwipeAction] {
        get {
            let raw = UserDefaults.standard.stringArray(forKey: orderKey) ?? []
            var result = raw.compactMap { SkygramSwipeAction(rawValue: $0) }
            for action in SkygramSwipeAction.allCases where !result.contains(action) {
                result.append(action)
            }
            return result
        }
        set {
            UserDefaults.standard.set(newValue.map { $0.rawValue }, forKey: orderKey)
            post()
        }
    }

    private static func post() {
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}
