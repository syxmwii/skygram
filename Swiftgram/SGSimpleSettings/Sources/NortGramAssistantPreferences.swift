import Foundation

public enum NortGramAssistantPreferences {
    public static let rowChanged = Notification.Name("nortgram.assistant.rowChanged")
    public static let thresholds = [8, 16, 32, 64]
    private static let defaults = UserDefaults.standard

    private static func update(_ value: Any, _ key: String) {
        defaults.set(value, forKey: "nortgram.assistant." + key)
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    }

    public static var showTab: Bool {
        get { defaults.bool(forKey: "nortgram.assistant.tab") }
        set {
            update(newValue, "tab")
            AyuGramTabBarLayout.notifyChanged()
        }
    }

    public static var showRow: Bool {
        get { defaults.bool(forKey: "nortgram.assistant.row") }
        set {
            update(newValue, "row")
            NotificationCenter.default.post(name: rowChanged, object: nil)
        }
    }

    public static var webSearch: Bool {
        get { defaults.object(forKey: "nortgram.assistant.web") as? Bool ?? true }
        set { update(newValue, "web") }
    }

    // Default to a preview. Automatic disclosure to the search provider is opt-in.
    public static var automaticWebSearch: Bool {
        get { defaults.bool(forKey: "nortgram.assistant.autoWeb") }
        set { update(newValue, "autoWeb") }
    }

    public static var gigaRecognition: Bool {
        get { defaults.bool(forKey: "nortgram.assistant.gigaRecognition") }
        set { update(newValue, "gigaRecognition") }
    }

    public static var showSearch: Bool {
        get { defaults.object(forKey: "nortgram.assistant.search") as? Bool ?? true }
        set { update(newValue, "search") }
    }

    public static var threshold: Int {
        get {
            let value = defaults.integer(forKey: "nortgram.assistant.threshold")
            return thresholds.contains(value) ? value : 16
        }
        set { if thresholds.contains(newValue) { update(newValue, "threshold") } }
    }

    public static func searchDraft(_ query: String) -> String? {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard showSearch, !text.isEmpty, text.utf16.count <= 4096 else { return nil }
        if let prefix = text.range(of: #"^(?:ai|ии)(?:[\s:]+|$)"#, options: [.regularExpression, .caseInsensitive]) {
            return String(text[prefix.upperBound...])
        }
        guard text.count >= threshold, text.contains(where: { $0.isLetter }),
              text.range(of: #"^(?:[@#/]|\w+://|(?:www\.|t\.me/))|^[^\s]+@[^\s]+$"#, options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        return text
    }

    public static func contextualTools(account: Int64) -> Bool {
        defaults.object(forKey: "nortgram.assistant.tools.\(account)") as? Bool ?? true
    }

    public static func setContextualTools(_ value: Bool, account: Int64) {
        update(value, "tools.\(account)")
    }
}
