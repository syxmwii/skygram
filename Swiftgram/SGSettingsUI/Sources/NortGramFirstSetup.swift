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
import SGSimpleSettings
import SGStrings
import TextFormat

private enum SetupPage: Int {
    case tabs, style, guide
}

private final class SetupActions {
    let context: AccountContext
    let page = ValuePromise<SetupPage>(.tabs)
    weak var controller: ItemListController?

    init(context: AccountContext) {
        self.context = context
    }

    func show(_ step: SetupPage) {
        page.set(step)
        controller?.scrollToTop?()
    }

    func setTab(_ id: String, visible: Bool) {
        switch id {
        case AyuGramTabBarLayout.contacts, AyuGramTabBarLayout.calls:
            let _ = updateCallListSettingsInteractively(accountManager: context.sharedContext.accountManager, { settings in
                id == AyuGramTabBarLayout.contacts ? settings.withUpdatedShowContactsTab(visible) : settings.withUpdatedShowTab(visible)
            }).startStandalone()
        case AyuGramTabBarLayout.news:
            AyuGramTabBarLayout.update { $0.hideNews = !visible }
        case "ai":
            NortGramAssistantPreferences.showTab = visible
        case "music":
            SkygramMusicPreferences.showTab = visible
        default:
            break // Chats and Settings must stay reachable.
        }
    }
}

private struct SetupEntry: ItemListNodeEntry {
    enum Content: Equatable {
        case tabs([AyuGramPanelsPreviewTab], String)
        case toggle(String, String, Bool)
        case badges(String, Bool)
        case preview(PresentationData, DesignStyle)
        case style(DesignStyle, String, Bool)
        case note(String)
        case tip(String, String)
        case finish(String)
    }

    let stableId: Int
    let section: ItemListSectionId
    let content: Content

    init(_ id: Int, _ section: ItemListSectionId, _ content: Content) {
        self.stableId = id
        self.section = section
        self.content = content
    }

    static func < (lhs: SetupEntry, rhs: SetupEntry) -> Bool { lhs.stableId < rhs.stableId }

    func item(presentationData data: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let actions = arguments as! SetupActions
        switch content {
        case let .tabs(tabs, hint):
            let prefs = SGSimpleSettings.shared
            let layout = AyuGramTabBarLayout.settings
            return AyuGramPanelsPreviewItem(data: data, tabs: tabs, showTitles: prefs.showTabNames, wide: prefs.wideTabBar, search: prefs.tabBarSearchEnabled, hidden: false, heightOffset: CGFloat(layout.heightOffset), lift: CGFloat(layout.lift), hint: hint, hiddenText: "", compactHint: nil, layout: layout, tapped: { id in
                actions.setTab(id, visible: false)
            }, sectionId: section)
        case let .toggle(id, title, enabled):
            let icon = ayuGramRowIcon(ayuPanelsSymbol(id), color: ayuPanelsColor(id))
            return ItemListSwitchItem(presentationData: data, systemStyle: skygramSettingsListStyle, icon: icon, title: title, value: enabled, maximumNumberOfLines: 0, sectionId: section, style: .blocks, updated: { actions.setTab(id, visible: $0) })
        case let .badges(title, enabled):
            return ItemListSwitchItem(presentationData: data, systemStyle: skygramSettingsListStyle, icon: ayuGramRowIcon("checkmark.seal", color: .systemBlue), title: title, value: enabled, maximumNumberOfLines: 0, sectionId: section, style: .blocks, updated: { enabled in
                guard !actions.context.account.testingEnvironment else { return }
                SkygramChatFeature.nortBadges.enabled = enabled
                NortGramProfileService.membership(actions.context.account.peerId.id._internalGetInt64Value(), enabled: enabled, force: true)
                actions.page.set(.guide)
            })
        case let .preview(presentation, _):
            return AyuGramConversationPreviewItem(context: actions.context, data: data, settings: AyuGramAppearance.shared.effectiveSettings(for: .conversation), sectionId: section, previewData: presentation, previewDark: presentation.theme.overallDarkAppearance)
        case let .style(style, title, checked):
            return ItemListCheckboxItem(presentationData: data, systemStyle: skygramSettingsListStyle, title: title, style: .right, checked: checked, zeroSeparatorInsets: false, sectionId: section, action: {
                guard DesignStyle.current != style else { return }
                skygramApplyDesignStyle(style, context: actions.context)
                actions.page.set(.style)
            })
        case let .note(text):
            return ItemListTextItem(presentationData: data, text: .plain(text), sectionId: section, textSize: .larger)
        case let .tip(label, text):
            return ItemListTextWithLabelItem(presentationData: data, label: label, text: text, style: .blocks, labelColor: .accent, enabledEntityTypes: [], multiline: true, sectionId: section, action: nil)
        case let .finish(title):
            return ItemListActionItem(presentationData: data, systemStyle: skygramSettingsListStyle, title: title, kind: .generic, alignment: .center, sectionId: section, style: .blocks, action: { actions.controller?.dismiss() })
        }
    }
}

private func setupEntries(page: SetupPage, data: PresentationData, calls: CallListSettings, testing: Bool) -> [SetupEntry] {
    let locale = data.strings.baseLanguageCode
    let ru = locale.hasPrefix("ru")
    switch page {
    case .tabs:
        let tabs = ayuPanelsPreviewTabs(strings: data.strings)
        let visible = tabs.filter { ayuPanelsIsVisible($0.id, calls: calls) }
        let hint = ru ? "Нажмите на вкладку, чтобы скрыть её" : "Tap a tab to hide it"
        var entries = [SetupEntry(0, 0, .tabs(visible, hint))]
        for (index, tab) in tabs.enumerated() where tab.id != AyuGramTabBarLayout.chats && tab.id != AyuGramTabBarLayout.settingsTab {
            entries.append(SetupEntry(index + 1, 1, .toggle(tab.id, tab.title, visible.contains(tab))))
        }
        entries.append(SetupEntry(10, 1, .note(ru ? "Чаты и настройки всегда остаются на панели. Вкладки можно вернуть в любое время." : "Chats and Settings always stay on the bar. You can restore other tabs at any time.")))
        return entries
    case .style:
        let current = DesignStyle.current
        var entries = [SetupEntry(20, 2, .preview(data, current))]
        let styles = [DesignStyle.classic] + DesignStyle.allCases.filter { $0 != .classic }
        for (index, style) in styles.enumerated() {
            let title = style == .classic && ru ? "Классический Telegram" : style.title
            entries.append(SetupEntry(21 + index, 3, .style(style, title, style == current)))
        }
        return entries
    case .guide:
        var entries = [
            SetupEntry(40, 4, .note(ru ? "Откройте «Настройки» → NortGram. Поиск вверху поможет найти любую из этих функций." : "Open Settings → NortGram. Use the search button at the top to find these features.")),
            SetupEntry(41, 5, .tip(i18n("Skygram.Appearance.Title", locale), ru ? "В «Панелях» можно переставить вкладки, а в «Стиле интерфейса» — настроить цвета и форму сообщений." : "Reorder tabs in Panels or choose a new look in Interface style.")),
            SetupEntry(42, 5, .tip(i18n("NortGram.Menu.Chats", locale), ru ? "Создайте локальную папку или посмотрите итоги общения." : "Create a local folder or review your chat statistics.")),
            SetupEntry(43, 5, .tip(i18n("Ayu.AISection", locale), ru ? "Откройте NortGram AI или выберите своего провайдера." : "Open NortGram AI or select your own provider.")),
            SetupEntry(44, 5, .tip(i18n("Ayu.Page.Privacy", locale), ru ? "Выберите, кому показывать прочтение и набор текста." : "Choose who can see read receipts and typing indicators.")),
        ]
        if !testing {
            entries.append(SetupEntry(45, 6, .badges(ru ? "Показывать бейджи NortGram" : "Show NortGram badges", SkygramChatFeature.nortBadges.enabled)))
            entries.append(SetupEntry(46, 6, .note(ru ? "Ваш бейдж появится автоматически. Сервисы NortGram получат ID вашего аккаунта и ID открытых чатов и профилей для проверки значков. Отключить можно в разделе «Поддержка и обновления»." : "Your badge appears automatically. NortGram services receive your account ID and IDs of opened chats and profiles for badge lookups. Turn this off in Support.")))
        }
        entries.append(SetupEntry(47, 7, .finish(ru ? "Открыть чаты" : "Open chats")))
        return entries
    }
}

public func nortGramFirstSetupController(context: AccountContext) -> ViewController {
    let actions = SetupActions(context: context)
    let calls = context.sharedContext.accountManager.sharedData(keys: [ApplicationSpecificSharedDataKeys.callListSettings])
    |> map { sharedData -> CallListSettings in
        sharedData.entries[ApplicationSpecificSharedDataKeys.callListSettings]?.get(CallListSettings.self) ?? .defaultSettings
    }
    let state = combineLatest(context.sharedContext.presentationData, calls, ayuPanelsChangesSignal(), actions.page.get())
    |> deliverOnMainQueue
    |> map { data, calls, _, page -> (ItemListControllerState, (ItemListNodeState, SetupActions)) in
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        let title: String
        switch page {
        case .tabs: title = ru ? "Вкладки" : "Tabs"
        case .style: title = ru ? "Оформление" : "Appearance"
        case .guide: title = ru ? "Где что найти" : "Quick tour"
        }
        let left = ItemListNavigationButton(content: .text(page == .tabs ? (ru ? "Пропустить" : "Skip") : data.strings.Common_Back), style: .regular, enabled: true, action: {
            switch page {
            case .tabs: actions.controller?.dismiss()
            case .style: actions.show(.tabs)
            case .guide: actions.show(.style)
            }
        })
        let right = ItemListNavigationButton(content: .text(page == .guide ? data.strings.Common_Done : (ru ? "Далее" : "Next")), style: .bold, enabled: true, action: {
            switch page {
            case .tabs: actions.show(.style)
            case .style: actions.show(.guide)
            case .guide: actions.controller?.dismiss()
            }
        })
        let presentation = ItemListPresentationData(data)
        let navigation = ItemListControllerState(presentationData: presentation, title: .textWithSubtitle(title, "NortGram · \(page.rawValue + 1)/3"), leftNavigationButton: left, rightNavigationButton: right, backNavigationButton: nil)
        let rows = setupEntries(page: page, data: data, calls: calls, testing: context.account.testingEnvironment)
        return (navigation, (ItemListNodeState(presentationData: presentation, entries: rows, style: .blocks, animateChanges: false), actions))
    }
    let controller = ItemListController(context: context, state: state)
    actions.controller = controller
    controller.didAppear = { _ in NortGramSetupState.didPresent() }
    return controller
}
