import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import ItemListUI
import SGItemListUI
import SGSimpleSettings

private final class SkygramGlassArguments {
    let context: AccountContext
    let update: (Bool) -> Void
    let updateTint: (Bool) -> Void
    let updateMessages: (Bool) -> Void
    let updateSystem: (Bool) -> Void
    let updateProfile: (Bool) -> Void
    let updateGifts: (Bool) -> Void
    let openEffects: () -> Void
    let openReplacement: () -> Void
    init(context: AccountContext, update: @escaping (Bool) -> Void, updateTint: @escaping (Bool) -> Void, updateMessages: @escaping (Bool) -> Void, updateSystem: @escaping (Bool) -> Void, updateProfile: @escaping (Bool) -> Void, updateGifts: @escaping (Bool) -> Void, openEffects: @escaping () -> Void, openReplacement: @escaping () -> Void) {
        self.context = context
        self.update = update
        self.updateTint = updateTint
        self.updateMessages = updateMessages
        self.updateSystem = updateSystem
        self.updateProfile = updateProfile
        self.updateGifts = updateGifts
        self.openEffects = openEffects
        self.openReplacement = openReplacement
    }
}

private enum SkygramGlassEntry: ItemListNodeEntry {
    case preview(PresentationData, Bool, SkygramGlassReplacement, Bool, Bool)
    case messages(title: String, value: Bool, enabled: Bool)
    case legacyMessages(title: String, value: Bool)
    case effects(title: String)
    case inlineButtons(title: String, value: Bool)
    case tint(title: String, value: Bool, enabled: Bool)
    case system(title: String, value: Bool, enabled: Bool)
    case profile(title: String, value: Bool)
    case gifts(title: String, value: Bool)
    case replacement(title: String, value: String)
    case footer(text: String)

    var section: ItemListSectionId { return 0 }
    var stableId: Int {
        switch self {
        case .preview: return 0
        case .messages: return 1
        case .effects: return 2
        case .profile: return 3
        case .gifts: return 4
        case .inlineButtons: return 5
        case .tint: return 6
        case .replacement: return 7
        case .system: return 8
        case .legacyMessages: return 9
        case .footer: return 10
        }
    }
    static func < (lhs: SkygramGlassEntry, rhs: SkygramGlassEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }
    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        switch self {
        case let .preview(data, _, _, _, _):
            let args = arguments as! SkygramGlassArguments
            return AyuGramConversationPreviewItem(context: args.context, data: presentationData, settings: AyuGramAppearance.shared.effectiveSettings(for: .conversation), sectionId: section, previewData: data)
        case let .messages(title, value, enabled):
            let arguments = arguments as! SkygramGlassArguments
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, value: value, enabled: enabled, sectionId: section, style: .blocks, updated: arguments.updateMessages)
        case let .legacyMessages(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, value: value, enabled: true, sectionId: section, style: .blocks, updated: { value in
                AyuGramSettings.shared.updateEffects { $0.legacyGlassBubbles = value }
            })
        case let .effects(title):
            let arguments = arguments as! SkygramGlassArguments
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, label: "", sectionId: section, style: .blocks, action: arguments.openEffects)
        case let .replacement(title, value):
            let arguments = arguments as! SkygramGlassArguments
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, label: value, sectionId: section, style: .blocks, action: arguments.openReplacement)
        case let .inlineButtons(title, value):
            let arguments = arguments as! SkygramGlassArguments
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, value: value, enabled: true, sectionId: section, style: .blocks, updated: arguments.update)
        case let .profile(title, value):
            let arguments = arguments as! SkygramGlassArguments
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, value: value, enabled: true, sectionId: section, style: .blocks, updated: arguments.updateProfile)
        case let .gifts(title, value):
            let arguments = arguments as! SkygramGlassArguments
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, value: value, enabled: true, sectionId: section, style: .blocks, updated: arguments.updateGifts)
        case let .system(title, value, enabled):
            let arguments = arguments as! SkygramGlassArguments
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, value: value, enabled: enabled, sectionId: section, style: .blocks, updated: arguments.updateSystem)
        case let .tint(title, value, enabled):
            let arguments = arguments as! SkygramGlassArguments
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, value: value, enabled: enabled, sectionId: section, style: .blocks, updated: arguments.updateTint)
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: section)
        }
    }
}

/// Opt-in glass for the surfaces supported by NortGram.
public func skygramGlassSettingsController(context: AccountContext, searchID: Int? = nil) -> ViewController {
    var pushController: ((ViewController) -> Void)?
    var presentController: ((ViewController) -> Void)?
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
    let arguments = SkygramGlassArguments(context: context, update: { SkygramGlassSettings.inlineButtons = $0 }, updateTint: { SkygramGlassSettings.inlineButtonsTint = $0 }, updateMessages: { value in
        AyuGramSettings.shared.updateEffects { $0.glassBubbles = value }
    }, updateSystem: { SkygramGlassSettings.systemInlineButtons = $0 }, updateProfile: { SkygramGlassSettings.profilePills = $0 }, updateGifts: { SkygramGlassSettings.giftProgress = $0 }, openEffects: {
        pushController?(ayuGramEffectsController(context: context))
    }, openReplacement: {
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        let sheet = ActionSheetController(presentationData: data)
        let items: [ActionSheetItem] = SkygramGlassReplacement.allCases.map { mode in
            let title = skygramGlassReplacementTitle(mode, russian: russian)
            return ActionSheetButtonItem(title: (mode == SkygramGlassSettings.replacement ? "✓ " : "") + title, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                SkygramGlassSettings.replacement = mode
            })
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])])
        presentController?(sheet)
    })
    let signal = combineLatest(context.sharedContext.presentationData, changes)
    |> deliverOnMainQueue
    |> map { data, _ -> (ItemListControllerState, (ItemListNodeState, SkygramGlassArguments)) in
        let entries = skygramGlassEntries(data: data)
        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text("Liquid Glass"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        let list = ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks, initialScrollToItem: skygramSearchScroll(searchID, ids: entries.map { $0.stableId }), animateChanges: true)
        return (state, (list, arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    pushController = { [weak controller] next in
        (controller?.navigationController as? NavigationController)?.pushViewController(next)
    }
    presentController = { [weak controller] next in
        controller?.present(next, in: .window(.root))
    }
    return controller
}

private func skygramGlassReplacementTitle(_ mode: SkygramGlassReplacement, russian: Bool) -> String {
    switch mode {
    case .custom: return russian ? "Стекло" : "Glass"
    case .solid: return russian ? "Сплошной цвет" : "Solid color"
    case .blur: return russian ? "Размытие" : "Blur"
    }
}

private func skygramGlassEntries(data: PresentationData) -> [SkygramGlassEntry] {
    let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    let effects = AyuGramSettings.shared.effects
    var entries: [SkygramGlassEntry] = [
        .preview(data, effects.activeGlassBubbles, SkygramGlassSettings.replacement, SkygramGlassSettings.inlineButtons, effects.legacyGlassBubbles),
        .messages(title: russian ? "Сообщения" : "Messages", value: effects.glassBubbles, enabled: effects.enabled && !AyuLegacyUI.isEnabled),
        .effects(title: russian ? "Стиль и прозрачность" : "Style and transparency"),
        .profile(title: russian ? "Значки в профиле" : "Profile badges", value: SkygramGlassSettings.profilePills),
        .gifts(title: russian ? "Индикатор подарков" : "Gift progress indicator", value: SkygramGlassSettings.giftProgress),
        .inlineButtons(title: russian ? "Inline-кнопки" : "Inline buttons", value: SkygramGlassSettings.inlineButtons),
        .tint(title: russian ? "Тонирование" : "Tint", value: SkygramGlassSettings.inlineButtonsTint, enabled: SkygramGlassSettings.inlineButtons),
        .replacement(title: russian ? "Оформление кнопок и индикатора" : "Button and indicator appearance", value: skygramGlassReplacementTitle(SkygramGlassSettings.replacement, russian: russian)),
        .system(title: russian ? "Системное стекло кнопок" : "Native glass for buttons", value: SkygramGlassSettings.systemInlineButtons, enabled: SkygramGlassSettings.inlineButtons && SkygramGlassSettings.replacement == .custom)
    ]
    if #available(iOS 26.0, *), effects.activeGlassBubbles, !AyuLegacyUI.isEnabled {
        entries.append(.legacyMessages(title: russian ? "Прежнее стекло сообщений" : "Legacy message glass", value: effects.legacyGlassBubbles))
    }
    entries.append(.footer(text: russian ? "В iOS 26 и новее сообщения используют системное стекло. В прежнем варианте можно настроить размытие. При уменьшении прозрачности в iOS сообщения остаются непрозрачными." : "Messages use native glass on iOS 26 and later. The legacy style offers adjustable blur. Reduce Transparency keeps messages opaque."))
    return entries
}

func skygramGlassSearch(data: PresentationData) -> [SkygramSearchRow] {
    return skygramGlassEntries(data: data).compactMap { entry in
        let id = entry.stableId
        let title: String
        var detail = ""
        switch entry {
        case let .messages(name, _, _), let .effects(name), let .inlineButtons(name, _),
             let .tint(name, _, _), let .system(name, _, _), let .profile(name, _),
             let .gifts(name, _), let .replacement(name, _):
            title = name
            detail = "Liquid Glass"
        default: return nil
        }
        return SkygramSearchRow(title: title, detail: detail) { context in
            skygramGlassSettingsController(context: context, searchID: id)
        }
    }
}
