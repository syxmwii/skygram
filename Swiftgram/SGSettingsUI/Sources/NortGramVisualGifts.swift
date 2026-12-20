import Foundation
import UIKit
import TelegramPresentationData
import Display
import AccountContext
import TelegramCore
import PresentationDataUtils
import SGSimpleSettings

// This collection never enters Telegram's payments, gift inventory or transaction history.
public func nortGramVisualGifts(context: AccountContext, user: TelegramUser, present: @escaping (ViewController) -> Void) {
    guard !context.account.testingEnvironment, user.botInfo == nil else { return }
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let ru = data.strings.baseLanguageCode.hasPrefix("ru")
    let title = ru ? "Визуальные подарки" : "Visual gifts"
    let owner = context.account.peerId.id._internalGetInt64Value()
    let target = user.id.id._internalGetInt64Value()
    let choices = [("star", "⭐", "25 ⭐"), ("rose", "🌹", "50 ⭐"), ("moon", "🌙", ru ? "2 грама" : "2 grams"), ("planet", "🪐", ru ? "5 грамов" : "5 grams")]
    func notice(_ message: String) {
        present(textAlertController(context: context, title: title, text: message, actions: [
            TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})
        ]))
    }
    func call(_ path: String, gift: String? = nil, completion: @escaping ([String: Any]) -> Void) {
        guard var request = NortGramProfileService.request(owner, path: path, method: gift == nil ? "GET" : "POST") else { return }
        let pending = "nortgram.gift.pending.\(owner).\(target)." + (gift ?? "")
        if let gift {
            let nonce = UserDefaults.standard.string(forKey: pending) ?? UUID().uuidString
            UserDefaults.standard.set(nonce, forKey: pending)
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["target": String(target), "kind": gift, "nonce": nonce])
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        NortGramProfileService.session.dataTask(with: request) { bytes, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode
            let object = bytes.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            DispatchQueue.main.async {
                if gift != nil, status == 200 || status == 409 { UserDefaults.standard.removeObject(forKey: pending) }
                if status == 200, let object { completion(object) }
                else if status == 403 { notice(ru ? "Введите код профиля в разделе «Интерфейс» → «Украшения профиля»." : "Connect your profile code under Interface → Profile decorations.") }
                else if status == 409 { notice(ru ? "Недостаточно игровых средств." : "Insufficient play balance.") }
                else { notice(ru ? "Не удалось связаться с сервером. Повторите попытку." : "Could not reach the server. Try again.") }
            }
        }.resume()
    }
    call("/gifts?id=\(target)") { response in
        let received = response["received"] as? [String: Int] ?? [:]
        let collection = choices.compactMap { choice in received[choice.0].map { choice.1 + " × " + String($0) } }.joined(separator: "   ")
        let summary = collection.isEmpty ? (ru ? "Подарков пока нет" : "No gifts yet") : collection
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: title + "\n" + summary + "\n\n" + (ru ? "Только в NortGram. Игровые звёзды и грамы нельзя обменять или вывести." : "Only in NortGram. Play stars and grams have no cash value."))]
        items.append(ActionSheetButtonItem(title: ru ? "Мой игровой баланс" : "My play balance", color: .accent, action: { [weak sheet] in
            sheet?.dismissAnimated()
            call("/wallet") { wallet in
                notice("⭐  \(wallet["stars"] as? Int ?? 0)    ·    \(ru ? "Грамы" : "Grams")  \(wallet["grams"] as? Int ?? 0)")
            }
        }))
        if owner != target {
            for (gift, icon, price) in choices {
                items.append(ActionSheetButtonItem(title: icon + "   ·   " + price, color: .accent, action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    let name = user.firstName ?? user.username ?? String(target)
                    let text = ru ? "Подарить \(icon) пользователю \(name) за \(price)? Спишется только игровой баланс NortGram." : "Send \(icon) to \(name) for \(price) from your NortGram play balance?"
                    present(textAlertController(context: context, title: title, text: text, actions: [
                        TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
                        TextAlertAction(type: .defaultAction, title: ru ? "Подарить" : "Send gift", action: {
                            call("/gifts", gift: gift) { _ in notice(ru ? "Подарок добавлен в профиль." : "Gift added to the profile.") }
                        })
                    ]))
                }))
            }
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })
        ])])
        present(sheet)
    }
}
