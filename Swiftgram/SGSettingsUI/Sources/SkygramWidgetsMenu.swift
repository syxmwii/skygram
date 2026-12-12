import Foundation
import UIKit
import Display
import TelegramPresentationData
import AccountContext
import SGSimpleSettings
import SGStrings

func skygramWidgetsMenu(context: AccountContext, present: @escaping (ViewController) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    let sheet = ActionSheetController(presentationData: data)
    var items: [ActionSheetItem] = []
    items.append(ActionSheetTextItem(title: russian ? "Компактные виджеты под строкой поиска. Общий переключатель сохраняет выбор каждого виджета." : "Compact pills below search. The master switch preserves each widget’s preference."))
    func row(_ title: String, _ value: Bool, _ action: @escaping () -> Void) -> ActionSheetButtonItem {
        return ActionSheetButtonItem(title: (value ? "✓ " : "") + title, color: .accent, action: { [weak sheet] in
            sheet?.dismissAnimated()
            action()
        })
    }
    items.append(row(russian ? "Виджеты включены" : "Widgets enabled", SkygramWidgetsSettings.enabled, {
        SkygramWidgetsSettings.enabled = !SkygramWidgetsSettings.enabled
    }))
    items.append(row(russian ? "Курсы ЦБ" : "Currency rates", SkygramWidgetsSettings.currency, {
        SkygramWidgetsSettings.currency = !SkygramWidgetsSettings.currency
    }))
    items.append(row(russian ? "Погода · Москва" : "Weather · Moscow", SkygramWidgetsSettings.weather, {
        SkygramWidgetsSettings.weather = !SkygramWidgetsSettings.weather
    }))
    items.append(row(russian ? "Скрывать в поиске" : "Hide while searching", SkygramWidgetsSettings.hideInSearch, {
        SkygramWidgetsSettings.hideInSearch = !SkygramWidgetsSettings.hideInSearch
    }))
    sheet.setItemGroups([
        ActionSheetItemGroup(items: items),
        ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])
    ])
    present(sheet)
}
