import Foundation
#if canImport(UserNotifications)
import UserNotifications
#endif

/// A NortGram community label, independent of Telegram verification and permissions.
public enum NortGramBadges {
    public static let base = "https://nortgram-badges.skytutorial.workers.dev/v1/"
    /// Public read-through on V.Music. Administration and marketplace calls
    /// continue to use `base`, while profile surfaces use this server cache.
    public static let badgeBase = "https://vmusic.space:8444/"
    public static let roles = ["owner", "admin", "developer", "support", "designer", "tester", "early", "supporter", "premium", "member", "none"]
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
    private static let symbols = ["owner":"👑", "admin":"🛡", "developer":"🛠", "support":"🟢", "designer":"🎨", "tester":"🧪", "early":"🌱", "supporter":"💗", "premium":"💎", "member":"🔹"]
    private static var members: [Int64: Date] = [:]
    private static var pending: [Int64: [() -> Void]] = [:]
    private static var activeAccount: Int64?
    private static let notificationSnapshotKey = "nortgram.badges.notificationSnapshots"
    private static var notificationSnapshots: [String: [String]] = {
        guard let value = UserDefaults.standard.dictionary(forKey: notificationSnapshotKey) else { return [:] }
        var result: [String: [String]] = [:]
        for (key, value) in value {
            if let roles = value as? [String] { result[key] = roles }
        }
        return result
    }()

    public static func label(_ role: String, ru: Bool) -> String {
        switch role {
        case "member": return ru ? "Пользователь NortGram" : "NortGram user"
        case "premium": return "💎 NortGram Premium"
        case "early": return ru ? "🌱 Ранний пользователь" : "🌱 Early adopter"
        case "owner": return ru ? "👑 Владелец" : "👑 Owner"
        case "admin": return ru ? "🛡 Админ" : "🛡 Admin"
        case "developer": return ru ? "🛠 Разработчик" : "🛠 Developer"
        case "supporter": return ru ? "💗 Саппортер" : "💗 Supporter"
        case "support": return ru ? "🟢 Поддержка" : "🟢 Support"
        case "designer": return ru ? "🎨 Дизайнер" : "🎨 Designer"
        case "tester": return ru ? "🧪 Тестировщик" : "🧪 Tester"
        default: return ru ? "Снять все бейджи" : "Remove all badges"
        }
    }

    private static func active(_ id: Int64) -> [String] {
        guard SkygramChatFeature.nortBadges.enabled else { return [] }
        var values: [String] = []
        if let last = lastSuccess[id], Date().timeIntervalSince(last) < 3600 {
            values = cache[id]?.0.active ?? []
        }
        if let expiry = members[id], expiry > Date(), !values.contains("member") { values.append("member") }
        return values
    }

    public static func emoji(_ id: Int64) -> Int64? {
        guard active(id).contains("premium"), let details = cache[id]?.0,
              let value = details.emoji, let file = Int64(value), file > 0 else { return nil }
        if let expires = details.expires, expires > 0, expires <= Date().timeIntervalSince1970 * 1000 { return nil }
        return file
    }

    public static func invalidate(_ id: Int64) {
        members.removeValue(forKey: id)
        cache.removeValue(forKey: id)
        lastSuccess.removeValue(forKey: id)
    }

    /// The primary account is set by SharedAccountContext. Only this account
    /// can produce a local badge-change notification.
    public static func setActiveAccount(_ id: Int64?) {
        activeAccount = id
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

    public static func profileKind(_ id: Int64, ownProfile: Bool = false) -> String? {
        if let role = activeRoles(id).first { return "ng." + role }
        // The local marker on one's own profile never requires a public lookup.
        return ownProfile && id > 0 ? "ng.member" : nil
    }

    public static func explanation(_ kind: String, ru: Bool) -> String? {
        guard kind.hasPrefix("ng.") else { return nil }
        let role = String(kind.dropFirst(3))
        let reason: String
        switch role {
        case "owner": reason = ru ? "Основатель проекта NortGram." : "Founded the NortGram project."
        case "admin": reason = ru ? "Управляет сообществом NortGram." : "Manages the NortGram community."
        case "developer": reason = ru ? "Участвует в разработке клиента." : "Contributes to app development."
        case "designer": reason = ru ? "Создаёт интерфейс и графику приложения." : "Designs the interface and artwork."
        case "support": reason = ru ? "Помогает пользователям NortGram." : "Helps NortGram users."
        case "supporter": reason = ru ? "Поддержал развитие NortGram." : "Supported the development of NortGram."
        case "tester": reason = ru ? "Проверяет новые версии и сообщает об ошибках." : "Tests new releases and reports bugs."
        case "early": reason = ru ? "Один из первых участников проекта." : "An early participant in the project."
        case "premium": reason = ru ? "Отметка NortGram Premium. Не подтверждает Telegram Premium." : "NortGram Premium label. Does not verify Telegram Premium."
        case "member": reason = ru ? "Использует клиент NortGram." : "Uses the NortGram client."
        default: return nil
        }
        return "**" + label(role, ru: ru) + "**\n" + reason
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

    private static func persistNotificationSnapshots() {
        UserDefaults.standard.set(notificationSnapshots, forKey: notificationSnapshotKey)
    }

    private static func notifyBadgeChange(id: Int64, roles: [String]) {
        guard id == activeAccount else { return }
        let current = roles.filter { $0 != "member" && $0 != "none" }.sorted()
        let key = String(id)
        let previous = notificationSnapshots[key]
        notificationSnapshots[key] = current
        persistNotificationSnapshots()
        // The first successful read establishes a baseline and does not create
        // a welcome notification. Subsequent server changes do.
        guard let previous, previous != current else { return }
        let added = current.filter { !previous.contains($0) }
        let removed = previous.filter { !current.contains($0) }
        let ru: Bool
        if #available(iOS 16.0, macOS 13.0, watchOS 9.0, tvOS 16.0, *) {
            ru = Locale.current.language.languageCode?.identifier == "ru"
        } else {
            ru = Locale.current.languageCode == "ru"
        }
        let body: String
        if !added.isEmpty {
            let names = added.prefix(3).map { label($0, ru: ru) }.joined(separator: ", ")
            body = ru ? "Вам выдан бейдж «\(names)»" : "You received the badge “\(names)”"
        } else if !removed.isEmpty {
            let names = removed.prefix(3).map { label($0, ru: ru) }.joined(separator: ", ")
            body = ru ? "Бейдж снят: «\(names)»" : "Badge removed: “\(names)”"
        } else {
            return
        }
#if canImport(UserNotifications)
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = "NortGram"
            content.body = body
            content.sound = .default
            content.categoryIdentifier = "nortgram.badge"
            content.threadIdentifier = "nortgram.badges"
            content.userInfo = [
                "nortgramBadge": true,
                "url": "nortgram://supporter"
            ]
            let request = UNNotificationRequest(
                identifier: "nortgram.badge.\(id).\(UUID().uuidString)",
                content: content,
                trigger: nil
            )
            center.add(request)
        }
#endif
    }

    public static func refresh(_ id: Int64, update: @escaping () -> Void) {
        guard Thread.isMainThread, id > 0, SkygramChatFeature.nortBadges.enabled,
              cache[id].map({ $0.1 <= Date() }) ?? true,
              let url = URL(string: badgeBase + "badges/" + String(id) + "?details=1") else { return }
        if pending[id] != nil {
            if (pending[id]?.count ?? 0) < 4 { pending[id]?.append(update) }
            return
        }
        pending[id] = [update]
        if let memberURL = URL(string: "https://vmusic.space:8444/member?id=" + String(id)) {
            let lookup = URLRequest(url: memberURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
            URLSession.shared.dataTask(with: lookup) { data, response, _ in
                guard (response as? HTTPURLResponse)?.statusCode == 200, let data,
                      let result = try? JSONDecoder().decode([String: Bool].self, from: data),
                      let present = result["member"] else { return }
                DispatchQueue.main.async {
                    if members.count > 1024 { members = members.filter { $0.value > Date() } }
                    let before = active(id)
                    members[id] = present ? Date().addingTimeInterval(180) : nil
                    if before != active(id) { update() }
                }
            }.resume()
        }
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
                    notifyBadgeChange(id: id, roles: details.active)
                } else {
                    let stale = cache[id]?.0
                    cache[id] = (stale ?? Details(grants: [:]), Date().addingTimeInterval(20))
                }
                updates.forEach { $0() }
            }
        }.resume()
    }
}
