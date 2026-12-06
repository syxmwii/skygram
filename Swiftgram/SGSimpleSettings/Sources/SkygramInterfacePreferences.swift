import Foundation

public enum SkygramInterfacePreferences {
    private static let classicTabHighlightKey = "skygram.interface.classicTabHighlight"

    public static var classicTabHighlight: Bool {
        get { return (UserDefaults.standard.object(forKey: classicTabHighlightKey) as? Bool) ?? true }
        set { UserDefaults.standard.set(newValue, forKey: classicTabHighlightKey) }
    }
}
