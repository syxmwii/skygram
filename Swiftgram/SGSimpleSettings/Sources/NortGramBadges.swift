import Foundation

/// A NortGram community label, independent of Telegram verification and permissions.
public enum NortGramBadges {
    public static let base = "https://nortgram-badges.skytutorial.workers.dev/v1/"
    public static let roles = ["owner", "admin", "developer", "support", "designer", "tester", "none"]
    private static var cache: [Int64: (String, Date)] = [:]
    private static var pending: [Int64: [() -> Void]] = [:]

    public static func label(_ role: String, ru: Bool) -> String {
        switch role {
        case "owner": return ru ? "Владелец" : "Owner"
        case "admin": return ru ? "Админ" : "Admin"
        case "developer": return ru ? "Разработчик" : "Developer"
        case "support": return ru ? "✓ Поддержка" : "✓ Support"
        case "designer": return ru ? "Дизайнер" : "Designer"
        case "tester": return ru ? "Тестировщик" : "Tester"
        default: return ru ? "Снять бейдж" : "Remove badge"
        }
    }

    public static func suffix(_ id: Int64, ru: Bool) -> String {
        guard Thread.isMainThread, SkygramChatFeature.nortBadges.enabled,
              let (role, expiry) = cache[id], expiry > Date(), role != "none" else { return "" }
        return " · NG " + label(role, ru: ru)
    }

    public static func record(_ role: String, id: Int64) {
        guard roles.contains(role) else { return }
        if cache.count > 512 { cache.removeAll() }
        cache[id] = (role, Date().addingTimeInterval(90))
    }

    public static func refresh(_ id: Int64, update: @escaping () -> Void) {
        guard Thread.isMainThread, id > 0, SkygramChatFeature.nortBadges.enabled,
              cache[id].map({ $0.1 <= Date() }) ?? true,
              let url = URL(string: base + "badges/" + String(id)) else { return }
        if pending[id] != nil {
            if (pending[id]?.count ?? 0) < 4 { pending[id]?.append(update) }
            return
        }
        pending[id] = [update]
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.setValue("NortGram/1.0", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let role = data.flatMap { try? JSONDecoder().decode([String:String].self, from: $0) }?["role"]
            DispatchQueue.main.async {
                let updates = pending.removeValue(forKey: id) ?? []
                guard cache[id].map({ $0.1 <= Date() }) ?? true else { return }
                if (response as? HTTPURLResponse)?.statusCode == 200, let role, roles.contains(role) {
                    record(role, id: id)
                } else {
                    cache[id] = ("none", Date().addingTimeInterval(20))
                }
                updates.forEach { $0() }
            }
        }.resume()
    }
}
