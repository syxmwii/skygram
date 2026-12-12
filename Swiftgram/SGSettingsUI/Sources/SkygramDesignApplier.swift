import Foundation
import Display
import SwiftSignalKit
import TelegramPresentationData
import PresentationDataUtils
import PromptUI
import AccountContext
import SGSimpleSettings

/// DesignStyle posts the change observed by updatedPresentationData.
func skygramApplyDesignStyle(_ style: DesignStyle, context: AccountContext, completion: (() -> Void)? = nil) {
    DesignStyle.select(style)
    completion?()
}

func skygramEditSchedule(context: AccountContext, present: @escaping (ViewController) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let ru = data.strings.baseLanguageCode.hasPrefix("ru")
    let sheet = ActionSheetController(presentationData: data)
    let schedule = SkygramSchedule.current
    func save(_ value: SkygramSchedule) {
        SkygramSchedule.current = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    }
    func cancel(_ owner: ActionSheetController) -> ActionSheetItemGroup {
        ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, action: { [weak owner] in owner?.dismissAnimated() })])
    }
    var items: [ActionSheetItem] = [ActionSheetTextItem(title: ru ? "Стиль меняется по местному времени. При возвращении в приложение расписание применяется снова." : "Styles follow local time. The schedule also applies when you return to the app.")]
    for daytime in [true, false] {
        let title = daytime ? (ru ? "День" : "Day") : (ru ? "Ночь" : "Night")
        let current = daytime ? schedule.day : schedule.night
        let hour = daytime ? schedule.dayHour : schedule.nightHour
        let name = DesignStyle(rawValue: current)?.title ?? current
        items.append(ActionSheetButtonItem(title: title + " · " + name, action: { [weak sheet] in
            sheet?.dismissAnimated()
            let picker = ActionSheetController(presentationData: data)
            let choices: [ActionSheetItem] = DesignStyle.allCases.map { style in
                ActionSheetButtonItem(title: (style.rawValue == current ? "✓ " : "") + style.title, action: { [weak picker] in
                    picker?.dismissAnimated()
                    var value = SkygramSchedule.current
                    if daytime { value.day = style.rawValue } else { value.night = style.rawValue }
                    save(value)
                })
            }
            picker.setItemGroups([ActionSheetItemGroup(items: choices), cancel(picker)])
            present(picker)
        }))
        items.append(ActionSheetButtonItem(title: title + String(format: " · %02d:00", hour), action: { [weak sheet] in
            sheet?.dismissAnimated()
            let hint = ru ? "Укажите час от 0 до 23. Начало дня и ночи должно отличаться." : "Enter an hour from 0 to 23. Day and night must start at different times."
            present(promptController(context: context, text: title, subtitle: hint, value: String(hour), placeholder: "0–23", characterLimit: 2, apply: { text in
                guard let text else { return }
                var value = SkygramSchedule.current
                let h = Int(text) ?? -1
                if daytime { value.dayHour = h } else { value.nightHour = h }
                guard value.valid else {
                    present(textAlertController(context: context, title: title, text: hint, actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]))
                    return
                }
                save(value)
            }))
        }))
    }
    sheet.setItemGroups([ActionSheetItemGroup(items: items), cancel(sheet)])
    present(sheet)
}
