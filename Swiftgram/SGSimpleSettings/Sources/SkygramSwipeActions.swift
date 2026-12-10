import Foundation

/// What a swipe on a message does. The order defines the slots: up, right, down.
public enum SkygramSwipeAction: String, CaseIterable {
    case reply
    case select
    case contextMenu
    case quickReaction
    case none

    public static func title(_ action: SkygramSwipeAction, russian: Bool) -> String {
        switch action {
        case .reply:
            return russian ? "Ответить" : "Reply"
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
    public static let didChange = Notification.Name("Skygram.SwipeSettings.didChange")

    private static let upKey = "skygram.swipe.up"
    private static let rightKey = "skygram.swipe.right"
    private static let downKey = "skygram.swipe.down"

    public static var up: SkygramSwipeAction {
        get { SkygramSwipeAction(rawValue: UserDefaults.standard.string(forKey: upKey) ?? "") ?? .select }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: upKey); post() }
    }

    public static var right: SkygramSwipeAction {
        get { SkygramSwipeAction(rawValue: UserDefaults.standard.string(forKey: rightKey) ?? "") ?? .reply }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: rightKey); post() }
    }

    public static var down: SkygramSwipeAction {
        get { SkygramSwipeAction(rawValue: UserDefaults.standard.string(forKey: downKey) ?? "") ?? .contextMenu }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: downKey); post() }
    }

    private static func post() {
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}
