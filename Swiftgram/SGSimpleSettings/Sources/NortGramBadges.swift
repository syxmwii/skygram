import Foundation

/// A NortGram community label, independent of Telegram verification and permissions.
public enum NortGramBadges {
    public static let base = "https://nortgram-badges.skytutorial.workers.dev/v1/"
    public static let roles = ["owner", "admin", "developer", "support", "designer", "tester", "early", "premium", "member", "none"]
    private struct Details: Codable {
        let grants: [String: Double]
        let emoji: String?
        let expires: Double?
        init(grants: [String: Double]) {
            self.grants = grants
            self.emoji = nil
            self.expires = nil
        }
        var active: [String] {
            let now = Date().timeIntervalSince1970 * 1000
            return NortGramBadges.roles.filter { role in role != "none" && grants[role].map { $0 == 0 || $0 > now } == true }
        }
    }
    private static var cache: [Int64: (Details, Date)] = [:]
    private static var lastSuccess: [Int64: Date] = [:]
    private static let symbols = ["owner":"👑", "admin":"🛡", "developer":"🛠", "support":"🟢", "designer":"🎨", "tester":"🧪", "early":"🌱", "premium":"💎", "member":"🔹"]
    private static var pending: [Int64: [() -> Void]] = [:]

    public static func label(_ role: String, ru: Bool) -> String {
        switch role {
        case "member": return ru ? "Пользователь NortGram" : "NortGram user"
        case "premium": return "💎 NortGram Premium"
        case "early": return ru ? "🌱 Ранний пользователь" : "🌱 Early adopter"
        case "owner": return ru ? "👑 Владелец" : "👑 Owner"
        case "admin": return ru ? "🛡 Админ" : "🛡 Admin"
        case "developer": return ru ? "🛠 Разработчик" : "🛠 Developer"
        case "support": return ru ? "🟢 Поддержка" : "🟢 Support"
        case "designer": return ru ? "🎨 Дизайнер" : "🎨 Designer"
        case "tester": return ru ? "🧪 Тестировщик" : "🧪 Tester"
        default: return ru ? "Снять все бейджи" : "Remove all badges"
        }
    }

    private static func active(_ id: Int64) -> [String] {
        guard SkygramChatFeature.nortBadges.enabled else { return [] }
        guard let last = lastSuccess[id], Date().timeIntervalSince(last) < 3600 else { return [] }
        return cache[id]?.0.active ?? []
    }

    public static func emoji(_ id: Int64) -> Int64? {
        guard active(id).contains("premium"), let details = cache[id]?.0,
              let value = details.emoji, let file = Int64(value), file > 0 else { return nil }
        if let expires = details.expires, expires > 0, expires <= Date().timeIntervalSince1970 * 1000 { return nil }
        return file
    }

    public static func invalidate(_ id: Int64) {
        cache.removeValue(forKey: id)
        lastSuccess.removeValue(forKey: id)
    }

    /// Active server roles in priority order. UI surfaces can render the
    /// same role with a vector asset instead of a text emoji.
    public static func activeRoles(_ id: Int64) -> [String] {
        return active(id)
    }

    public static func assetName(for role: String) -> String {
        let suffix = role.prefix(1).uppercased() + role.dropFirst()
        return "NortGramBadge" + suffix
    }

    public static func icons(_ id: Int64) -> String {
        let icons = active(id).prefix(3).compactMap { symbols[$0] }.joined()
        return icons.isEmpty ? "" : " " + icons
    }

    public static func suffix(_ id: Int64, ru: Bool) -> String {
        let values = active(id)
        guard let role = values.first else { return "" }
        let extra = values.dropFirst().prefix(2).compactMap { symbols[$0] }.joined()
        return (role == "member" || role == "premium" ? " · " : " · NG ") + label(role, ru: ru) + extra
    }

    public static func record(_ grants: [String: Double], id: Int64) {
        if cache.count > 512 { cache.removeAll(); lastSuccess.removeAll() }
        lastSuccess[id] = Date()
        cache[id] = (Details(grants: grants), Date().addingTimeInterval(90))
    }

    public static func refresh(_ id: Int64, update: @escaping () -> Void) {
        guard Thread.isMainThread, id > 0, SkygramChatFeature.nortBadges.enabled,
              cache[id].map({ $0.1 <= Date() }) ?? true,
              let url = URL(string: base + "badges/" + String(id) + "?details=1") else { return }
        if pending[id] != nil {
            if (pending[id]?.count ?? 0) < 4 { pending[id]?.append(update) }
            return
        }
        pending[id] = [update]
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.setValue("NortGram/1.0", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let details = data.flatMap { try? JSONDecoder().decode(Details.self, from: $0) }
            DispatchQueue.main.async {
                let updates = pending.removeValue(forKey: id) ?? []
                guard cache[id].map({ $0.1 <= Date() }) ?? true else { return }
                if (response as? HTTPURLResponse)?.statusCode == 200, let details {
                    if cache.count > 512 { cache.removeAll(); lastSuccess.removeAll() }
                    lastSuccess[id] = Date()
                    cache[id] = (details, Date().addingTimeInterval(90))
                } else {
                    let stale = cache[id]?.0
                    cache[id] = (stale ?? Details(grants: [:]), Date().addingTimeInterval(20))
                }
                updates.forEach { $0() }
            }
        }.resume()
    }
}
