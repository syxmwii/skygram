import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import AccountContext
import UndoUI
import SGSimpleSettings
import SGStrings

private func skygramStorageCategory(_ category: SkygramCacheCleanupCategory) -> StorageUsageStats.CategoryKey {
    switch category {
    case .photos:
        return .photos
    case .videos:
        return .videos
    case .files:
        return .files
    case .music:
        return .music
    case .stickers:
        return .stickers
    case .avatars:
        return .avatars
    case .stories:
        return .stories
    case .misc:
        return .misc
    }
}

private func skygramCacheCleanupCategoriesMenu(context: AccountContext, present: @escaping (ViewController) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    let sheet = ActionSheetController(presentationData: data)
    var items: [ActionSheetItem] = []
    items.append(ActionSheetTextItem(title: russian ? "Отметьте, что удалять из кэша устройства." : "Choose what to remove from the device cache."))
    for category in SkygramCacheCleanupCategory.allCases {
        let enabled = SkygramCacheCleanupSettings.isEnabled(category)
        items.append(ActionSheetButtonItem(title: (enabled ? "✓ " : "") + SkygramCacheCleanupCategory.title(category, russian: russian), color: .accent, action: { [weak sheet] in
            sheet?.dismissAnimated()
            SkygramCacheCleanupSettings.setCategory(category, enabled: !enabled)
            skygramCacheCleanupCategoriesMenu(context: context, present: present)
        }))
    }
    sheet.setItemGroups([
        ActionSheetItemGroup(items: items),
        ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Done, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])
    ])
    present(sheet)
}

private func skygramPerformCacheCleanup(context: AccountContext, categories: [SkygramCacheCleanupCategory], present: @escaping (ViewController) -> Void) {
    let mapped = categories.map(skygramStorageCategory)
    guard !mapped.isEmpty else {
        return
    }
    let russian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    SkygramCacheCleanupSettings.markRun()
    let _ = (context.engine.resources.clearStorage(peerId: nil, categories: mapped, includeMessages: [], excludeMessages: [])
    |> deliverOnMainQueue).start(completed: {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        present(UndoOverlayController(presentationData: presentationData, content: .succeed(text: russian ? "Кэш очищен" : "Cache cleared", timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return false }))
    })
}

private func skygramRunCacheCleanup(context: AccountContext, present: @escaping (ViewController) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    let categories = SkygramCacheCleanupSettings.categories
    guard !categories.isEmpty else {
        present(textAlertController(context: context, title: nil, text: russian ? "Ни одна категория не выбрана. Отметьте, что очищать." : "Nothing is selected. Choose what to clear.", actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]))
        return
    }
    let names = categories.map { SkygramCacheCleanupCategory.title($0, russian: russian) }.joined(separator: ", ")
    let text = russian
        ? "Будут удалены только файлы из кэша устройства: \(names). Сообщения и медиа в облаке останутся на месте."
        : "Only files in the device cache will be removed: \(names). Messages and cloud media stay untouched."
    present(textAlertController(context: context, title: russian ? "Очистить кэш?" : "Clear cache?", text: text, actions: [
        TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
        TextAlertAction(type: .destructiveAction, title: russian ? "Очистить" : "Clear", action: {
            skygramPerformCacheCleanup(context: context, categories: categories, present: present)
        })
    ], actionLayout: .vertical))
}

func skygramCacheCleanupMenu(context: AccountContext, present: @escaping (ViewController) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    let sheet = ActionSheetController(presentationData: data)
    var items: [ActionSheetItem] = []
    items.append(ActionSheetTextItem(title: russian
        ? "Кэш чистится автоматически при запуске приложения, когда прошёл выбранный срок."
        : "The cache is swept when the app opens after the chosen period has passed."))
    for interval in SkygramCacheCleanupInterval.allCases {
        let selected = SkygramCacheCleanupSettings.interval == interval
        items.append(ActionSheetButtonItem(title: (selected ? "✓ " : "") + SkygramCacheCleanupInterval.title(interval, russian: russian), color: .accent, action: { [weak sheet] in
            sheet?.dismissAnimated()
            SkygramCacheCleanupSettings.interval = interval
        }))
    }
    let selectedCount = SkygramCacheCleanupSettings.categories.count
    items.append(ActionSheetButtonItem(title: (russian ? "Что очищать" : "What to clear") + " · \(selectedCount)", color: .accent, action: { [weak sheet] in
        sheet?.dismissAnimated()
        skygramCacheCleanupCategoriesMenu(context: context, present: present)
    }))
    items.append(ActionSheetButtonItem(title: russian ? "Очистить сейчас" : "Clear now", color: .destructive, action: { [weak sheet] in
        sheet?.dismissAnimated()
        skygramRunCacheCleanup(context: context, present: present)
    }))
    sheet.setItemGroups([
        ActionSheetItemGroup(items: items),
        ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])
    ])
    present(sheet)
}
