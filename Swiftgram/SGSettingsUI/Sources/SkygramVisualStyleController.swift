import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import ItemListUI
import SGItemListUI
import SGSimpleSettings

private func designTitle(_ style: DesignStyle, russian: Bool) -> String {
    switch style {
    case .telegramX: return "Telegram X"
    case .materialExpressive:
        return "Material Expressive"
    case .nothing:
        return "Nothing OS"
    case .iMessage:
        return "iMessage"
    case .classic:
        return russian ? "Классический Telegram" : "Classic Telegram"
    }
}

private func styledSurface(for part: SkygramDesignPart) -> SkygramStyledSurface? {
    switch part {
    case .menu: return .menu
    case .reactions: return .reaction
    case .navigation: return .navigation
    case .chatTitle: return .title
    default: return nil
    }
}

private final class StyleArguments {
    var legacy: ((Bool) -> Void)?
    var menu: ((Int) -> Void)?
    let context: AccountContext
    var choosePart: ((SkygramDesignPart, String) -> Void)?
    let select: (DesignStyle) -> Void
    let selectSeed: (Int) -> Void
    let togglePreview: () -> Void
    let selectShape: (SkygramBubbleShape) -> Void
    let setBrightness: (Int32) -> Void
    let setSaturation: (Int32) -> Void

    init(context: AccountContext, select: @escaping (DesignStyle) -> Void, selectSeed: @escaping (Int) -> Void, togglePreview: @escaping () -> Void, selectShape: @escaping (SkygramBubbleShape) -> Void, setBrightness: @escaping (Int32) -> Void, setSaturation: @escaping (Int32) -> Void) {
        self.context = context
        self.select = select
        self.selectSeed = selectSeed
        self.togglePreview = togglePreview
        self.selectShape = selectShape
        self.setBrightness = setBrightness
        self.setSaturation = setSaturation
    }
}

private enum StyleEntry: ItemListNodeEntry {
    case preview(PresentationData, Bool, SkygramBubbleShape, Int, Int32, Int32, [Int32])
    case detail(Int, SkygramDetail, String, Bool)
    case motion(Int, SkygramDetail, Int32)
    case menu(Int, String)
    case restoreMotion(String)
    case treatment(Int, String, Bool)
    case constructor(String, Bool)
    case surface(Int, SkygramDesignPart, String, String)
    case reset(String)
    case roundnessToggle(String, Bool)
    case roundness(Int32)
    case cardToggle(String, Bool)
    case cardRadius(Int32)
    case option(Int, DesignStyle, String, Bool)
    case previewMode(String)
    case seed(Int, String, Bool)
    case adjustmentLabel(Int, String)
    case adjustment(Int, Int32, Bool)
    case shape(Int, SkygramBubbleShape, String, Bool)
    case footer(String)

    var section: ItemListSectionId {
        switch self.stableId {
        case 0: return 0
        case 1...10: return 1
        case 11...29: return 2
        case 30...49: return 3
        case 50...68: return 4
        case 69...79: return 5
        case 80...99: return 6
        default: return Int32(self.stableId / 10)
        }
    }
    var stableId: Int {
        switch self {
        case let .detail(id, _, _, _), let .motion(id, _, _): return id
        case let .menu(id, _): return id
        case .restoreMotion: return 99
        case let .treatment(id, _, _): return id
        case .constructor: return 50
        case let .surface(index, _, _, _): return 51 + index
        case .roundnessToggle: return 62
        case .roundness: return 63
        case .cardToggle: return 64
        case .cardRadius: return 65
        case .reset: return 66
        case .preview:
            return 0
        case let .option(id, _, _, _):
            return id
        case .previewMode:
            return 10
        case let .seed(index, _, _):
            return 11 + index
        case let .adjustmentLabel(id, _), let .adjustment(id, _, _):
            return id
        case let .shape(index, _, _, _):
            return 30 + index
        case .footer:
            return 40
        }
    }
    static func < (lhs: StyleEntry, rhs: StyleEntry) -> Bool { return lhs.stableId < rhs.stableId }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        switch self {
        case let .detail(_, key, title, enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, value: enabled, maximumNumberOfLines: 0, sectionId: section, style: .blocks, updated: { key.enabled = $0 })
        case let .motion(_, key, value):
            return SliderPercentageItem(theme: presentationData.theme, strings: presentationData.strings, value: value, sectionId: section, systemStyle: skygramSettingsListStyle, updated: { key.amount = $0 })
        case let .menu(id, title):
            let actions = arguments as! StyleArguments
            return ItemListActionItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, kind: .generic, alignment: .center, sectionId: section, style: .blocks, action: { actions.menu?(id) })
        case let .restoreMotion(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, kind: .generic, alignment: .natural, sectionId: section, style: .blocks, action: { SkygramDetail.resetMotion() })
        case let .treatment(id, title, enabled):
            let actions = arguments as! StyleArguments
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, value: enabled, maximumNumberOfLines: 0, sectionId: section, style: .blocks, updated: { value in
                switch id {
                case 41: actions.legacy?(value)
                case 42: SkygramStyledSurface.motion.enabled = value
                case 69:
                    SkygramChatFeature.titlePortrait.enabled = value
                    NotificationCenter.default.post(name: DesignStyle.didChange, object: nil)
                default: break
                }
            })
        case let .constructor(title, enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, value: enabled, maximumNumberOfLines: 0, sectionId: section, style: .blocks, updated: { SkygramDesignPart.enabled = $0 })
        case let .surface(_, part, title, label):
            let arguments = arguments as! StyleArguments
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, label: label, sectionId: section, style: .blocks, action: { arguments.choosePart?(part, title) })
        case let .roundnessToggle(title, enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, value: enabled, maximumNumberOfLines: 0, sectionId: section, style: .blocks, updated: { SkygramDesignPart.composerRoundness = $0 ? 75 : nil })
        case let .roundness(value):
            return SliderPercentageItem(theme: presentationData.theme, strings: presentationData.strings, value: value, sectionId: section, systemStyle: skygramSettingsListStyle, updated: { SkygramDesignPart.composerRoundness = $0 })
        case let .cardToggle(title, enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, value: enabled, maximumNumberOfLines: 0, sectionId: section, style: .blocks, updated: { SkygramDesignPart.chatCardRoundness = $0 ? 65 : nil })
        case let .cardRadius(value):
            return SliderPercentageItem(theme: presentationData.theme, strings: presentationData.strings, value: value, sectionId: section, systemStyle: skygramSettingsListStyle, updated: { SkygramDesignPart.chatCardRoundness = $0 })
        case let .reset(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, kind: .generic, alignment: .natural, sectionId: section, style: .blocks, action: { SkygramDesignPart.reset() })
        case let .preview(data, dark, _, _, _, _, _):
            let arguments = arguments as! StyleArguments
            return AyuGramConversationPreviewItem(context: arguments.context, data: presentationData, settings: AyuGramAppearance.shared.effectiveSettings(for: .conversation), sectionId: section, previewData: data, previewDark: dark)
        case let .option(_, style, title, selected):
            let arguments = arguments as! StyleArguments
            let tokens = ThemeTokensProvider.tokens(style: style, dark: presentationData.theme.overallDarkAppearance, seed: MaterialSeed(rawValue: SkygramVisualStyle.accent(for: .material)) ?? .purple, brightness: SkygramVisualStyle.materialBrightness, saturation: SkygramVisualStyle.materialSaturation)
            let colors = tokens.colors
            let symbol: String
            switch style {
            case .classic: symbol = "paperplane.fill"
            case .materialExpressive: symbol = "square.on.circle.fill"
            case .nothing: symbol = "circle.grid.3x3.fill"
            case .iMessage: symbol = "message.fill"
            case .telegramX: symbol = "bolt.fill"
            }
            return ItemListCheckboxItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, icon: ayuGramRowIcon(symbol, color: colors.accent), title: title, style: .right, checked: selected, zeroSeparatorInsets: false, sectionId: section, action: { arguments.select(style) })
        case let .previewMode(title):
            let arguments = arguments as! StyleArguments
            return ItemListActionItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, kind: .generic, alignment: .natural, sectionId: section, style: .blocks, action: arguments.togglePreview)
        case let .seed(index, title, selected):
            let arguments = arguments as! StyleArguments
            return ItemListCheckboxItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, icon: generateFilledCircleImage(diameter: 20, color: MaterialSeed(rawValue: index)?.color ?? presentationData.theme.list.itemAccentColor), title: title, style: .right, checked: selected, zeroSeparatorInsets: false, sectionId: section, action: { arguments.selectSeed(index) })
        case let .adjustmentLabel(_, title):
            return ItemListTextItem(presentationData: presentationData, text: .plain(title), sectionId: section)
        case let .adjustment(_, value, brightness):
            let arguments = arguments as! StyleArguments
            return SliderPercentageItem(theme: presentationData.theme, strings: presentationData.strings, value: value, sectionId: section, systemStyle: skygramSettingsListStyle, updated: brightness ? arguments.setBrightness : arguments.setSaturation)
        case let .shape(_, shape, title, selected):
            let arguments = arguments as! StyleArguments
            return ItemListCheckboxItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, style: .right, checked: selected, zeroSeparatorInsets: false, sectionId: section, action: { arguments.selectShape(shape) })
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: section)
        }
    }
}

public func skygramVisualStyleController(context: AccountContext, searchID: Int? = nil) -> ViewController {
    let changes = Signal<Int, NoError> { subscriber in
        subscriber.putNext(0)
        let styleObserver = NotificationCenter.default.addObserver(forName: DesignStyle.didChange, object: nil, queue: .main) { _ in subscriber.putNext(0) }
        let settingsObserver = NotificationCenter.default.addObserver(forName: AyuGramSettings.didChange, object: nil, queue: .main) { _ in subscriber.putNext(0) }
        let motionObserver = NotificationCenter.default.addObserver(forName: SkygramDetail.motionChanged, object: nil, queue: .main) { _ in subscriber.putNext(0) }
        let accentObserver = NotificationCenter.default.addObserver(forName: SkygramVisualStyle.didChange, object: nil, queue: .main) { _ in subscriber.putNext(0) }
        return ActionDisposable {
            NotificationCenter.default.removeObserver(settingsObserver)
            NotificationCenter.default.removeObserver(styleObserver)
            NotificationCenter.default.removeObserver(accentObserver)
            NotificationCenter.default.removeObserver(motionObserver)
        }
    }
    var previewDarkValue = context.sharedContext.currentPresentationData.with { $0.theme.overallDarkAppearance }
    let previewDark = ValuePromise<Bool>(previewDarkValue, ignoreRepeated: true)
    let arguments = StyleArguments(context: context, select: { style in
        skygramApplyDesignStyle(style, context: context)
    }, selectSeed: { index in
        SkygramDetail.wallpaperAccent.enabled = false
        SkygramVisualStyle.selectAccent(index, for: .material)
        NotificationCenter.default.post(name: DesignStyle.didChange, object: nil)
    }, togglePreview: {
        previewDarkValue.toggle()
        previewDark.set(previewDarkValue)
    }, selectShape: { shape in
        SkygramVisualStyle.selectBubbleShape(shape)
        NotificationCenter.default.post(name: DesignStyle.didChange, object: nil)
    }, setBrightness: { value in
        SkygramVisualStyle.setMaterialBrightness(value)
        SkygramStyleRefresh.schedule()
    }, setSaturation: { value in
        SkygramVisualStyle.setMaterialSaturation(value)
        SkygramStyleRefresh.schedule()
    })

    let signal = combineLatest(context.sharedContext.presentationData, changes, previewDark.get())
    |> deliverOnMainQueue
    |> map { data, _, isPreviewDark -> (ItemListControllerState, (ItemListNodeState, StyleArguments)) in
        let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        let entries = skygramStyleEntries(data: data, isPreviewDark: isPreviewDark)
        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text(russian ? "Стиль интерфейса" : "Interface style"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks, initialScrollToItem: skygramSearchScroll(searchID, ids: entries.map { $0.stableId }), animateChanges: true), arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    arguments.menu = { [weak controller] id in
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        if id == 106 {
            (controller?.navigationController as? NavigationController)?.pushViewController(skygramIslandSettingsController(context: context))
            return
        }
        if id == 100 {
            skygramThemeFiles(context: context, present: { [weak controller] in controller?.present($0, in: .window(.root)) }, applied: {
                skygramApplyDesignStyle(DesignStyle.current, context: context)
            })
            return
        }
        let sheet = ActionSheetController(presentationData: data)
        let names = skygramChoiceNames(id, ru)
        let selected = id == 101 ? SkygramDetail.sendStyle : SkygramDetail.iconPack
        let items: [ActionSheetItem] = names.enumerated().map { index, name in
            ActionSheetButtonItem(title: (index == selected ? "✓ " : "") + name, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                UserDefaults.standard.set(index, forKey: id == 101 ? "skygram.sendStyle" : "skygram.iconPack")
                if id == 102 { AyuGramTabBarLayout.notifyChanged() }
                NotificationCenter.default.post(name: DesignStyle.didChange, object: nil)
            })
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: data.strings.Common_Cancel, action: { [weak sheet] in sheet?.dismissAnimated() })
        ])])
        controller?.present(sheet, in: .window(.root))
    }
    arguments.legacy = { [weak controller] value in
        nortGramLegacyStyle(context: context, enabled: value) { [weak controller] in controller?.present($0, in: .window(.root)) }
    }
    arguments.choosePart = { [weak controller] part, title in
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: title)]
        let surface = styledSurface(for: part)
        if let surface {
            items.append(ActionSheetButtonItem(title: (surface.enabled ? "" : "✓ ") + (russian ? "Без оформления" : "Disable styling"), color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                surface.enabled = false
            }))
        }
        let choices: [DesignStyle?] = [nil] + DesignStyle.allCases.map { Optional($0) }
        for style in choices {
            let inherited = part == .composer ? (russian ? "Как сообщения" : "Match messages") : (russian ? "Основной стиль" : "Use main style")
            let name = style.map { designTitle($0, russian: russian) } ?? inherited
            items.append(ActionSheetButtonItem(title: (surface?.enabled != false && style == part.selection ? "✓ " : "") + name, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                surface?.enabled = true
                part.selection = style
            }))
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })
        ])])
        controller?.present(sheet, in: .window(.root))
    }
    return controller
}

private enum SkygramStyleRefresh {
    private static var pending: DispatchWorkItem?

    static func schedule() {
        pending?.cancel()
        let work = DispatchWorkItem {
            NotificationCenter.default.post(name: DesignStyle.didChange, object: nil)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }
}

private func skygramStyleEntries(data: PresentationData, isPreviewDark: Bool) -> [StyleEntry] {
    let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    let selected = DesignStyle.current
    let seed = SkygramVisualStyle.accent(for: .material)
    let brightness = SkygramVisualStyle.materialBrightness
    let saturation = SkygramVisualStyle.materialSaturation
    let shape = SkygramVisualStyle.bubbleShape
    let editor: [Int32] = SkygramDetail.bubbleEditor.enabled
        ? [SkygramDetail.topLeft, .topRight, .bottomLeft, .bottomRight, .gap, .opacity].map { $0.amount }
            + [SkygramDetail.bubbleGradient.enabled ? 1 : 0, SkygramDetail.bubbleTails.enabled ? 1 : 0]
        : []
    var entries: [StyleEntry] = [.preview(data, isPreviewDark, shape, seed, brightness, saturation, editor)]
    for (index, style) in DesignStyle.allCases.enumerated() {
        entries.append(.option(index + 1, style, designTitle(style, russian: russian), selected == style))
    }
    entries.append(.previewMode(russian ? (isPreviewDark ? "Посмотреть в светлой теме" : "Посмотреть в тёмной теме") : (isPreviewDark ? "Preview in light mode" : "Preview in dark mode")))
    if selected == .materialExpressive || SkygramDesignPart.allCases.contains(where: { $0.style == .materialExpressive }) {
        for (index, option) in MaterialSeed.allCases.enumerated() {
            entries.append(.seed(index, option.title, index == seed))
        }
        entries.append(.detail(19, .wallpaperAccent, russian ? "Подбирать акцент по обоям Telegram" : "Match accent to Telegram wallpaper", SkygramDetail.wallpaperAccent.enabled))
        entries.append(.adjustmentLabel(20, russian ? "ЯРКОСТЬ КАРТОЧЕК" : "CARD BRIGHTNESS"))
        entries.append(.adjustment(21, brightness, true))
        entries.append(.adjustmentLabel(22, russian ? "НАСЫЩЕННОСТЬ" : "SATURATION"))
        entries.append(.adjustment(23, saturation, false))
    }
    let shapeNames = russian ? ["Форма сообщений: как в стиле", "Форма сообщений: округлая", "Форма сообщений: прямоугольная"] : ["Message shape: style default", "Message shape: rounded", "Message shape: rectangular"]
    for (index, option) in SkygramBubbleShape.allCases.enumerated() {
        entries.append(.shape(index, option, shapeNames[index], option == shape))
    }
    let note: String
    switch selected {
    case .telegramX:
        note = russian ? "Голубые сообщения, круглые аватары и скругления Telegram X. Цвета меняются со светлой и тёмной темой." : "Telegram X blue bubbles, round avatars and corners, in light and dark."
    case .materialExpressive:
        note = russian ? "Цвета меняются сразу. Ручной выбор акцента отключает подбор по обоям." : "Colours update immediately. Choosing a colour manually disables wallpaper matching."
    case .nothing:
        note = russian ? "Монохром Nothing, один красный акцент, острые формы, без теней и блюров." : "Nothing monochrome, a single red accent, sharp shapes, no shadows or blurs."
    case .iMessage:
        note = russian ? "Синие и серые пузыри, круглые аватары, blur на таб-баре. Светлая и тёмная схемы." : "Blue and grey bubbles, round avatars, blur on the tab bar. Light and dark schemes."
    case .classic:
        note = russian ? "Текущее оформление Telegram. Откат в любой момент." : "The current Telegram look. Rollback at any time."
    }
    let overrides = SkygramDesignPart.enabled && SkygramDesignPart.allCases.contains { $0.selection != nil }
    entries.append(.footer(note + (overrides ? (russian ? " Для отдельных элементов действует выбор из конструктора ниже." : " Individual overrides from the style mixer below are active.") : "")))
    let legacy = AyuGramSettings.shared.extra.disableLiquidGlass
    let pending = legacy != AyuLegacyUI.isEnabled ? (russian ? " · после перезапуска" : " · after restart") : ""
    entries.append(.treatment(41, (russian ? "Старый стиль без Liquid Glass" : "Legacy style without Liquid Glass") + pending, legacy))
    entries.append(.treatment(42, russian ? "Анимации шапки, вкладок и графиков" : "Header, tab and chart animations", SkygramStyledSurface.motion.enabled))
    entries.append(.constructor(russian ? "Конструктор интерфейса" : "Mix interface styles", SkygramDesignPart.enabled))
    if SkygramDesignPart.enabled {
        for (index, part) in SkygramDesignPart.allCases.enumerated() {
            let title: String
            switch part {
            case .tabBar: title = russian ? "Вкладки" : "Tab bar"
            case .messages: title = russian ? "Сообщения" : "Messages"
            case .profile: title = russian ? "Профиль" : "Profile"
            case .chatList: title = russian ? "Список чатов" : "Chat list"
            case .music: title = russian ? "Вкладка «Музыка»" : "Music tab"
            case .chatTitle: title = russian ? "Шапка чата" : "Chat header"
            case .menu: title = russian ? "Контекстные меню" : "Context menus"
            case .reactions: title = russian ? "Кнопки реакций" : "Reaction buttons"
            case .navigation: title = russian ? "Кнопки навигации в чате" : "Chat navigation buttons"
            case .composer: title = russian ? "Поле ввода" : "Message field"
            case .player: title = russian ? "Обложки плеера" : "Player artwork"
            }
            let inherited = part == .composer ? (russian ? "Как сообщения" : "Match messages") : (russian ? "Основной стиль" : "Use main style")
            let surface = styledSurface(for: part)
            let choice = part.selection.map { designTitle($0, russian: russian) } ?? inherited
            let label = surface?.enabled == false ? (russian ? "Эффект отключён" : "Effect disabled") : choice
            entries.append(.surface(index, part, title, label))
        }
        entries.append(.roundnessToggle(russian ? "Скругление поля ввода" : "Custom message field corners", SkygramDesignPart.composerRoundness != nil))
        if let radius = SkygramDesignPart.composerRoundness { entries.append(.roundness(radius)) }
        entries.append(.cardToggle(russian ? "Своя форма карточек чатов" : "Custom chat cards", SkygramDesignPart.chatCardRoundness != nil))
        if let value = SkygramDesignPart.chatCardRoundness { entries.append(.cardRadius(value)) }
        entries.append(.reset(russian ? "Вернуть основной стиль для всех" : "Reset all to main style"))
    }
    if !SkygramDetail.centerPortrait.enabled {
        entries.append(.treatment(69, russian ? "Аватар по центру в iMessage" : "Centered avatar in iMessage", SkygramChatFeature.titlePortrait.enabled))
    }
    entries.append(.detail(70, .centerPortrait, russian ? "Аватар над именем во всех стилях" : "Avatar above name in every style", SkygramDetail.centerPortrait.enabled))
    entries.append(.detail(71, .hidePresence, russian ? "Скрыть статус в шапке личного чата" : "Hide presence in private chat headers", SkygramDetail.hidePresence.enabled))
    entries.append(.detail(72, .largeTitle, russian ? "Увеличить имя в шапке" : "Larger chat title", SkygramDetail.largeTitle.enabled))
    entries.append(.detail(73, .headerSearch, russian ? "Поиск рядом с аватаром над именем" : "Search button with centered avatar", SkygramDetail.headerSearch.enabled))
    entries.append(.detail(74, .reverseHeaderButtons, russian ? "Поменять кнопки шапки местами" : "Swap header buttons", SkygramDetail.reverseHeaderButtons.enabled))
    let controls: [(SkygramDetail, String, String)] = [
        (.panelSpeed, "Скорость панели", "Tab bar speed"), (.panelBounce, "Пружина панели", "Tab bar bounce"),
        (.typingSpeed, "Скорость печати", "Typing animation speed"), (.typingTravel, "Амплитуда печати", "Typing motion"),
        (.playerSpeed, "Скорость мини-плеера", "Mini player speed"), (.playerBounce, "Пружина мини-плеера", "Mini player bounce")
    ]
    for (index, control) in controls.enumerated() {
        let id = 80 + index * 2
        entries.append(.adjustmentLabel(id, (russian ? control.1 : control.2) + " · " + String(control.0.amount) + "%"))
        entries.append(.motion(id + 1, control.0, control.0.amount))
    }
    entries.append(.restoreMotion(russian ? "Сбросить параметры анимаций" : "Reset animation controls"))
    entries.append(.menu(100, russian ? "Темы и значки · импорт и экспорт" : "Themes and icons · import and export"))
    for id in [101, 102] {
        let names = skygramChoiceNames(id, russian)
        let selected = id == 101 ? SkygramDetail.sendStyle : SkygramDetail.iconPack
        let label = id == 101 ? (russian ? "Анимация отправки" : "Send animation") : (russian ? "Стиль значков" : "Icon style")
        entries.append(.menu(id, label + " · " + names[names.indices.contains(selected) ? selected : 0]))
    }
    func toggle(_ id: Int, _ key: SkygramDetail, _ ru: String, _ en: String) {
        entries.append(.detail(id, key, russian ? ru : en, key.enabled))
    }
    toggle(103, .swapComposer, "Запись слева, вложения справа", "Record on left, attach on right")
    toggle(104, .reverseAccessories, "Эмодзи слева или обратный порядок кнопок", "Leading emoji or reversed accessories")
    toggle(105, .scrollGradient, "Градиент обоев при прокрутке", "Scrolling wallpaper gradient")
    entries.append(.menu(106, russian ? "Dynamic Island · уведомления и действия" : "Dynamic Island · notifications and activities"))
    toggle(110, .bubbleEditor, "Своя форма сообщений", "Custom message bubbles")
    if SkygramDetail.bubbleEditor.enabled {
        toggle(111, .bubbleTails, "Хвостики", "Bubble tails")
        toggle(112, .bubbleGradient, "Градиент пузырей", "Bubble gradient")
        let dimensions: [(SkygramDetail, String, String)] = [
            (.topLeft, "Верхний левый угол", "Top left"), (.topRight, "Верхний правый угол", "Top right"),
            (.bottomLeft, "Нижний левый угол", "Bottom left"), (.bottomRight, "Нижний правый угол", "Bottom right"),
            (.opacity, "Непрозрачность", "Opacity"), (.gap, "Интервал", "Spacing")
        ]
        for (index, item) in dimensions.enumerated() {
            let id = 120 + 2 * index
            let amount = item.0.amount
            let value = index == 4 ? String(70 + amount * 30 / 100) + "%" : String(format: "%.1f pt", Double(amount) * (index == 5 ? 0.12 : 0.16))
            entries.append(.adjustmentLabel(id, (russian ? item.1 : item.2) + " · " + value))
            entries.append(.motion(id + 1, item.0, amount))
        }
    }
    return entries
}

private func skygramChoiceNames(_ id: Int, _ ru: Bool) -> [String] {
    if id == 101 { return [ru ? "Как в эффектах" : "Use effects", "Telegram", "iMessage", "Material", ru ? "Минимум" : "Minimal"] }
    var icons = [ru ? "По стилю" : "Automatic", "SF Symbols", "Material Rounded", "Nothing"]
    if let pack = SkygramIconPack.installed { icons.append(pack.name) }
    return icons
}

func skygramStyleSearch(data: PresentationData) -> [SkygramSearchRow] {
    return skygramStyleEntries(data: data, isPreviewDark: false).compactMap { entry in
        let id = entry.stableId
        let title: String
        let detail = ""
        switch entry {
        case let .treatment(_, name, _), let .menu(_, name), let .detail(_, _, name, _), let .constructor(name, _), let .roundnessToggle(name, _), let .cardToggle(name, _), let .surface(_, _, name, _), let .option(_, _, name, _),
             let .seed(_, name, _), let .adjustmentLabel(_, name), let .shape(_, _, name, _):
            title = name
        default: return nil
        }
        return SkygramSearchRow(title: title, detail: detail) { context in
            skygramVisualStyleController(context: context, searchID: id)
        }
    }
}
