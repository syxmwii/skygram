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
    init(update: @escaping (Bool) -> Void, updateTint: @escaping (Bool) -> Void) {
        self.update = update
        self.updateTint = updateTint
    }
}

private enum SkygramGlassEntry: ItemListNodeEntry {
    case inlineButtons(title: String, value: Bool)
    case tint(title: String, value: Bool, enabled: Bool)
    case footer(text: String)

    var section: ItemListSectionId { return 0 }
    var stableId: Int {
        switch self {
        case .inlineButtons: return 0
        case .tint: return 1
        case .footer: return 2
        }
    }
    static func < (lhs: SkygramGlassEntry, rhs: SkygramGlassEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }
    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        switch self {
        case let .inlineButtons(title, value):
            let arguments = arguments as! SkygramGlassArguments
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, enabled: true, sectionId: section, style: .blocks, updated: arguments.update)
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
    let changes = Signal<Int, NoError> { subscriber in
        subscriber.putNext(0)
        let observer = NotificationCenter.default.addObserver(forName: SkygramGlassSettings.didChange, object: nil, queue: .main) { _ in
            subscriber.putNext(0)
        }
        return ActionDisposable { NotificationCenter.default.removeObserver(observer) }
    }
    let arguments = SkygramGlassArguments(update: { SkygramGlassSettings.inlineButtons = $0 }, updateTint: { SkygramGlassSettings.inlineButtonsTint = $0 })
    let signal = combineLatest(context.sharedContext.presentationData, changes)
    |> deliverOnMainQueue
    |> map { data, _ -> (ItemListControllerState, (ItemListNodeState, SkygramGlassArguments)) in
        let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        let entries: [SkygramGlassEntry] = [
            .inlineButtons(title: russian ? "Inline-кнопки" : "Inline buttons", value: SkygramGlassSettings.inlineButtons),
            .tint(title: russian ? "Тонирование" : "Tint", value: SkygramGlassSettings.inlineButtonsTint, enabled: SkygramGlassSettings.inlineButtons),
            .footer(text: russian ? "Стеклянный фон кнопок под сообщениями. Изменение применяется при следующем открытии чата." : "Glass backgrounds for buttons under messages. Reopen the chat to apply changes.")
        ]
        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text("Liquid Glass"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        let list = ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks, animateChanges: true)
        return (state, (list, arguments))
    }
    return ItemListController(context: context, state: signal)
}
