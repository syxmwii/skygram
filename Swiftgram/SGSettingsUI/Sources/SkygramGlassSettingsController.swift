import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import ItemListUI
import SGSimpleSettings

private final class SkygramGlassArguments {
    let update: (Bool) -> Void
    let updateTint: (Bool) -> Void
    let updateMessages: (Bool) -> Void
    let updateSystem: (Bool) -> Void
    let openEffects: () -> Void
    init(update: @escaping (Bool) -> Void, updateTint: @escaping (Bool) -> Void, updateMessages: @escaping (Bool) -> Void, updateSystem: @escaping (Bool) -> Void, openEffects: @escaping () -> Void) {
        self.update = update
        self.updateTint = updateTint
        self.updateMessages = updateMessages
        self.updateSystem = updateSystem
        self.openEffects = openEffects
    }
}

private enum SkygramGlassEntry: ItemListNodeEntry {
    case preview(text: String, usesGlass: Bool, nativeGlass: Bool)
    case messages(title: String, value: Bool, enabled: Bool)
    case effects(title: String)
    case inlineButtons(title: String, value: Bool)
    case tint(title: String, value: Bool, enabled: Bool)
    case system(title: String, value: Bool, enabled: Bool)
    case footer(text: String)

    var section: ItemListSectionId { return 0 }
    var stableId: Int {
        switch self {
        case .preview: return 0
        case .messages: return 1
        case .effects: return 2
        case .inlineButtons: return 3
        case .tint: return 4
        case .system: return 5
        case .footer: return 6
        }
    }
    static func < (lhs: SkygramGlassEntry, rhs: SkygramGlassEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }
    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        switch self {
        case let .preview(text, usesGlass, nativeGlass):
            return SkygramGlassPreviewItem(data: presentationData, title: text, usesGlass: usesGlass, nativeGlass: nativeGlass, sectionId: section)
        case let .messages(title, value, enabled):
            let arguments = arguments as! SkygramGlassArguments
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, enabled: enabled, sectionId: section, style: .blocks, updated: arguments.updateMessages)
        case let .effects(title):
            let arguments = arguments as! SkygramGlassArguments
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: "", sectionId: section, style: .blocks, action: arguments.openEffects)
        case let .inlineButtons(title, value):
            let arguments = arguments as! SkygramGlassArguments
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, enabled: true, sectionId: section, style: .blocks, updated: arguments.update)
        case let .system(title, value, enabled):
            let arguments = arguments as! SkygramGlassArguments
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, enabled: enabled, sectionId: section, style: .blocks, updated: arguments.updateSystem)
        case let .tint(title, value, enabled):
            let arguments = arguments as! SkygramGlassArguments
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, enabled: enabled, sectionId: section, style: .blocks, updated: arguments.updateTint)
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: section)
        }
    }
}

/// Opt-in glass for inline bot buttons. Other glass controls are not exposed until implemented.
public func skygramGlassSettingsController(context: AccountContext) -> ViewController {
    var pushController: ((ViewController) -> Void)?
    let changes = Signal<Int, NoError> { subscriber in
        subscriber.putNext(0)
        let observer = NotificationCenter.default.addObserver(forName: SkygramGlassSettings.didChange, object: nil, queue: .main) { _ in
            subscriber.putNext(0)
        }
        let effectsObserver = NotificationCenter.default.addObserver(forName: AyuGramSettings.effectsDidChange, object: nil, queue: .main) { _ in
            subscriber.putNext(0)
        }
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
            NotificationCenter.default.removeObserver(effectsObserver)
        }
    }
    let arguments = SkygramGlassArguments(update: { SkygramGlassSettings.inlineButtons = $0 }, updateTint: { SkygramGlassSettings.inlineButtonsTint = $0 }, updateMessages: { value in
        AyuGramSettings.shared.updateEffects { $0.glassBubbles = value }
    }, updateSystem: { SkygramGlassSettings.systemInlineButtons = $0 }, openEffects: {
        pushController?(ayuGramEffectsController(context: context))
    })
    let signal = combineLatest(context.sharedContext.presentationData, changes)
    |> deliverOnMainQueue
    |> map { data, _ -> (ItemListControllerState, (ItemListNodeState, SkygramGlassArguments)) in
        let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        let effects = AyuGramSettings.shared.effects
        let entries: [SkygramGlassEntry] = [
            .preview(text: russian ? "Пример сообщения" : "Message preview", usesGlass: effects.enabled && effects.glassBubbles, nativeGlass: false),
            .messages(title: russian ? "Сообщения" : "Messages", value: effects.glassBubbles, enabled: effects.enabled),
            .effects(title: russian ? "Стиль, размытие и прозрачность" : "Style, blur and transparency"),
            .inlineButtons(title: russian ? "Inline-кнопки" : "Inline buttons", value: SkygramGlassSettings.inlineButtons),
            .tint(title: russian ? "Тонирование" : "Tint", value: SkygramGlassSettings.inlineButtonsTint, enabled: SkygramGlassSettings.inlineButtons),
            .system(title: russian ? "Системное стекло кнопок" : "Native glass for buttons", value: SkygramGlassSettings.systemInlineButtons, enabled: SkygramGlassSettings.inlineButtons),
            .footer(text: russian ? "Превью примерное. Сообщения используют настройки визуальных эффектов. Системное стекло кнопок работает в iOS 26 и новее; повторно откройте чат." : "Preview is illustrative. Messages use the visual effects settings. Native button glass requires iOS 26 or newer; reopen the chat to apply changes.")
        ]
        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text("Liquid Glass"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        let list = ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks, animateChanges: true)
        return (state, (list, arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    pushController = { [weak controller] next in
        (controller?.navigationController as? NavigationController)?.pushViewController(next)
    }
    return controller
}
