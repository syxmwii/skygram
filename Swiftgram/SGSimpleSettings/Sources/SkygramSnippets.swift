import Foundation

public enum SkygramSnippets {
    public static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "skygram.snippets.enabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "skygram.snippets.enabled") }
    }

    public static var suggestionsEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "skygram.snippets.suggestions") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "skygram.snippets.suggestions") }
    }

    public static func suggestions(prefix: String, account: Int64, peer: Int64) -> [(String, String)] {
        guard enabled, suggestionsEnabled, prefix.count <= 32 else { return [] }
        let query = "/" + prefix.lowercased()
        var values = all
        if let quick = quickReply(account: account, peer: peer) { values["/quick"] = quick }
        return values.keys.filter { $0.hasPrefix(query) }.sorted { lhs, rhs in
            if lhs == rhs { return false }
            if lhs == query || rhs == query { return lhs == query }
            if lhs == "/quick" || rhs == "/quick" { return lhs == "/quick" }
            return lhs < rhs
        }.prefix(12).compactMap { name in
            guard let text = values[name] else { return nil }
            let preview = text.prefix(60).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            return (name, preview)
        }
    }

    private static let key = "skygram.snippets.v1"

    public static var all: [String: String] {
        return UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
    }

    public static func normalizedCommand(_ value: String) -> String? {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789_")
        guard !name.isEmpty, name.count <= 32, name.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return "/" + name
    }

    @discardableResult public static func set(command: String, text: String) -> Bool {
        guard let command = normalizedCommand(command), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= 4096 else { return false }
        var values = all
        values[command] = text
        UserDefaults.standard.set(values, forKey: key)
        return true
    }

    public static func remove(command: String) {
        var values = all
        values.removeValue(forKey: command)
        UserDefaults.standard.set(values, forKey: key)
    }

    public static func expansion(for text: String) -> String? {
        guard enabled, text == text.trimmingCharacters(in: .whitespacesAndNewlines), let command = normalizedCommand(text), text.lowercased() == command else { return nil }
        return all[command]
    }

    private static func quickKey(account: Int64, peer: Int64) -> String {
        return "skygram.quickReply.v1.\(account).\(peer)"
    }

    public static func quickReply(account: Int64, peer: Int64) -> String? {
        return UserDefaults.standard.string(forKey: quickKey(account: account, peer: peer))
    }

    public static func setQuickReply(_ text: String, account: Int64, peer: Int64) {
        let key = quickKey(account: account, peer: peer)
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else if text.count <= 4096 {
            UserDefaults.standard.set(text, forKey: key)
        }
    }

    public static func expansion(for text: String, account: Int64, peer: Int64) -> String? {
        guard enabled else { return nil }
        if text.lowercased() == "/quick", let value = quickReply(account: account, peer: peer) { return value }
        return expansion(for: text)
    }
}
