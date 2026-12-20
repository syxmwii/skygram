import Foundation
import UIKit
import Security
import AccountContext
import Display
import PromptUI
import PresentationDataUtils
import TelegramPresentationData
import TelegramCore
import SwiftSignalKit
import SGSimpleSettings

final class NortGramNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct NortGramAdminKey {
    let account: String
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "NortGram.Badges.Admin", kSecAttrAccount as String: account]
    }
    func read() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess, let bytes = item as? Data else { return nil }
        return String(data: bytes, encoding: .utf8)
    }
    func write(_ key: String?) -> Bool {
        guard let key else {
            let code = SecItemDelete(query as CFDictionary)
            return code == errSecSuccess || code == errSecItemNotFound
        }
        let attributes: [String: Any] = [kSecValueData as String: Data(key.utf8), kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let code = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if code == errSecItemNotFound {
            return SecItemAdd(query.merging(attributes) { _, rhs in rhs } as CFDictionary, nil) == errSecSuccess
        }
        return code == errSecSuccess
    }
}

private struct BadgeRecord: Decodable {
    let id: String?
    let role: String
    let grants: [String: Double]?
    let operation: String?
    let updated: Double
    let until: Double
}
private struct BadgeResult: Decodable {
    let token: String?
    let grants: [String: Double]?
    let entries: [BadgeRecord]?
    let history: [BadgeRecord]?
    let cursor: String?
    let role: String?
}

public func nortGramCanManageBadges(context: AccountContext) -> Bool {
    !context.account.testingEnvironment && NortGramAdminKey(account: String(context.account.id.int64)).read() != nil
}

public func nortGramAdmin(context: AccountContext, recipient: EnginePeer? = nil, push: @escaping (ViewController) -> Void, present: @escaping (ViewController) -> Void) {
    guard !context.account.testingEnvironment else { return }
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let ru = data.strings.baseLanguageCode.hasPrefix("ru")
    let store = NortGramAdminKey(account: String(context.account.id.int64))
    func notice(_ text: String) {
        present(textAlertController(context: context, title: "NortGram", text: text, actions: [
            TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})
        ]))
    }
    func call(_ path: String, candidate: String? = nil, role: String? = nil, days: Int = 0, remove: Bool = false, invite: Bool = false, success: @escaping (BadgeResult) -> Void) {
        guard let key = candidate ?? store.read() else { login(); return }
        guard let url = URL(string: NortGramBadges.base + path) else { return }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("NortGram/1.0", forHTTPHeaderField: "User-Agent")
        if let role {
            request.httpMethod = "PUT"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let until = days == 0 ? 0 : Int(Date().addingTimeInterval(Double(days) * 86400).timeIntervalSince1970 * 1000)
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["role": role, "until": until, "operation": invite ? "invite" : (remove ? "remove" : "add")])
        }
        let session = URLSession(configuration: .ephemeral, delegate: NortGramNoRedirect(), delegateQueue: nil)
        session.dataTask(with: request) { body, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode
            let result = body.flatMap { try? JSONDecoder().decode(BadgeResult.self, from: $0) }
            DispatchQueue.main.async {
                guard candidate != nil || key == store.read() else { return }
                if status == 403 {
                    if candidate == nil { _ = store.write(nil) }
                    notice(ru ? "Ключ отклонён. Откройте панель и введите новый ключ." : "Key rejected. Reopen the panel to sign in.")
                } else if status == 200, response?.url == url, let result, result.role == role {
                    success(result)
                } else { notice(ru ? "Ошибка сервера. Попробуйте ещё раз." : "Server error. Try again.") }
            }
        }.resume()
        session.finishTasksAndInvalidate()
    }
    func date(_ value: Double) -> String {
        DateFormatter.localizedString(from: Date(timeIntervalSince1970: value / 1000), dateStyle: .short, timeStyle: .short)
    }
    func menu(_ title: String, _ options: [(String, () -> Void)]) {
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: title)]
        for (text, action) in options {
            items.append(ActionSheetButtonItem(title: text, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                action()
            }))
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })
        ])])
        present(sheet)
    }
    func showRoles(_ id: Int64, name: String) {
        guard store.read() != nil else { login(); return }
        var options: [(String, () -> Void)] = []
        let path = "badges/" + String(id)
        for role in NortGramBadges.roles {
            let title = NortGramBadges.label(role, ru: ru)
            options.append((title, {
                func confirm(_ days: Int, remove: Bool = false) {
                    let duration = days == 0 ? "" : " · \(days) " + (ru ? "дн." : "days")
                    present(textAlertController(context: context, title: (remove ? (ru ? "Снять · " : "Remove · ") : "") + title + duration, text: name + "\nTelegram ID · \(id)", actions: [
                        TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
                        TextAlertAction(type: .defaultAction, title: ru ? "Подтвердить" : "Confirm", action: {
                            call(path, role: role, days: days, remove: remove) { saved in
                                if let grants = saved.grants { NortGramBadges.record(grants, id: id) }
                                notice((ru ? "Сохранено. Обновление списка может занять минуту." : "Saved. The list may take a minute to update.") + "\nID \(id)")
                            }
                        })
                    ]))
                }
                if role == "none" { confirm(0) }
                else { menu(title, [(ru ? "7 дней" : "7 days", { confirm(7) }), (ru ? "30 дней" : "30 days", { confirm(30) }), (ru ? "Бессрочно" : "Permanent", { confirm(0) }), (ru ? "Снять этот бейдж" : "Remove this badge", { confirm(0, remove: true) })]) }
            }))
        }
        options.append((ru ? "Создать код профиля" : "Create profile code", {
            present(textAlertController(context: context, title: name + " · \(id)", text: ru ? "Старый код перестанет работать, опубликованный статус будет удалён. Передайте новый код только этому пользователю." : "This revokes the previous code and clears the published status. Share the new code only with this user.", actions: [
                TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .defaultAction, title: ru ? "Создать" : "Create", action: {
                    call(path, role: "member", invite: true) { result in
                        guard let token = result.token else { return }
                        UIPasteboard.general.setItems([["public.utf8-plain-text": token]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                        notice(ru ? "Код профиля скопирован на 2 минуты. Получатель вводит его в «Поддержка → Мой профиль NortGram»." : "Code copied for 2 minutes. Enter it in Support → My NortGram profile.")
                    }
                })
            ]))
        }))
        options.append((ru ? "История изменений" : "History", {
            call(path + "/history") { result in
                let lines = (result.history ?? []).map { event -> String in
                    let action = event.operation == "invite" ? (ru ? "Код профиля" : "Profile code") : NortGramBadges.label(event.role, ru: ru)
                    return date(event.updated) + (event.operation == "remove" ? " − " : " · ") + action
                }
                notice(lines.isEmpty ? (ru ? "История пуста" : "No history") : lines.joined(separator: "\n"))
            }
        }))
        menu(name + " · ID \(id)\n" + (ru ? "Можно выдать несколько бейджей. Права Telegram не меняются." : "Multiple badges are supported. Telegram permissions are unchanged."), options)
    }
    func choose() {
        present(promptController(context: context, text: ru ? "Получатель бейджа" : "Badge recipient", value: "", placeholder: "ID / @username", characterLimit: 64, apply: { value in
            guard var text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
            if let id = Int64(text), id > 0, id < (Int64(1) << 40), String(id) == text { showRoles(id, name: "Telegram"); return }
            if text.hasPrefix("@") { text.removeFirst() }
            guard text.range(of: "^[A-Za-z][A-Za-z0-9_]{2,31}$", options: .regularExpression) != nil else { notice(ru ? "Проверьте ID или имя пользователя." : "Check the ID or username."); return }
            let _ = (context.engine.peers.resolvePeerByName(name: text, referrer: nil)
            |> deliverOnMainQueue).startStandalone(next: { result in
                guard case let .result(peer) = result else { return }
                guard let peer, case let .user(user) = peer, user.botInfo == nil else { notice(ru ? "Пользователь не найден" : "User not found"); return }
                showRoles(user.id.id._internalGetInt64Value(), name: peer.compactDisplayTitle + " @" + text)
            })
        }))
    }
    func directory(_ cursor: String = "", previous: [BadgeRecord] = []) {
        let escaped = cursor.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        call("admin/list?cursor=" + escaped) { result in
            let entries = previous + (result.entries ?? [])
            if let next = result.cursor, !next.isEmpty, next != cursor, entries.count < 2000 {
                directory(next, previous: entries)
                return
            }
            let ids = entries.compactMap { row -> EnginePeer.Id? in
                guard let id = row.id.flatMap(Int64.init), id > 0, id < (Int64(1) << 40) else { return nil }
                return EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(id))
            }
            guard !ids.isEmpty else { notice(ru ? "Назначений пока нет" : "No assignments yet"); return }
            let _ = (context.engine.data.get(EngineDataMap(ids.map { TelegramEngine.EngineData.Item.Peer.Peer(id: $0) }))
            |> deliverOnMainQueue).startStandalone(next: { peers in
                guard store.read() != nil else { return }
                let rows = entries.sorted { $0.updated > $1.updated }.compactMap { row -> SkygramListRow? in
                    guard let id = row.id.flatMap(Int64.init), id > 0, id < (Int64(1) << 40) else { return nil }
                    let peer = peers[EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(id))] ?? nil
                    let title = peer?.compactDisplayTitle ?? "ID \(id)"
                    let labels = NortGramBadges.roles.compactMap { key -> String? in
                        guard let until = row.grants?[key] else { return nil }
                        return NortGramBadges.label(key, ru: ru) + (until == 0 ? "" : " · " + date(until))
                    }
                    let role = labels.isEmpty ? (ru ? "Без бейджа" : "No badge") : labels.joined(separator: ", ")
                    let username = (peer?.addressName).map { "@" + $0 } ?? ""
                    return SkygramListRow(title: title, detail: role + " · \(id) " + username, keywords: username, peer: peer, open: { showRoles(id, name: title) })
                }
                push(skygramSearchList(context: context, title: ru ? "Бейджи NortGram" : "NortGram badges", placeholder: "ID / @username", rows: rows, empty: "—", noResults: ru ? "Нет совпадений" : "No matches", matches: skygramSearchMatches))
            })
        }
    }
    func panel() {
        menu(ru ? "NortGram · Ключ действителен" : "NortGram · Key verified", [
            (ru ? "Выдать или снять бейдж" : "Manage badge", choose),
            (ru ? "Назначения и история" : "Assignments and history", { directory() }),
            (ru ? "Сменить ключ" : "Change key", login),
            (ru ? "Выйти" : "Sign out", { if !store.write(nil) { notice(ru ? "Ошибка связки ключей" : "Keychain error") } })
        ])
    }
    func login() {
        present(securePromptController(context: context, text: ru ? "Управление бейджами" : "Manage badges", subtitle: "NortGram", placeholder: ru ? "Ключ сервера" : "Server key", characterLimit: 64, apply: { value in
            guard let key = value?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return }
            guard key.utf8.count == 64, key.allSatisfy({ $0.isHexDigit }) else { notice(ru ? "Неверный формат ключа" : "Invalid key format"); return }
            call("admin", candidate: key) { _ in
                if store.write(key) { panel() } else { notice(ru ? "Ошибка связки ключей" : "Keychain error") }
            }
        }))
    }
    if store.read() == nil { login() } else {
        call("admin") { _ in
            if case let .user(user)? = recipient, let recipient, user.botInfo == nil, !context.account.testingEnvironment {
                showRoles(user.id.id._internalGetInt64Value(), name: recipient.compactDisplayTitle)
            } else {
                panel()
            }
        }
    }
}

func nortGramMarketAuthorization(_ context: AccountContext) -> String? {
    guard !context.account.testingEnvironment else { return nil }
    return NortGramPublication.store(context).read()
}

private enum NortGramPublication {
    static var scheduled: [Int64: DispatchWorkItem] = [:]
    static var sending = Set<Int64>()
    static var published: [Int64: Data] = [:]

    static func store(_ context: AccountContext) -> NortGramAdminKey {
        NortGramAdminKey(account: "profile." + String(context.account.id.int64) + "." + String(context.account.peerId.toInt64()))
    }

    static func submit(_ context: AccountContext, code: String, publish: Bool, completion: ((Int) -> Void)? = nil) {
        let id = context.account.peerId.id._internalGetInt64Value()
        guard !context.account.testingEnvironment, let url = URL(string: NortGramBadges.base + "profile/" + String(id)) else { completion?(403); return }
        guard !sending.contains(id) else {
            if let completion { completion(409) } else { nortGramRefreshPublishedProfile(context: context) }
            return
        }
        let premium = publish && AyuGramSettings.shared.client.localPremium
        let status = premium ? AyuGramSettings.shared.localStatus(peerId: context.account.peerId.toInt64()) : nil
        let value: [String: Any] = ["published": publish, "premium": premium,
            "emoji": status?.fileId.map { String($0) } ?? "", "expires": Int64(status?.expirationDate ?? 0) * 1000]
        guard let payload = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) else { completion?(400); return }
        if completion == nil && published[id] == payload { return }
        sending.insert(id)
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "PUT"
        request.httpBody = payload
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + code, forHTTPHeaderField: "Authorization")
        let session = URLSession(configuration: .ephemeral, delegate: NortGramNoRedirect(), delegateQueue: nil)
        session.dataTask(with: request) { data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let echoed = data.flatMap { try? JSONDecoder().decode([String: Bool].self, from: $0) }?["published"]
            DispatchQueue.main.async {
                sending.remove(id)
                if status == 200 && echoed == publish && response?.url == url {
                    published[id] = publish ? payload : nil
                    NortGramBadges.invalidate(id)
                    completion?(200)
                } else {
                    completion?(status == 200 ? 0 : status)
                }
            }
        }.resume()
        session.finishTasksAndInvalidate()
    }
}

public func nortGramRefreshPublishedProfile(context: AccountContext) {
    let account = context.account.id.int64
    NortGramPublication.scheduled[account]?.cancel()
    let job = DispatchWorkItem { [weak context] in
        NortGramPublication.scheduled.removeValue(forKey: account)
        guard let context, let code = NortGramPublication.store(context).read() else { return }
        NortGramPublication.submit(context, code: code, publish: true)
    }
    NortGramPublication.scheduled[account] = job
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: job)
}

func nortGramSavedProfileCode(context: AccountContext) -> String? {
    guard !context.account.testingEnvironment else { return nil }
    return NortGramPublication.store(context).read()
}

func nortGramProfile(context: AccountContext, present: @escaping (ViewController) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let ru = data.strings.baseLanguageCode.hasPrefix("ru")
    let store = NortGramPublication.store(context)
    let saved = store.read()
    func notice(_ message: String) {
        present(textAlertController(context: context, title: "NortGram", text: message, actions: [
            TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})
        ]))
    }
    func send(_ code: String, publish: Bool) {
        guard code.utf8.count == 64, code.allSatisfy({ $0.isHexDigit }) else {
            notice(ru ? "Неверный формат кода." : "Invalid code format.")
            return
        }
        NortGramPublication.submit(context, code: code, publish: publish) { status in
            if status == 403 {
                if saved == code { _ = store.write(nil) }
                notice(ru ? "Код не подходит к этому аккаунту или отозван. Если он новый, повторите через минуту." : "Wrong or revoked code. For a new code, retry in a minute.")
            } else if status != 200 {
                notice(ru ? "Не удалось обновить профиль. Попробуйте позже." : "Could not update profile. Try again later.")
            } else if !store.write(publish ? code : nil) {
                notice(ru ? "Сервер обновлён, но связка ключей недоступна. Повторите операцию." : "Server updated but Keychain unavailable. Please retry.")
            } else {
                notice(publish ? (ru ? "Профиль опубликован." : "Published.") : (ru ? "Публикация отключена. Роли, выданные администратором, сохранены." : "Unpublished. Admin grants remain."))
            }
        }
    }
    let info = ru ? "По коду администратора ваш Telegram ID, метка пользователя NortGram, состояние локального Premium и ID эмодзи-статуса будут публичны. Изменения синхронизируются, пока публикация включена. Это не подписка Telegram." : "With a profile code, your Telegram ID, NortGram membership, local Premium status and emoji status ID become public and sync until you stop publishing. This is separate from Telegram Premium."
    let sheet = ActionSheetController(presentationData: data)
    var items: [ActionSheetItem] = [ActionSheetTextItem(title: info)]
    if let saved {
        items.append(ActionSheetButtonItem(title: ru ? "Обновить" : "Sync now", color: .accent, action: { [weak sheet] in sheet?.dismissAnimated(); send(saved, publish: true) }))
        items.append(ActionSheetButtonItem(title: ru ? "Прекратить публикацию" : "Stop publishing", color: .destructive, action: { [weak sheet] in sheet?.dismissAnimated(); send(saved, publish: false) }))
    }
    items.append(ActionSheetButtonItem(title: ru ? "Ввести код профиля" : "Enter profile code", color: .accent, action: { [weak sheet] in
        sheet?.dismissAnimated()
        present(securePromptController(context: context, text: ru ? "Опубликовать профиль" : "Publish profile", subtitle: "NortGram", placeholder: ru ? "Код профиля" : "Profile code", characterLimit: 64, apply: { value in
            if let value { send(value.trimmingCharacters(in: .whitespacesAndNewlines), publish: true) }
        }))
    }))
    sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
        ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })
    ])])
    present(sheet)
}
