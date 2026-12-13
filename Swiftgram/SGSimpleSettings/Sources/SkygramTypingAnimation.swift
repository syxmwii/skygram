import Foundation

public enum SkygramTypingAnimation {
    public enum Style: String, CaseIterable {
        case rise, fade, pop, slide, tilt
        public func title(_ ru: Bool) -> String {
            switch self {
            case .rise: return ru ? "Подъём" : "Rise"
            case .fade: return ru ? "Проявление" : "Fade"
            case .pop: return ru ? "Масштаб" : "Pop"
            case .slide: return ru ? "Сдвиг" : "Slide"
            case .tilt: return ru ? "Наклон" : "Tilt"
            }
        }
    }
    public static var style: Style {
        get { UserDefaults.standard.string(forKey: "skygram.typingAnimation.style").flatMap(Style.init(rawValue:)) ?? .rise }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "skygram.typingAnimation.style") }
    }

    private static let key = "skygram.typingAnimation.enabled"
    public static var enabled: Bool {
        get { return (UserDefaults.standard.object(forKey: key) as? Bool) ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}
