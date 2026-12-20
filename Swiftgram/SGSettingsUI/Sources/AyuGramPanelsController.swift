import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import TelegramUIPreferences
import PresentationDataUtils
import ItemListUI
import SGItemListUI
import PromptUI
import SGSimpleSettings
import SGStrings

private enum AyuPanelsSection: Int32 {
    case preview
    case tabs
    case look
    case size
    case reset
}

private enum AyuPanelsToggle: Equatable {
    case assistantTab, musicTab, titles, wide, search, hideBar, classicHighlight, preferJoin, liquidGlass, statusMenu, avatarLeading, quickLock, quickNotifications
}

private enum AyuPanelsSlider: Equatable {
    case height, lift, compactHeight, glassOpacity
}

private final class AyuPanelsArguments {
    let tapTab: (String) -> Void
    let toggle: (AyuPanelsToggle, Bool) -> Void
    let slide: (AyuPanelsSlider, Double) -> Void
    let reset: () -> Void

    init(tapTab: @escaping (String) -> Void, toggle: @escaping (AyuPanelsToggle, Bool) -> Void, slide: @escaping (AyuPanelsSlider, Double) -> Void, reset: @escaping () -> Void) {
        self.tapTab = tapTab
        self.toggle = toggle
        self.slide = slide
        self.reset = reset
    }
}

private enum AyuPanelsEntry: ItemListNodeEntry {
    case preview(id: Int, tabs: [AyuGramPanelsPreviewTab], showTitles: Bool, wide: Bool, search: Bool, hidden: Bool, height: Double, lift: Double, hint: String, hiddenText: String, compactHint: String?, layout: AyuGramTabBarLayoutSettings)
    case header(id: Int, section: AyuPanelsSection, text: String)
    case tab(id: Int, tabId: String, symbol: String, color: UIColor, title: String, label: String)
    case toggle(id: Int, key: AyuPanelsToggle, symbol: String, color: UIColor, title: String, subtitle: String, value: Bool, enabled: Bool)
    case slider(id: Int, key: AyuPanelsSlider, title: String, value: Double, range: ClosedRange<Double>, unit: String)
    case action(id: Int, title: String)
    case footer(id: Int, section: AyuPanelsSection, text: String)

    var section: ItemListSectionId {
        switch self {
        case .preview:
            return AyuPanelsSection.preview.rawValue
        case let .header(_, section, _), let .footer(_, section, _):
            return section.rawValue
        case .tab:
            return AyuPanelsSection.tabs.rawValue
        case .toggle:
            return AyuPanelsSection.look.rawValue
        case .slider:
            return AyuPanelsSection.size.rawValue
        case .action:
            return AyuPanelsSection.reset.rawValue
        }
    }

    var stableId: Int {
        switch self {
        case let .preview(id, _, _, _, _, _, _, _, _, _, _, _):
            return id
        case let .header(id, _, _), let .footer(id, _, _):
            return id
        case let .tab(id, _, _, _, _, _):
            return id
        case let .toggle(id, _, _, _, _, _, _, _):
            return id
        case let .slider(id, _, _, _, _, _):
            return id
        case let .action(id, _):
            return id
        }
    }

    static func ==(lhs: AyuPanelsEntry, rhs: AyuPanelsEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.preview(a0, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11), .preview(b0, b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11)):
            return a0 == b0 && a1 == b1 && a2 == b2 && a3 == b3 && a4 == b4 && a5 == b5 && a6 == b6 && a7 == b7 && a8 == b8 && a9 == b9 && a10 == b10 && a11 == b11
        case let (.header(a0, a1, a2), .header(b0, b1, b2)):
            return a0 == b0 && a1 == b1 && a2 == b2
        case let (.footer(a0, a1, a2), .footer(b0, b1, b2)):
            return a0 == b0 && a1 == b1 && a2 == b2
        case let (.tab(a0, a1, a2, a3, a4, a5), .tab(b0, b1, b2, b3, b4, b5)):
            return a0 == b0 && a1 == b1 && a2 == b2 && a3.isEqual(b3) && a4 == b4 && a5 == b5
        case let (.toggle(a0, a1, a2, a3, a4, a5, a6, a7), .toggle(b0, b1, b2, b3, b4, b5, b6, b7)):
            return a0 == b0 && a1 == b1 && a2 == b2 && a3.isEqual(b3) && a4 == b4 && a5 == b5 && a6 == b6 && a7 == b7
        case let (.slider(a0, a1, a2, a3, a4, a5), .slider(b0, b1, b2, b3, b4, b5)):
            return a0 == b0 && a1 == b1 && a2 == b2 && a3 == b3 && a4 == b4 && a5 == b5
        case let (.action(a0, a1), .action(b0, b1)):
            return a0 == b0 && a1 == b1
        default:
            return false
        }
    }

    static func <(lhs: AyuPanelsEntry, rhs: AyuPanelsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AyuPanelsArguments
        switch self {
        case let .preview(_, tabs, showTitles, wide, search, hidden, height, lift, hint, hiddenText, compactHint, layout):
            return AyuGramPanelsPreviewItem(data: presentationData, tabs: tabs, showTitles: showTitles, wide: wide, search: search, hidden: hidden, heightOffset: CGFloat(height), lift: CGFloat(lift), hint: hint, hiddenText: hiddenText, compactHint: compactHint, layout: layout, tapped: { id in
                arguments.tapTab(id)
            }, sectionId: self.section)
        case let .header(_, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .tab(_, tabId, symbol, color, title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, icon: ayuGramRowIcon(symbol, color: color), title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.tapTab(tabId)
            })
        case let .toggle(_, key, symbol, color, title, subtitle, value, enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, icon: ayuGramRowIcon(symbol, color: enabled ? color : AyuGramRowColor.gray), title: title, text: subtitle, value: value, enabled: enabled, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { value in
                arguments.toggle(key, value)
            })
        case let .slider(_, key, title, value, range, unit):
            return AyuGramPanelsSliderItem(data: presentationData, title: title, value: value, range: range, unit: unit, updated: { value in
                arguments.slide(key, value)
            }, sectionId: self.section)
        case let .action(_, title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, kind: .destructive, alignment: .center, sectionId: self.section, style: .blocks, action: {
                arguments.reset()
            })
        case let .footer(_, _, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

func ayuPanelsSymbol(_ id: String) -> String {
    switch id {
    case "ai":
        return "sparkles"
    case "music":
        return "music.note"
    case AyuGramTabBarLayout.contacts:
        return "person.crop.circle.fill"
    case AyuGramTabBarLayout.calls:
        return "phone.fill"
    case AyuGramTabBarLayout.chats:
        return "bubble.left.and.bubble.right.fill"
    case AyuGramTabBarLayout.news:
        return "newspaper.fill"
    default:
        return "gearshape.fill"
    }
}

func ayuPanelsColor(_ id: String) -> UIColor {
    switch id {
    case "ai":
        return AyuGramRowColor.indigo
    case "music":
        return AyuGramRowColor.purple
    case AyuGramTabBarLayout.contacts:
        return AyuGramRowColor.orange
    case AyuGramTabBarLayout.calls:
        return AyuGramRowColor.green
    case AyuGramTabBarLayout.chats:
        return AyuGramRowColor.blue
    case AyuGramTabBarLayout.news:
        return AyuGramRowColor.pink
    default:
        return AyuGramRowColor.gray
    }
}

private func ayuPanelsDefaultTitle(_ id: String, strings: PresentationStrings) -> String {
    switch id {
    case "ai":
        return "NortGram AI"
    case "music":
        return i18n("NortGram.Menu.Music", strings.baseLanguageCode)
    case AyuGramTabBarLayout.contacts:
        return strings.Contacts_Title
    case AyuGramTabBarLayout.calls:
        return strings.Calls_TabTitle
    case AyuGramTabBarLayout.chats:
        return strings.DialogList_Title
    case AyuGramTabBarLayout.news:
        return strings.News_Title
    default:
        return strings.Settings_Title
    }
}

private func ayuPanelsNewsShown() -> Bool {
    return !AyuGramTabBarLayout.settings.hideNews
}

func ayuPanelsIsVisible(_ id: String, calls: CallListSettings) -> Bool {
    switch id {
    case "ai":
        return NortGramAssistantPreferences.showTab
    case "music":
        return SkygramMusicPreferences.showTab
    case AyuGramTabBarLayout.contacts:
        return calls.showContactsTab
    case AyuGramTabBarLayout.news:
        return ayuPanelsNewsShown()
    case AyuGramTabBarLayout.calls:
        return calls.showTab
    default:
        return true
    }
}

func ayuPanelsPreviewTabs(strings: PresentationStrings) -> [AyuGramPanelsPreviewTab] {
    let layout = AyuGramTabBarLayout.settings
    // AI and Music follow Chats in TelegramRootController, outside the reorderable list.
    let order = layout.order.flatMap { $0 == AyuGramTabBarLayout.chats ? [$0, "ai", "music"] : [$0] }
    return order.map { id in
        AyuGramPanelsPreviewTab(id: id, title: layout.titles[id] ?? ayuPanelsDefaultTitle(id, strings: strings), symbol: ayuPanelsSymbol(id))
    }
}

private func ayuPanelsEntries(data: PresentationData, calls: CallListSettings) -> [AyuPanelsEntry] {
    let locale = data.strings.baseLanguageCode
    let s: (String) -> String = { i18n($0, locale) }
    let layout = AyuGramTabBarLayout.settings
    let simple = SGSimpleSettings.shared
    let title: (String) -> String = { id in
        layout.titles[id] ?? ayuPanelsDefaultTitle(id, strings: data.strings)
    }
    let visible = ayuPanelsPreviewTabs(strings: data.strings).filter { ayuPanelsIsVisible($0.id, calls: calls) }

    var entries: [AyuPanelsEntry] = []
    entries.append(.preview(id: 1, tabs: visible, showTitles: simple.showTabNames, wide: simple.wideTabBar, search: simple.tabBarSearchEnabled, hidden: simple.hideTabBar, height: layout.heightOffset, lift: layout.lift, hint: s("Ayu.Panels.Hint"), hiddenText: s("Ayu.Panels.HiddenBar"), compactHint: layout.liquidTabBar && !simple.hideTabBar ? s("Skygram.Panels.PreviewHint") : nil, layout: layout))

    entries.append(.header(id: 10, section: .tabs, text: s("Ayu.Panels.TabsHeader")))
    for (index, id) in layout.order.enumerated() {
        var label = ""
        if !ayuPanelsIsVisible(id, calls: calls) {
            label = s("Ayu.Panels.Hidden")
        } else if layout.titles[id] != nil {
            label = ayuPanelsDefaultTitle(id, strings: data.strings)
        }
        entries.append(.tab(id: 11 + index, tabId: id, symbol: ayuPanelsSymbol(id), color: ayuPanelsIsVisible(id, calls: calls) ? ayuPanelsColor(id) : AyuGramRowColor.gray, title: title(id), label: label))
    }
    entries.append(.footer(id: 19, section: .tabs, text: s("Ayu.Panels.TabsFooter")))

    entries.append(.header(id: 20, section: .look, text: s("Ayu.Panels.LookHeader")))
    entries.append(.toggle(id: 21, key: .assistantTab, symbol: "sparkles", color: AyuGramRowColor.indigo, title: locale.hasPrefix("ru") ? "Вкладка ИИ" : "AI tab", subtitle: "", value: NortGramAssistantPreferences.showTab, enabled: true))
    entries.append(.toggle(id: 22, key: .musicTab, symbol: "music.note", color: AyuGramRowColor.pink, title: locale.hasPrefix("ru") ? "Вкладка «Музыка»" : "Music tab", subtitle: "", value: SkygramMusicPreferences.showTab, enabled: true))
    entries.append(.toggle(id: 23, key: .titles, symbol: "textformat", color: AyuGramRowColor.indigo, title: s("Ayu.Panels.Titles"), subtitle: s("Ayu.Panels.TitlesInfo"), value: simple.showTabNames, enabled: !simple.hideTabBar))
    entries.append(.toggle(id: 24, key: .wide, symbol: "arrow.left.and.right", color: AyuGramRowColor.teal, title: s("Ayu.Panels.Wide"), subtitle: s("Ayu.Panels.WideInfo"), value: simple.wideTabBar, enabled: !simple.hideTabBar))
    entries.append(.toggle(id: 25, key: .search, symbol: "magnifyingglass", color: AyuGramRowColor.blue, title: s("Ayu.Panels.Search"), subtitle: s("Ayu.Panels.SearchInfo"), value: simple.tabBarSearchEnabled, enabled: !simple.hideTabBar))
    let russianPanels = locale.lowercased().hasPrefix("ru")
    entries.append(.toggle(id: 26, key: .preferJoin, symbol: "plus.circle.fill", color: AyuGramRowColor.blue, title: s("Skygram.Panels.PreferJoin"), subtitle: s("Skygram.Panels.PreferJoinInfo"), value: layout.preferChannelJoin, enabled: true))
    entries.append(.toggle(id: 27, key: .classicHighlight, symbol: "rectangle.bottomthird.inset.filled", color: AyuGramRowColor.purple, title: russianPanels ? "Выделять активную вкладку" : "Highlight the active tab", subtitle: russianPanels ? "Подложка под выбранной вкладкой в классическом интерфейсе." : "A backdrop under the selected tab in the classic interface.", value: SkygramInterfacePreferences.classicTabHighlight, enabled: !simple.hideTabBar))
    entries.append(.toggle(id: 28, key: .hideBar, symbol: "eye.slash.fill", color: AyuGramRowColor.red, title: s("Ayu.Panels.HideBar"), subtitle: s("Ayu.Panels.HideBarInfo"), value: simple.hideTabBar, enabled: true))
    entries.append(.toggle(id: 29, key: .liquidGlass, symbol: "circle.hexagongrid.fill", color: AyuGramRowColor.teal, title: s("Skygram.Panels.LiquidBar"), subtitle: s("Skygram.Panels.LiquidBarInfo"), value: layout.liquidTabBar, enabled: true))
    entries.append(.toggle(id: 30, key: .statusMenu, symbol: "person.crop.circle", color: AyuGramRowColor.teal, title: russianPanels ? "Панель статусов Kites" : "Kites status bar", subtitle: russianPanels ? "Вместо быстрых действий. Статус виден только вам и не меняет онлайн или уведомления Telegram." : "Replaces quick actions. Only you see this status. Telegram presence and notifications stay unchanged.", value: layout.statusMenu, enabled: layout.liquidTabBar))

    if layout.liquidTabBar {
        entries.append(.toggle(id: 31, key: .avatarLeading, symbol: "person.crop.circle", color: AyuGramRowColor.blue, title: russianPanels ? "Аватар слева" : "Avatar on the left", subtitle: russianPanels ? "В сжатой панели и возле вкладок Kites." : "In the compact bar and next to Kites tabs.", value: layout.avatarLeading, enabled: true))
    }
    if layout.liquidTabBar && !layout.statusMenu {
        entries.append(.toggle(id: 32, key: .quickLock, symbol: "lock", color: AyuGramRowColor.indigo, title: russianPanels ? "Блокировка в быстрых действиях" : "Quick lock shortcut", subtitle: russianPanels ? "Показывать пункт «Заблокировать»." : "Show the Lock app action.", value: layout.showQuickLock, enabled: true))
        entries.append(.toggle(id: 33, key: .quickNotifications, symbol: "bell", color: AyuGramRowColor.orange, title: russianPanels ? "Уведомления в быстрых действиях" : "Notifications shortcut", subtitle: russianPanels ? "Показывать переход к настройкам звука." : "Show the notification settings action.", value: layout.showQuickNotifications, enabled: true))
    }
    entries.append(.header(id: 34, section: .size, text: s("Ayu.Panels.SizeHeader")))
    entries.append(.slider(id: 35, key: .height, title: s("Ayu.Panels.Height"), value: layout.heightOffset, range: AyuGramTabBarLayout.heightRange, unit: s("Ayu.Panels.Unit")))
    entries.append(.slider(id: 36, key: .lift, title: s("Ayu.Panels.Lift"), value: layout.lift, range: AyuGramTabBarLayout.liftRange, unit: s("Ayu.Panels.Unit")))
    if layout.liquidTabBar {
        entries.append(.slider(id: 37, key: .compactHeight, title: russianPanels ? "Высота капсулы" : "Compact height", value: layout.compactHeight, range: 44 ... 60, unit: s("Ayu.Panels.Unit")))
        entries.append(.slider(id: 38, key: .glassOpacity, title: russianPanels ? "Плотность стекла" : "Glass opacity", value: layout.glassOpacity, range: 35 ... 100, unit: "%"))
    }
    entries.append(.footer(id: 39, section: .size, text: s("Ayu.Panels.SizeFooter")))

    if NortGramAssistantPreferences.showTab || !layout.isDefault || simple.hideTabBar || simple.wideTabBar || !simple.showTabNames || !calls.showContactsTab || !calls.showTab || !SkygramMusicPreferences.showTab || !simple.tabBarSearchEnabled || !SkygramInterfacePreferences.classicTabHighlight {
        entries.append(.action(id: 41, title: s("Ayu.Panels.Reset")))
    }
    return entries
}

func ayuPanelsChangesSignal() -> Signal<Int, NoError> {
    return Signal { subscriber in
        var version = 0
        subscriber.putNext(version)
        let observer = NotificationCenter.default.addObserver(forName: AyuGramTabBarLayout.didChange, object: nil, queue: .main, using: { _ in
            version += 1
            subscriber.putNext(version)
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

public func ayuGramPanelsController(context: AccountContext, searchID: Int? = nil) -> ViewController {
    var presentImpl: ((ViewController) -> Void)?
    let accountManager = context.sharedContext.accountManager
    let callSettingsPromise = Promise<CallListSettings>(CallListSettings.defaultSettings)
    callSettingsPromise.set(accountManager.sharedData(keys: [ApplicationSpecificSharedDataKeys.callListSettings])
    |> map { sharedData -> CallListSettings in
        return sharedData.entries[ApplicationSpecificSharedDataKeys.callListSettings]?.get(CallListSettings.self) ?? CallListSettings.defaultSettings
    })
    var currentCalls = CallListSettings.defaultSettings
    let callsDisposable = (callSettingsPromise.get() |> deliverOnMainQueue).startStrict(next: { value in
        currentCalls = value
    })

    let setVisible: (String, Bool) -> Void = { id, value in
        let _ = updateCallListSettingsInteractively(accountManager: accountManager, { settings in
            if id == AyuGramTabBarLayout.contacts {
                return settings.withUpdatedShowContactsTab(value)
            }
            return settings.withUpdatedShowTab(value)
        }).startStandalone()
    }

    let rename: (String) -> Void = { id in
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        let current = AyuGramTabBarLayout.settings.titles[id] ?? ayuPanelsDefaultTitle(id, strings: data.strings)
        presentImpl?(promptController(context: context, text: i18n("Ayu.Panels.RenamePrompt", locale), value: current, placeholder: ayuPanelsDefaultTitle(id, strings: data.strings), characterLimit: AyuGramTabBarLayout.titleLimit, apply: { value in
            guard let value else {
                return
            }
            let trimmed = AyuGramTabBarLayout.cleanTitle(value)
            AyuGramTabBarLayout.update { settings in
                if trimmed.isEmpty || trimmed == ayuPanelsDefaultTitle(id, strings: data.strings) {
                    settings.titles.removeValue(forKey: id)
                } else {
                    settings.titles[id] = trimmed
                }
            }
        }))
    }

    let arguments = AyuPanelsArguments(tapTab: { id in
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        if id == "ai" || id == "music" {
            let sheet = ActionSheetController(presentationData: data)
            sheet.setItemGroups([
                ActionSheetItemGroup(items: [
                    ActionSheetTextItem(title: ayuPanelsDefaultTitle(id, strings: data.strings)),
                    ActionSheetButtonItem(title: i18n("Ayu.Panels.HideTab", locale), color: .destructive, action: { [weak sheet] in
                        sheet?.dismissAnimated()
                        if id == "ai" { NortGramAssistantPreferences.showTab = false }
                        else { SkygramMusicPreferences.showTab = false }
                    })
                ]),
                ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak sheet] in sheet?.dismissAnimated() })])
            ])
            presentImpl?(sheet)
            return
        }
        let order = AyuGramTabBarLayout.settings.order
        guard let index = order.firstIndex(of: id) else {
            return
        }
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = []
        items.append(ActionSheetTextItem(title: AyuGramTabBarLayout.settings.titles[id] ?? ayuPanelsDefaultTitle(id, strings: data.strings)))
        items.append(ActionSheetButtonItem(title: i18n("Ayu.Panels.Rename", locale), action: { [weak sheet] in
            sheet?.dismissAnimated()
            rename(id)
        }))
        if index > 0 {
            items.append(ActionSheetButtonItem(title: i18n("Ayu.Panels.MoveLeft", locale), action: { [weak sheet] in
                sheet?.dismissAnimated()
                AyuGramTabBarLayout.update { settings in
                    settings.order.swapAt(index, index - 1)
                }
            }))
        }
        if index < order.count - 1 {
            items.append(ActionSheetButtonItem(title: i18n("Ayu.Panels.MoveRight", locale), action: { [weak sheet] in
                sheet?.dismissAnimated()
                AyuGramTabBarLayout.update { settings in
                    settings.order.swapAt(index, index + 1)
                }
            }))
        }
        if id == AyuGramTabBarLayout.news {
            let hidden = AyuGramTabBarLayout.settings.hideNews
            items.append(ActionSheetButtonItem(title: i18n(hidden ? "Ayu.Panels.ShowTab" : "Ayu.Panels.HideTab", locale), color: hidden ? .accent : .destructive, action: { [weak sheet] in
                sheet?.dismissAnimated()
                AyuGramTabBarLayout.update { settings in
                    settings.hideNews = !hidden
                }
            }))
        }
        if id == AyuGramTabBarLayout.contacts || id == AyuGramTabBarLayout.calls {
            let visible = id == AyuGramTabBarLayout.contacts ? currentCalls.showContactsTab : ayuPanelsIsVisible(id, calls: currentCalls)
            items.append(ActionSheetButtonItem(title: i18n(visible ? "Ayu.Panels.HideTab" : "Ayu.Panels.ShowTab", locale), color: visible ? .destructive : .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                setVisible(id, !visible)
            }))
        }
        if AyuGramTabBarLayout.settings.titles[id] != nil {
            items.append(ActionSheetButtonItem(title: i18n("Ayu.Panels.ResetName", locale), color: .destructive, action: { [weak sheet] in
                sheet?.dismissAnimated()
                AyuGramTabBarLayout.update { settings in
                    settings.titles.removeValue(forKey: id)
                }
            }))
        }
        sheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak sheet] in
                sheet?.dismissAnimated()
            })])
        ])
        presentImpl?(sheet)
    }, toggle: { key, value in
        switch key {
        case .assistantTab:
            NortGramAssistantPreferences.showTab = value
        case .musicTab:
            SkygramMusicPreferences.showTab = value
            return
        case .titles:
            SGSimpleSettings.shared.showTabNames = value
        case .wide:
            SGSimpleSettings.shared.wideTabBar = value
        case .search:
            SGSimpleSettings.shared.tabBarSearchEnabled = value
        case .hideBar:
            SGSimpleSettings.shared.hideTabBar = value
        case .preferJoin:
            AyuGramTabBarLayout.update { $0.preferChannelJoin = value }
            return
        case .classicHighlight:
            SkygramInterfacePreferences.classicTabHighlight = value
        case .avatarLeading:
            AyuGramTabBarLayout.update { $0.avatarLeading = value }
            return
        case .quickLock:
            AyuGramTabBarLayout.update { $0.showQuickLock = value }
            return
        case .quickNotifications:
            AyuGramTabBarLayout.update { $0.showQuickNotifications = value }
            return
        case .statusMenu:
            AyuGramTabBarLayout.update { $0.statusMenu = value }
            return
        case .liquidGlass:
            AyuGramTabBarLayout.update { $0.liquidTabBar = value }
            return
        }
        AyuGramTabBarLayout.notifyChanged()
    }, slide: { key, value in
        AyuGramTabBarLayout.update { settings in
            switch key {
            case .compactHeight: settings.compactHeight = max(44, min(60, value))
            case .glassOpacity: settings.glassOpacity = max(35, min(100, value))
            case .height:
                settings.heightOffset = value
            case .lift:
                settings.lift = value
            }
        }
    }, reset: {
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        presentImpl?(textAlertController(context: context, title: i18n("Ayu.Panels.Reset", locale), text: i18n("Ayu.Panels.ResetConfirm", locale), actions: [
            TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: i18n("Ayu.Panels.ResetAction", locale), action: {
                SGSimpleSettings.shared.showTabNames = true
                SGSimpleSettings.shared.wideTabBar = false
                SGSimpleSettings.shared.hideTabBar = false
                SGSimpleSettings.shared.tabBarSearchEnabled = true
                SkygramInterfacePreferences.classicTabHighlight = true
                if NortGramAssistantPreferences.showTab { NortGramAssistantPreferences.showTab = false }
                if !SkygramMusicPreferences.showTab { SkygramMusicPreferences.showTab = true }
                let layoutWasDefault = AyuGramTabBarLayout.settings.isDefault
                AyuGramTabBarLayout.reset()
                if layoutWasDefault { AyuGramTabBarLayout.notifyChanged() }
                let _ = updateCallListSettingsInteractively(accountManager: accountManager, { _ in
                    return CallListSettings.defaultSettings
                }).startStandalone()
            })
        ]))
    })

    let signal = combineLatest(context.sharedContext.presentationData, callSettingsPromise.get(), ayuPanelsChangesSignal())
    |> deliverOnMainQueue
    |> map { data, calls, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let locale = data.strings.baseLanguageCode
        let entries = ayuPanelsEntries(data: data, calls: calls)
        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text(i18n("Ayu.Panels.Title", locale)), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks, initialScrollToItem: skygramSearchScroll(searchID, ids: entries.map { $0.stableId }), animateChanges: true), arguments))
    }
    |> afterDisposed {
        callsDisposable.dispose()
    }
    let controller = ItemListController(context: context, state: signal)
    presentImpl = { [weak controller] next in
        controller?.present(next, in: .window(.root))
    }
    return controller
}

func skygramPanelsSearch(data: PresentationData) -> [SkygramSearchRow] {
    return ayuPanelsEntries(data: data, calls: CallListSettings.defaultSettings).compactMap { entry in
        let id = entry.stableId
        let title: String
        var detail = ""
        switch entry {
        case let .toggle(_, _, _, _, name, subtitle, _, _):
            title = name
            detail = subtitle
        case let .slider(_, _, name, _, _, _):
            title = name
        default: return nil
        }
        return SkygramSearchRow(title: title, detail: detail) { context in
            ayuGramPanelsController(context: context, searchID: id)
        }
    }
}
