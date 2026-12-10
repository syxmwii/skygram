import Foundation
import UIKit
import Display
import TelegramPresentationData
import AccountContext
import PromptUI
import SGSimpleSettings
import SGStrings

func skygramSpamFilterMenu(context: AccountContext, present: @escaping (ViewController) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    let sheet = ActionSheetController(presentationData: data)
    var items: [ActionSheetItem] = []
    items.append(ActionSheetTextItem(title: russian
        ? "Если входящее сообщение содержит стоп-слово, чат автоматически отключает уведомления на год."
        : "When an incoming message contains a stop word, the chat is muted for a year."))
    items.append(ActionSheetButtonItem(title: (SkygramSpamFilter.enabled ? "✓ " : "") + (russian ? "Фильтр включён" : "Filter enabled"), color: .accent, action: { [weak sheet] in
        sheet?.dismissAnimated()
        SkygramSpamFilter.enabled = !SkygramSpamFilter.enabled
    }))
    items.append(ActionSheetButtonItem(title: russian ? "Добавить слово" : "Add word", color: .accent, action: { [weak sheet] in
        sheet?.dismissAnimated()
        present(promptController(context: context, text: russian ? "Стоп-слово" : "Stop word", value: "", placeholder: russian ? "спам" : "spam", characterLimit: 64, apply: { value in
            if let value {
                SkygramSpamFilter.add(value)
            }
        }))
    }))
    for word in SkygramSpamFilter.words.sorted() {
        items.append(ActionSheetButtonItem(title: "\(word) ✕", color: .destructive, action: { [weak sheet] in
            sheet?.dismissAnimated()
            SkygramSpamFilter.remove(word)
        }))
    }
    sheet.setItemGroups([
        ActionSheetItemGroup(items: items),
        ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])
    ])
    present(sheet)
}
