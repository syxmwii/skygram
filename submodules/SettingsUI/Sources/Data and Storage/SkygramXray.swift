import Foundation
import UIKit
import Security
import LibXray
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import Display
import PresentationDataUtils
import PromptUI
import SGSimpleSettings

// Only Telegram's proxy-aware connections use this listener. No system VPN profile is installed.
public enum SkygramXray {
    private struct Subscription: Codable {
        let url: URL
        let updated: Date
        let nodes: [Data]
        let usage: String?
        let title: String?
        let client: String?
    }
    private struct Route: Codable {
        let server: ProxyServerSettings
        let node: Data
        let previous: ProxyServerSettings?
        let enabled: Bool
    }
    private static let queue = DispatchQueue(label: "Skygram.LibXray", qos: .userInitiated)
    private static var running: ProxyServerSettings?
    private static var observer: Disposable?
    private static var current = ProxySettings.defaultSettings
    private static var startupFailed = false
    private static var loading = false
    private static var task: URLSessionDataTask?

    private static func key(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Skygram.Xray", kSecAttrAccount as String: name]
    }
    private static func read<T: Decodable>(_ name: String) -> T? {
        var query = key(name)
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let bytes = item as? Data else { return nil }
        return try? JSONDecoder().decode(T.self, from: bytes)
    }
    private static func store<T: Encodable>(_ value: T, _ name: String) -> Bool {
        guard let data = try? JSONEncoder().encode(value) else { return false }
        var query = key(name)
        let result = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if result == errSecSuccess { return true }
        guard result == errSecItemNotFound else { return false }
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }
    private static func invoke(_ method: String, _ payload: [String: Any] = [:]) -> [String: Any]? {
        let input: [String: Any] = ["apiVersion": 3, "method": method, "payload": payload]
        guard let data = try? JSONSerialization.data(withJSONObject: input) else { return nil }
        var bytes = String(decoding: data, as: UTF8.self).utf8CString
        return bytes.withUnsafeMutableBufferPointer { buffer -> [String: Any]? in
            guard let result = CGoInvoke(buffer.baseAddress) else { return nil }
            defer { CGoFree(result) }
            guard let response = try? JSONSerialization.jsonObject(with: Data(String(cString: result).utf8)) as? [String: Any],
                  response["success"] as? Bool == true else { return nil }
            return response["data"] as? [String: Any] ?? [:]
        }
    }

    private static func start(_ route: Route) -> Bool {
        guard case let .socks5(username?, password?) = route.server.connection,
              let node = try? JSONSerialization.jsonObject(with: route.node) as? [String: Any] else { return false }
        let inbound: [String: Any] = ["listen": "127.0.0.1", "port": route.server.port, "protocol": "socks",
            "settings": ["auth": "password", "accounts": [["user": username, "pass": password]], "udp": false] as [String: Any]]
        let config: [String: Any] = ["inbounds": [inbound], "outbounds": [node], "log": ["loglevel": "none"]]
        guard let json = try? JSONSerialization.data(withJSONObject: config) else { return false }
        if running != nil { _ = invoke("stopXray"); running = nil }
        guard invoke("runXray", ["xrayJson": String(decoding: json, as: UTF8.self)]) != nil else { return false }
        running = route.server
        return true
    }

    static func owns(_ server: ProxyServerSettings?) -> Bool {
        guard let server, server.host == "127.0.0.1", case let .socks5(user?, _) = server.connection else { return false }
        return user.hasPrefix("skygram-xray-")
    }

    public static func observe(context: AccountContext) {
        guard observer == nil else { return }
        observer = (context.sharedContext.accountManager.sharedData(keys: [SharedDataKeys.proxySettings])
        |> deliverOnMainQueue).start(next: { view in
            let settings = view.entries[SharedDataKeys.proxySettings]?.get(ProxySettings.self) ?? .defaultSettings
            current = settings
            let server = settings.effectiveActiveServer
            queue.async {
                if running == server { return }
                if let route: Route = read("route"), route.server == server {
                    let success = start(route)
                    DispatchQueue.main.async { startupFailed = !success }
                } else if running != nil {
                    _ = invoke("stopXray")
                    running = nil
                }
            }
        })
    }

    private static func disconnect(_ context: AccountContext) {
        let route: Route? = read("route")
        _ = updateProxySettingsInteractively(accountManager: context.sharedContext.accountManager, { settings in
            guard owns(settings.activeServer) else { return settings }
            var result = settings
            result.activeServer = route?.previous.flatMap { settings.servers.contains($0) ? $0 : nil }
            result.enabled = result.activeServer != nil && route?.enabled == true
            return result
        }).startStandalone()
    }

    private static func connect(_ node: Data, context: AccountContext, completion: @escaping (Bool) -> Void) {
        guard !loading else { return }
        loading = true
        let previous = current
        queue.async {
            let old: Route? = read("route")
            guard let ports = invoke("getFreePorts", ["count": 1])?["ports"] as? [Int], let port = ports.first, (1...65535).contains(port) else {
                DispatchQueue.main.async { loading = false; completion(false) }
                return
            }
            let server = ProxyServerSettings(host: "127.0.0.1", port: Int32(port), connection: .socks5(username: "skygram-xray-" + UUID().uuidString, password: UUID().uuidString))
            let replace = owns(previous.activeServer)
            let route = Route(server: server, node: node, previous: replace ? old?.previous : previous.activeServer, enabled: replace ? (old?.enabled ?? false) : previous.enabled)
            guard start(route), store(route, "route") else {
                if running == server { _ = invoke("stopXray"); running = nil }
                if let old, old.server == previous.effectiveActiveServer { _ = start(old) }
                DispatchQueue.main.async { loading = false; completion(false) }
                return
            }
            DispatchQueue.main.async {
                startupFailed = false
                SkygramAutoProxySettings.enabled = false
                _ = (updateProxySettingsInteractively(accountManager: context.sharedContext.accountManager, { settings in
                    guard settings == previous else { return settings }
                    var result = settings
                    result.activeServer = server
                    result.enabled = true
                    return result
                }) |> deliverOnMainQueue).startStandalone(next: { changed in
                    loading = false
                    if !changed {
                        queue.async {
                            if running == server { _ = invoke("stopXray"); running = nil }
                            if let old { _ = store(old, "route") }
                        }
                    }
                    completion(changed)
                })
            }
        }
    }

    private static func refresh(_ url: URL, client: String, ru: Bool, completion: @escaping (String?) -> Void) {
        guard task == nil else { completion(ru ? "Обновление уже идёт." : "Already refreshing."); return }
        guard url.scheme?.lowercased() == "https", url.host != nil, url.user == nil, url.password == nil else {
            completion(ru ? "Нужна HTTPS-ссылка на подписку." : "Enter an HTTPS subscription URL.")
            return
        }
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForResource = 35
        let session = URLSession(configuration: config)
        var request = URLRequest(url: url)
        request.setValue(client + "/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("text/plain, application/json, */*", forHTTPHeaderField: "Accept")
        task = session.dataTask(with: request) { data, response, error in
            session.finishTasksAndInvalidate()
            queue.async {
                func finish(_ message: String?) {
                    DispatchQueue.main.async { task = nil; completion(message) }
                }
                guard error == nil, let http = response as? HTTPURLResponse, http.url?.scheme == "https" else {
                    finish(ru ? "Ошибка сети. Проверьте соединение и HTTPS-ссылку." : "Network error. Check connectivity and HTTPS URL.")
                    return
                }
                guard (200...299).contains(http.statusCode) else {
                    finish((ru ? "Сервер подписки вернул HTTP " : "Subscription server returned HTTP ") + String(http.statusCode))
                    return
                }
                guard let data, !data.isEmpty, data.count <= 2097152, let text = String(data: data, encoding: .utf8) else {
                    finish(ru ? "Нужен непустой текст UTF-8 до 2 МБ." : "Expected UTF-8 text up to 2 MB.")
                    return
                }
                let decoded = invoke("decodeSubscriptionText", ["text": text])?["text"] as? String ?? text
                var sources = [decoded]
                if let configs = try? JSONSerialization.jsonObject(with: Data(decoded.utf8)) as? [[String: Any]] {
                    guard configs.count <= 500 else {
                        finish(ru ? "В подписке больше 500 конфигураций." : "Subscription contains more than 500 configurations.")
                        return
                    }
                    sources = configs.compactMap {
                        guard let bytes = try? JSONSerialization.data(withJSONObject: $0) else { return nil }
                        return String(data: bytes, encoding: .utf8)
                    }
                }
                let allowed = ["vless", "vmess", "trojan", "shadowsocks", "hysteria", "hysteria2", "socks"]
                var valid: [Data] = []
                for source in sources {
                    let nodes: [[String: Any]]
                    if let object = try? JSONSerialization.jsonObject(with: Data(source.utf8)) as? [String: Any] {
                        nodes = object["outbounds"] as? [[String: Any]] ?? [object]
                    } else {
                        nodes = invoke("convertShareLinksToXrayJson", ["text": source])?["outbounds"] as? [[String: Any]] ?? []
                    }
                    for node in nodes {
                        guard let kind = node["protocol"] as? String, allowed.contains(kind),
                              let bytes = try? JSONSerialization.data(withJSONObject: node, options: [.sortedKeys]) else { continue }
                        valid.append(bytes)
                    }
                    if valid.count > 500 { break }
                }
                guard !valid.isEmpty, valid.count <= 500 else {
                    finish(ru ? "Нет поддерживаемых серверов или их больше 500. Попробуйте другой формат подписки." : "Expected 1–500 supported servers. Try another subscription format.")
                    return
                }
                let usage = http.value(forHTTPHeaderField: "subscription-userinfo").map { String($0.prefix(180)) }
                var title = http.value(forHTTPHeaderField: "profile-title")
                if let value = title, value.lowercased().hasPrefix("base64:"), let bytes = Data(base64Encoded: String(value.dropFirst(7))) {
                    title = String(data: bytes, encoding: .utf8)
                }
                let sub = Subscription(url: url, updated: Date(), nodes: valid, usage: usage, title: title.map { String($0.prefix(60)) }, client: client)
                finish(store(sub, "subscription") ? nil : (ru ? "Не удалось сохранить в связке ключей." : "Keychain write failed."))
            }
        }
        task?.resume()
    }

    private static func subscriptionURL(_ input: String) -> URL? {
        var raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["happ://add/", "happ://import/", "incy://add/", "incy://import/"] where raw.lowercased().hasPrefix(prefix) {
            raw = String(raw.dropFirst(prefix.count))
            if !raw.lowercased().hasPrefix("https://") { raw = raw.removingPercentEncoding ?? raw }
            break
        }
        guard let url = URL(string: raw), url.scheme?.lowercased() == "https", url.host != nil,
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    static func show(context: AccountContext, page: Int = 0, present: @escaping (ViewController) -> Void) {
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        let sheet = ActionSheetController(presentationData: data)
        let subscription: Subscription? = read("subscription")
        let route: Route? = read("route")
        var items: [ActionSheetItem] = []
        func alert(_ text: String) {
            present(textAlertController(context: context, title: "Xray", text: text, actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]))
        }
        func add(_ title: String, destructive: Bool = false, action: @escaping () -> Void) {
            items.append(ActionSheetButtonItem(title: title, color: destructive ? .destructive : .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                action()
            }))
        }
        func update(_ url: URL, client: String) {
            refresh(url, client: client, ru: ru) { error in
                guard let error else { show(context: context, present: present); return }
                present(textAlertController(context: context, title: "Xray", text: error, actions: [
                    TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
                    TextAlertAction(type: .defaultAction, title: ru ? "Повторить" : "Retry", action: { update(url, client: client) })
                ]))
            }
        }
        func chooseFormat(_ url: URL) {
            let options = ActionSheetController(presentationData: data)
            var rows: [ActionSheetItem] = [ActionSheetTextItem(title: ru ? "Формат подписки (User-Agent)" : "Subscription format (User-Agent)")]
            for name in ["NortGram", "Happ", "Incy"] {
                rows.append(ActionSheetButtonItem(title: name, color: .accent, action: { [weak options] in
                    options?.dismissAnimated()
                    update(url, client: name)
                }))
            }
            options.setItemGroups([ActionSheetItemGroup(items: rows), ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak options] in options?.dismissAnimated() })
            ])])
            present(options)
        }
        let active = owns(current.effectiveActiveServer)
        var info = ru ? "Xray · прокси NortGram для всех аккаунтов. Не меняет VPN устройства." : "Xray · NortGram proxy for all accounts. Does not change the device VPN."
        if active && startupFailed {
            info += ru ? "\nНе удалось запустить ядро. Выберите сервер заново." : "\nCore failed to start. Select a server again."
        }
        if let sub = subscription {
            info += "\n" + (sub.title ?? sub.url.host ?? "") + " · " + (sub.client ?? "NortGram") + " · " + String(sub.nodes.count) + "\n" + DateFormatter.localizedString(from: sub.updated, dateStyle: .short, timeStyle: .short)
            if let usage = sub.usage {
                var values: [String: Int64] = [:]
                for part in usage.split(separator: ";") {
                    let components = part.split(separator: "=", maxSplits: 1)
                    if components.count == 2, let value = Int64(components[1].trimmingCharacters(in: .whitespaces)), value >= 0 {
                        values[components[0].trimmingCharacters(in: .whitespaces).lowercased()] = value
                    }
                }
                if let up = values["upload"], let down = values["download"], up <= Int64.max - down {
                    info += "\n" + (ru ? "Использовано " : "Used ") + ByteCountFormatter.string(fromByteCount: up + down, countStyle: .file)
                    if let total = values["total"], total > 0 { info += " / " + ByteCountFormatter.string(fromByteCount: total, countStyle: .file) }
                }
                if let expiry = values["expire"], expiry > 0, expiry < 32503680000 {
                    info += "\n" + (ru ? "До " : "Expires ") + DateFormatter.localizedString(from: Date(timeIntervalSince1970: Double(expiry)), dateStyle: .medium, timeStyle: .short)
                }
            }
        }
        items.append(ActionSheetTextItem(title: info))
        if loading || task != nil {
            items.append(ActionSheetTextItem(title: ru ? "Подождите…" : "Please wait…"))
        } else {
            if owns(current.activeServer) {
                add(ru ? "Отключить Xray" : "Disconnect Xray") { disconnect(context) }
            }
            add(ru ? "Добавить или заменить подписку" : "Add or replace subscription") {
                present(securePromptController(context: context, text: ru ? "Ссылка подписки" : "Subscription URL", placeholder: "https://", characterLimit: 4096, apply: { text in
                    guard let text else { return }
                    guard let url = subscriptionURL(text) else { alert(ru ? "Неверная ссылка" : "Invalid URL"); return }
                    chooseFormat(url)
                }))
            }
            if let sub = subscription {
                add(ru ? "Обновить серверы" : "Refresh servers") { update(sub.url, client: sub.client ?? "NortGram") }
                add(ru ? "Изменить формат подписки" : "Change format") { chooseFormat(sub.url) }
                let startIndex = min(page * 20, sub.nodes.count)
                for index in startIndex ..< min(startIndex + 20, sub.nodes.count) {
                    let bytes = sub.nodes[index]
                    guard let node = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { continue }
                    let name = String((node["tag"] as? String ?? "").prefix(64))
                    let title = (active && route?.node == bytes ? "✓ " : "") + "\(index + 1). " + name + " · " + (node["protocol"] as? String ?? "").uppercased()
                    add(title) {
                        connect(bytes, context: context) { success in
                            alert(success ? (ru ? "Ядро запущено. Проверьте связь в списке прокси." : "Core started. Check Telegram connectivity.") : (ru ? "Не удалось запустить Xray." : "Could not start Xray."))
                        }
                    }
                }
                if page > 0 { add(ru ? "Назад" : "Previous") { show(context: context, page: page - 1, present: present) } }
                if startIndex + 20 < sub.nodes.count { add(ru ? "Далее" : "Next") { show(context: context, page: page + 1, present: present) } }
                add(ru ? "Удалить подписку" : "Remove subscription", destructive: true) {
                    disconnect(context)
                    for keyName in ["route", "subscription"] { SecItemDelete(key(keyName) as CFDictionary) }
                }
            }
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: data.strings.Common_Cancel, action: { [weak sheet] in sheet?.dismissAnimated() })
        ])])
        present(sheet)
    }
}
