import Foundation
import UIKit
import AccountContext
import Display
import PromptUI
import PresentationDataUtils
import TelegramPresentationData
import SGSimpleSettings

// No key is bundled, logged, saved in preferences or shared with profile reads.
func nortGramAdmin(context: AccountContext, present: @escaping (ViewController) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let ru = data.strings.baseLanguageCode.hasPrefix("ru")
    func notice(_ text: String) {
        present(textAlertController(context: context, title: "NortGram", text: text, actions: [
            TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})
        ]))
    }
    func call(_ key: String, path: String, role: String?, success: @escaping () -> Void) {
        guard let url = URL(string: NortGramBadges.base + path) else { return }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("NortGram/1.0", forHTTPHeaderField: "User-Agent")
        if let role {
            request.httpMethod = "PUT"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONEncoder().encode(["role": role])
        }
        let session = URLSession(configuration: .ephemeral)
        session.dataTask(with: request) { body, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode
            let result = body.flatMap { try? JSONDecoder().decode([String:String].self, from: $0) }
            DispatchQueue.main.async {
                if status == 403 { notice(ru ? "Неверный ключ" : "Invalid key") }
                else if status == 200, response?.url == url, result != nil, result?["role"] == role { success() }
                else { notice(ru ? "Ошибка сервера. Попробуйте ещё раз." : "Server error. Try again.") }
            }
        }.resume()
        session.finishTasksAndInvalidate()
    }
    func showRoles(_ key: String, id: Int64) {
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: "NortGram · ID \(id)\n" + (ru ? "Бейдж заменит предыдущий. Права доступа не изменятся." : "Replaces the current badge. Permissions are unchanged."))]
        for role in NortGramBadges.roles {
            let name = NortGramBadges.label(role, ru: ru)
            items.append(ActionSheetButtonItem(title: name, color: role == "none" ? .destructive : .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                present(textAlertController(context: context, title: name, text: "Telegram ID · \(id)", actions: [
                    TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
                    TextAlertAction(type: .defaultAction, title: ru ? "Подтвердить" : "Confirm", action: {
                        call(key, path: "badges/" + String(id), role: role) {
                            NortGramBadges.record(role, id: id)
                            notice((ru ? "Готово. Изменение может появиться с задержкой." : "Done. Changes may take time to appear.") + "\nID \(id)")
                        }
                    })
                ]))
            }))
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })
        ])])
        present(sheet)
    }
    present(securePromptController(context: context, text: ru ? "Управление бейджами" : "Manage badges", subtitle: "NortGram", placeholder: ru ? "Ключ сервера" : "Server key", characterLimit: 64, apply: { value in
        guard let key = value?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return }
        guard key.utf8.count == 64, key.allSatisfy({ $0.isHexDigit }) else { notice(ru ? "Неверный формат ключа" : "Invalid key format"); return }
        call(key, path: "admin", role: nil) {
            present(promptController(context: context, text: ru ? "Кому назначить бейдж?" : "Choose badge recipient", value: "", placeholder: "Telegram ID", characterLimit: 16, apply: { value in
                guard let string = value?.trimmingCharacters(in: .whitespacesAndNewlines), !string.isEmpty else { return }
                guard let id = Int64(string), id > 0, String(id) == string else { notice(ru ? "Нужен числовой ID" : "Enter a numeric ID"); return }
                showRoles(key, id: id)
            }))
        }
    }))
}
