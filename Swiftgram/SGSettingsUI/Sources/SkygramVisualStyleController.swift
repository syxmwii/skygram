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

private final class StyleArguments {
    var menu: ((Int) -> Void)?
    var apply: (() -> Void)?
    var discard: (() -> Void)?
    var choosePart: ((SkygramDesignPart, String) -> Void)?
    let select: (DesignStyle) -> Void
    let selectSeed: (Int) -> Void
    let togglePreview: () -> Void
    let selectShape: (SkygramBubbleShape) -> Void
    let setBrightness: (Int32) -> Void
    let setSaturation: (Int32) -> Void

    init(select: @escaping (DesignStyle) -> Void, selectSeed: @escaping (Int) -> Void, togglePreview: @escaping () -> Void, selectShape: @escaping (SkygramBubbleShape) -> Void, setBrightness: @escaping (Int32) -> Void, setSaturation: @escaping (Int32) -> Void) {
        self.select = select
        self.selectSeed = selectSeed
        self.togglePreview = togglePreview
        self.selectShape = selectShape
        self.setBrightness = setBrightness
        self.setSaturation = setSaturation
    }
}

private enum StyleEntry: ItemListNodeEntry {
    case preview(DesignStyle, DesignStyle, DesignStyle, Int32?, Int32?, CGFloat, Bool, Int, Int32, Int32, SkygramBubbleShape, [Int32])
    case commit(String), discard(String)
    case detail(Int, SkygramDetail, String, Bool)
    case motion(Int, SkygramDetail, Int32)
    case menu(Int, String)
    case restoreMotion(String)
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

    var section: ItemListSectionId { self.stableId >= 100 ? Int32(self.stableId / 10) : self.stableId >= 80 ? 3 : (self.stableId >= 70 ? 2 : (self.stableId >= 50 ? 1 : 0)) }
    var stableId: Int {
        switch self {
        case .commit: return 6
        case .discard: return 7
        case let .detail(id, _, _, _), let .motion(id, _, _): return id
        case let .menu(id, _): return id
        case .restoreMotion: return 99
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
        case let .commit(title), let .discard(title):
            let actions = arguments as! StyleArguments
            let save = stableId == 5
            return ItemListActionItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, kind: save ? .generic : .neutral, alignment: .center, sectionId: section, style: .blocks, action: {
                if save { actions.apply?() } else { actions.discard?() }
            })
        case let .detail(_, key, title, enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, value: enabled, maximumNumberOfLines: 0, sectionId: section, style: .blocks, updated: { key.enabled = $0 })
        case let .motion(_, key, value):
            return SliderPercentageItem(theme: presentationData.theme, strings: presentationData.strings, value: value, sectionId: section, systemStyle: skygramSettingsListStyle, updated: { key.amount = $0 })
        case let .menu(id, title):
            let actions = arguments as! StyleArguments
            return ItemListActionItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, kind: .generic, alignment: .center, sectionId: section, style: .blocks, action: { actions.menu?(id) })
        case let .restoreMotion(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, kind: .generic, alignment: .natural, sectionId: section, style: .blocks, action: { SkygramDetail.resetMotion() })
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
        case let .preview(style, list, composer, radius, cardRadius, reactionRadius, dark, seed, brightness, saturation, shape, _):
            return StylePreviewItem(style: style, list: list, composer: composer, radius: radius, cardRadius: cardRadius, reactionRadius: reactionRadius, shape: shape, dark: dark, seedIndex: seed, brightness: brightness, saturation: saturation, sectionId: section)
        case let .option(_, style, title, selected):
            let arguments = arguments as! StyleArguments
            return ItemListActionItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: (selected ? "✓  " : "      ") + title, kind: selected ? .generic : .neutral, alignment: .natural, sectionId: section, style: .blocks, action: { arguments.select(style) })
        case let .previewMode(title):
            let arguments = arguments as! StyleArguments
            return ItemListActionItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: title, kind: .generic, alignment: .natural, sectionId: section, style: .blocks, action: arguments.togglePreview)
        case let .seed(index, title, selected):
            let arguments = arguments as! StyleArguments
            return ItemListActionItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: (selected ? "✓  " : "      ") + title, kind: selected ? .generic : .neutral, alignment: .natural, sectionId: section, style: .blocks, action: { arguments.selectSeed(index) })
        case let .adjustmentLabel(_, title):
            return ItemListTextItem(presentationData: presentationData, text: .plain(title), sectionId: section)
        case let .adjustment(_, value, brightness):
            let arguments = arguments as! StyleArguments
            return SliderPercentageItem(theme: presentationData.theme, strings: presentationData.strings, value: value, sectionId: section, systemStyle: skygramSettingsListStyle, updated: brightness ? arguments.setBrightness : arguments.setSaturation)
        case let .shape(_, shape, title, selected):
            let arguments = arguments as! StyleArguments
            return ItemListActionItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, title: (selected ? "✓  " : "      ") + title, kind: selected ? .generic : .neutral, alignment: .natural, sectionId: section, style: .blocks, action: { arguments.selectShape(shape) })
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: section)
        }
    }
}

public func skygramVisualStyleController(context: AccountContext, searchID: Int? = nil) -> ViewController {
    let changes = Signal<Int, NoError> { subscriber in
        subscriber.putNext(0)
        let styleObserver = NotificationCenter.default.addObserver(forName: DesignStyle.didChange, object: nil, queue: .main) { _ in subscriber.putNext(0) }
        let motionObserver = NotificationCenter.default.addObserver(forName: SkygramDetail.motionChanged, object: nil, queue: .main) { _ in subscriber.putNext(0) }
        let accentObserver = NotificationCenter.default.addObserver(forName: SkygramVisualStyle.didChange, object: nil, queue: .main) { _ in subscriber.putNext(0) }
        return ActionDisposable {
            NotificationCenter.default.removeObserver(styleObserver)
            NotificationCenter.default.removeObserver(accentObserver)
            NotificationCenter.default.removeObserver(motionObserver)
        }
    }
    var previewDarkValue = context.sharedContext.currentPresentationData.with { $0.theme.overallDarkAppearance }
    let previewDark = ValuePromise<Bool>(previewDarkValue, ignoreRepeated: true)
    var draft = StyleDraft()
    let preview = ValuePromise<StyleDraft>(draft, ignoreRepeated: true)
    func edit(_ change: (inout StyleDraft) -> Void) {
        change(&draft)
        preview.set(draft)
    }
    let arguments = StyleArguments(select: { style in
        edit { $0.style = style }
    }, selectSeed: { index in
        edit { $0.seed = index }
    }, togglePreview: {
        previewDarkValue.toggle()
        previewDark.set(previewDarkValue)
    }, selectShape: { shape in
        edit { $0.shape = shape }
    }, setBrightness: { value in
        edit { $0.brightness = value }
    }, setSaturation: { value in
        edit { $0.saturation = value }
    })
    arguments.apply = {
        let value = draft
        if let seed = value.seed {
            SkygramDetail.wallpaperAccent.enabled = false
            SkygramVisualStyle.selectAccent(seed, for: .material)
        }
        if let shape = value.shape { SkygramVisualStyle.selectBubbleShape(shape) }
        if let amount = value.brightness { SkygramVisualStyle.setMaterialBrightness(amount) }
        if let amount = value.saturation { SkygramVisualStyle.setMaterialSaturation(amount) }
        skygramApplyDesignStyle(value.style ?? DesignStyle.current, context: context)
        edit { $0 = StyleDraft() }
    }
    arguments.discard = { edit { $0 = StyleDraft() } }

    let signal = combineLatest(context.sharedContext.presentationData, changes, previewDark.get(), preview.get())
    |> deliverOnMainQueue
    |> map { data, _, isPreviewDark, draft -> (ItemListControllerState, (ItemListNodeState, StyleArguments)) in
        let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        let entries = skygramStyleEntries(data: data, isPreviewDark: isPreviewDark, draft: draft)
        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text(russian ? "Стиль интерфейса" : "Interface style"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks, initialScrollToItem: skygramSearchScroll(searchID, ids: entries.map { $0.stableId }), animateChanges: true), arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    arguments.menu = { [weak controller, weak arguments] id in
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        if id == 106 {
            (controller?.navigationController as? NavigationController)?.pushViewController(skygramIslandSettingsController(context: context))
            return
        }
        if id == 100 {
            if draft != StyleDraft() {
                let alert = textAlertController(context: context, title: ru ? "Есть несохранённые изменения" : "Unsaved changes", text: ru ? "Применить выбранный стиль перед открытием тем?" : "Apply the selected style before opening themes?", actions: [
                    TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
                    TextAlertAction(type: .defaultAction, title: ru ? "Применить" : "Apply", action: { [weak arguments] in
                        arguments?.apply?()
                        arguments?.menu?(100)
                    })
                ])
                controller?.present(alert, in: .window(.root))
                return
            }
            skygramThemeFiles(context: context, present: { [weak controller] in controller?.present($0, in: .window(.root)) }, applied: {
                arguments?.discard?()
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
                NotificationCenter.default.post(name: DesignStyle.didChange, object: nil)
            })
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: data.strings.Common_Cancel, action: { [weak sheet] in sheet?.dismissAnimated() })
        ])])
        controller?.present(sheet, in: .window(.root))
    }
    arguments.choosePart = { [weak controller] part, title in
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: title)]
        let choices: [DesignStyle?] = [nil] + DesignStyle.allCases.map { Optional($0) }
        for style in choices {
            let inherited = part == .composer ? (russian ? "Как сообщения" : "Match messages") : (russian ? "Основной стиль" : "Use main style")
            let name = style.map { designTitle($0, russian: russian) } ?? inherited
            items.append(ActionSheetButtonItem(title: (style == part.selection ? "✓ " : "") + name, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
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

private final class StylePreviewItem: ListViewItem, ItemListItem {
    let style: DesignStyle
    let list: DesignStyle
    let composer: DesignStyle
    let radius: Int32?
    let cardRadius: Int32?
    let reactionRadius: CGFloat
    let shape: SkygramBubbleShape
    let dark: Bool
    let seedIndex: Int
    let brightness: Int32
    let saturation: Int32
    let sectionId: ItemListSectionId
    var isAlwaysPlain: Bool { return true }

    init(style: DesignStyle, list: DesignStyle, composer: DesignStyle, radius: Int32?, cardRadius: Int32?, reactionRadius: CGFloat, shape: SkygramBubbleShape, dark: Bool, seedIndex: Int, brightness: Int32, saturation: Int32, sectionId: ItemListSectionId) {
        self.style = style
        self.list = list
        self.composer = composer
        self.radius = radius
        self.cardRadius = cardRadius
        self.reactionRadius = reactionRadius
        self.shape = shape
        self.dark = dark
        self.seedIndex = seedIndex
        self.brightness = brightness
        self.saturation = saturation
        self.sectionId = sectionId
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        Queue.mainQueue().async {
            let node = StylePreviewNode()
            let layout = node.update(self, params: params)
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            completion(node, { (nil, { _ in }) })
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let node = node() as? StylePreviewNode else { return }
            completion(node.update(self, params: params), { _ in })
        }
    }
}

private final class StylePreviewNode: ListViewItemNode {
    private let panel = UIView()
    private let header = UIView()
    private let avatar = UIView()
    private let nameLabel = UILabel()
    private let timeLabel = UILabel()
    private let badge = UILabel()
    private let incoming = UIView()
    private let incomingText = UILabel()
    private let outgoing = UIView()
    private let outgoingText = UILabel()
    private let reaction = UIView()
    private let reactionText = UILabel()
    private let inputBar = UIView()
    private let inputField = UIView()
    private let sendButton = UIView()
    private let inputHint = UILabel()
    private let editedIncoming = CAGradientLayer()
    private let editedOutgoing = CAGradientLayer()
    private var incomingTail: CAShapeLayer?
    private var outgoingTail: CAShapeLayer?

    init() {
        super.init(layerBacked: false)
        self.panel.clipsToBounds = true
        self.header.clipsToBounds = true
        self.incoming.clipsToBounds = false
        self.outgoing.clipsToBounds = false
        self.reaction.clipsToBounds = true
        self.inputBar.clipsToBounds = true
        self.inputField.clipsToBounds = true
        self.sendButton.clipsToBounds = true

        self.nameLabel.text = "Alice"
        self.timeLabel.text = "12:41"
        self.badge.text = "3"
        self.badge.textAlignment = .center
        self.incomingText.text = "Привет!"
        self.incomingText.textAlignment = .center
        self.outgoingText.text = "Как дела?"
        self.outgoingText.textAlignment = .center
        self.reactionText.text = "❤️"
        self.reactionText.textAlignment = .center
        self.inputHint.text = "…"

        self.view.addSubview(self.panel)
        self.panel.addSubview(self.header)
        self.header.addSubview(self.avatar)
        self.header.addSubview(self.nameLabel)
        self.header.addSubview(self.timeLabel)
        self.header.addSubview(self.badge)
        self.panel.addSubview(self.incoming)
        self.incoming.addSubview(self.incomingText)
        self.panel.addSubview(self.outgoing)
        self.outgoing.addSubview(self.outgoingText)
        self.panel.addSubview(self.reaction)
        self.reaction.addSubview(self.reactionText)
        self.panel.addSubview(self.inputBar)
        self.inputBar.addSubview(self.inputField)
        self.inputField.addSubview(self.inputHint)
        self.inputBar.addSubview(self.sendButton)

        self.panel.isAccessibilityElement = true
        self.panel.accessibilityLabel = "Design preview"
    }

    func update(_ item: StylePreviewItem, params: ListViewItemLayoutParams) -> ListViewItemNodeLayout {
        let tokens = ThemeTokensProvider.tokens(style: item.style, dark: item.dark, seed: MaterialSeed(rawValue: item.seedIndex) ?? .purple, brightness: item.brightness, saturation: item.saturation)
        let colors = tokens.colors
        let shapes = tokens.shapes
        let typography = tokens.typography

        self.view.backgroundColor = .clear
        self.panel.backgroundColor = colors.background
        self.panel.layer.cornerRadius = min(24.0, max(0.0, shapes.card))
        self.panel.layer.cornerCurve = .continuous
        self.panel.layer.shadowOpacity = 0.0
        if tokens.borders.usesShadows {
            self.panel.layer.shadowColor = UIColor.black.cgColor
            self.panel.layer.shadowOpacity = 0.08
            self.panel.layer.shadowRadius = 10.0
            self.panel.layer.shadowOffset = CGSize(width: 0.0, height: 4.0)
        }

        let listTokens = ThemeTokensProvider.tokens(style: item.list, dark: item.dark, seed: MaterialSeed(rawValue: item.seedIndex) ?? .purple, brightness: item.brightness, saturation: item.saturation)
        let card = item.cardRadius != nil || listTokens.style == .materialExpressive
        self.header.backgroundColor = card ? listTokens.colors.raisedSurface : listTokens.colors.background
        self.header.layer.cornerRadius = card ? (item.cardRadius.map { CGFloat($0) * 0.22 } ?? 14.0) : 0
        self.avatar.backgroundColor = listTokens.colors.accent
        let avatarRadius: CGFloat = listTokens.style == .iMessage || listTokens.shapes.avatar >= 100.0 ? 18.0 : (listTokens.style == .materialExpressive ? min(14.0, 18.0) : min(8.0, 18.0))
        self.avatar.layer.cornerRadius = listTokens.style == .iMessage ? 18.0 : (listTokens.style == .nothing ? 0.0 : avatarRadius)
        if listTokens.style == .nothing {
            self.avatar.layer.borderWidth = 0.0
            self.avatar.backgroundColor = listTokens.colors.accentContainer
        }
        self.nameLabel.font = listTokens.typography.listName.font
        self.nameLabel.textColor = listTokens.colors.text
        self.timeLabel.font = listTokens.typography.metadata.font
        self.timeLabel.textColor = listTokens.colors.secondaryText
        self.timeLabel.text = "12:41"
        self.badge.font = listTokens.typography.metadata.font
        self.badge.textColor = listTokens.colors.unreadBadgeText
        self.badge.backgroundColor = listTokens.colors.unreadBadge
        let badgeSize: CGFloat = listTokens.style == .iMessage ? 8.0 : 18.0
        self.badge.text = listTokens.style == .iMessage ? "" : "3"
        self.badge.layer.cornerRadius = listTokens.style == .nothing ? 2 : badgeSize / 2.0
        self.badge.clipsToBounds = true
        self.badge.isHidden = false

        self.incoming.backgroundColor = colors.incomingBubble
        self.incomingText.textColor = colors.incomingBubbleText
        self.incomingText.font = typography.messageBody.font
        self.outgoing.backgroundColor = colors.outgoingBubble
        self.outgoingText.textColor = colors.outgoingBubbleText
        self.outgoingText.font = typography.messageBody.font

        self.reaction.backgroundColor = colors.accentContainer
        self.reactionText.textColor = colors.onAccentContainer
        self.reactionText.font = UIFont.systemFont(ofSize: 12.0)

        let composer = ThemeTokensProvider.tokens(style: item.composer, dark: item.dark, seed: MaterialSeed(rawValue: item.seedIndex) ?? .purple, brightness: item.brightness, saturation: item.saturation)
        let roundness = item.radius.map { CGFloat($0) / 100.0 } ?? min(1.0, composer.shapes.input / 20.0)
        self.inputBar.backgroundColor = composer.colors.secondaryBackground
        if composer.style == .nothing {
            self.inputField.backgroundColor = composer.colors.incomingBubble
            self.inputField.layer.borderWidth = 1.0 / UIScreen.main.scale
            self.inputField.layer.borderColor = composer.colors.outline.cgColor
        } else {
            self.inputField.layer.borderWidth = 0
            self.inputField.backgroundColor = composer.colors.surfaceContainerHigh
        }
        self.inputField.layer.cornerRadius = roundness * 7.0
        self.sendButton.backgroundColor = composer.colors.accent
        self.sendButton.clipsToBounds = true
        self.inputHint.font = composer.typography.metadata.font
        self.inputHint.textColor = composer.colors.secondaryText
        self.inputHint.isHidden = false

        let width = max(1.0, params.width - params.leftInset - params.rightInset - 32.0)
        self.panel.frame = CGRect(x: params.leftInset + 16.0, y: 8.0, width: width, height: 190.0)
        self.header.frame = CGRect(x: 0.0, y: 0.0, width: width, height: 52.0).insetBy(dx: card ? 6 : 0, dy: card ? 3 : 0)
        let rowWidth = self.header.bounds.width
        self.avatar.frame = CGRect(x: 16.0, y: 12.0, width: 28.0, height: 28.0)
        self.nameLabel.frame = CGRect(x: 54.0, y: 11.0, width: max(1.0, rowWidth - 130.0), height: 18.0)
        self.timeLabel.frame = CGRect(x: max(54.0, rowWidth - 68.0), y: 13.0, width: 52.0, height: 14.0)
        self.timeLabel.textAlignment = .right
        self.badge.frame = CGRect(x: max(54.0, rowWidth - 92.0), y: 13.0, width: badgeSize, height: badgeSize)
        if listTokens.style == .iMessage {
            self.badge.frame = CGRect(x: max(54.0, rowWidth - 92.0), y: 18.0, width: badgeSize, height: badgeSize)
        }

        let bubbleWidth = min(150.0, max(40.0, width * 0.5))
        self.incoming.frame = CGRect(x: 14.0, y: 60.0, width: bubbleWidth, height: 32.0)
        let customRadius: CGFloat? = item.shape == .rounded ? 18 : (item.shape == .square ? 5 : nil)
        let incomingRadius = customRadius ?? min(18.0, shapes.incomingBubble.corner)
        self.incoming.layer.cornerRadius = incomingRadius
        self.incoming.layer.mask = nil
        self.incomingText.frame = self.incoming.bounds.insetBy(dx: 8.0, dy: 6.0)

        let custom = SkygramDetail.bubbleEditor.enabled
        let gap = custom ? CGFloat(SkygramDetail.gap.amount) * 0.12 - 6 : 0
        self.outgoing.frame = CGRect(x: max(14.0, width - bubbleWidth * 0.8 - 14.0), y: 100.0 + gap, width: bubbleWidth * 0.8, height: 32.0)
        let outgoingRadius = customRadius ?? min(18.0, shapes.outgoingBubble.corner)
        self.outgoing.layer.cornerRadius = outgoingRadius
        self.outgoingText.frame = self.outgoing.bounds.insetBy(dx: 8.0, dy: 6.0)

        self.incomingTail?.removeFromSuperlayer()
        self.incomingTail = nil
        self.outgoingTail?.removeFromSuperlayer()
        self.outgoingTail = nil
        for (view, layer, fill) in [(incoming, editedIncoming, colors.incomingBubble), (outgoing, editedOutgoing, colors.outgoingBubble)] {
            layer.removeFromSuperlayer()
            guard custom else { continue }
            view.backgroundColor = .clear
            view.layer.cornerRadius = 0
            let rect = view.bounds
            let radii = [SkygramDetail.topLeft, .topRight, .bottomRight, .bottomLeft].map { CGFloat($0.amount) * 0.16 }
            let path = UIBezierPath()
            path.move(to: CGPoint(x: radii[0], y: 0))
            path.addLine(to: CGPoint(x: rect.width - radii[1], y: 0))
            path.addQuadCurve(to: CGPoint(x: rect.width, y: radii[1]), controlPoint: CGPoint(x: rect.width, y: 0))
            path.addLine(to: CGPoint(x: rect.width, y: rect.height - radii[2]))
            path.addQuadCurve(to: CGPoint(x: rect.width - radii[2], y: rect.height), controlPoint: CGPoint(x: rect.width, y: rect.height))
            path.addLine(to: CGPoint(x: radii[3], y: rect.height))
            path.addQuadCurve(to: CGPoint(x: 0, y: rect.height - radii[3]), controlPoint: CGPoint(x: 0, y: rect.height))
            path.addLine(to: CGPoint(x: 0, y: radii[0]))
            path.addQuadCurve(to: CGPoint(x: radii[0], y: 0), controlPoint: .zero)
            path.close()
            let mask = CAShapeLayer()
            mask.frame = rect
            mask.path = path.cgPath
            layer.mask = mask
            layer.frame = rect
            let shade = SkygramDetail.bubbleGradient.enabled ? fill.withMultipliedBrightnessBy(0.88) : fill
            layer.colors = [fill.cgColor, shade.cgColor]
            layer.opacity = 0.7 + Float(SkygramDetail.opacity.amount) * 0.003
            view.layer.insertSublayer(layer, at: 0)
        }
        if custom ? SkygramDetail.bubbleTails.enabled : (item.shape == .style && shapes.outgoingBubble.hasTail) {
            let tail = CAShapeLayer()
            self.outgoingTail = tail
            let rect = self.outgoing.bounds.insetBy(dx: 0.0, dy: 0.0)
            let path = UIBezierPath()
            let baseY = rect.maxY - 7.0
            path.move(to: CGPoint(x: rect.maxX - 12.0, y: baseY))
            path.addQuadCurve(to: CGPoint(x: rect.maxX + 4.0, y: rect.maxY - 1.0), controlPoint: CGPoint(x: rect.maxX - 1.0, y: baseY + 5.0))
            path.addQuadCurve(to: CGPoint(x: rect.maxX - 7.0, y: rect.maxY), controlPoint: CGPoint(x: rect.maxX + 1.0, y: rect.maxY))
            path.close()
            tail.path = path.cgPath
            let alpha: Float = custom ? 0.7 + Float(SkygramDetail.opacity.amount) * 0.003 : 1
            let shade = custom && SkygramDetail.bubbleGradient.enabled
            tail.opacity = alpha
            tail.fillColor = (shade ? colors.outgoingBubble.withMultipliedBrightnessBy(0.88) : colors.outgoingBubble).cgColor
            self.outgoing.layer.insertSublayer(tail, at: 0)
            if custom || shapes.incomingBubble.hasTail {
                let left = CAShapeLayer()
                self.incomingTail = left
                path.apply(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: rect.width, ty: 0))
                left.path = path.cgPath
                left.opacity = alpha
                left.fillColor = (shade ? colors.incomingBubble.withMultipliedBrightnessBy(0.88) : colors.incomingBubble).cgColor
                self.incoming.layer.insertSublayer(left, at: 0)
            }
        }

        self.reaction.frame = CGRect(x: max(14.0, width - 54.0), y: 140.0, width: 40.0, height: 20.0)
        self.reaction.layer.cornerRadius = item.reactionRadius
        self.reactionText.frame = self.reaction.bounds

        self.inputBar.frame = CGRect(x: 12.0, y: 164.0, width: max(0.0, width - 24.0), height: 20.0)
        self.inputBar.layer.cornerRadius = roundness * 10.0
        let fieldWidth = max(0.0, self.inputBar.bounds.width - 32.0)
        self.inputField.frame = CGRect(x: 4.0, y: 3.0, width: fieldWidth, height: 14.0)
        self.sendButton.frame = CGRect(x: self.inputBar.bounds.width - 24.0, y: 3.0, width: 18.0, height: 14.0)
        self.sendButton.layer.cornerRadius = composer.style == .nothing ? 2 : 7
        self.inputHint.frame = self.inputField.bounds.insetBy(dx: 8, dy: 0)

        return ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: 206.0), insets: .zero)
    }
}

private struct StyleDraft: Equatable {
    var style: DesignStyle?
    var seed: Int?
    var brightness: Int32?
    var saturation: Int32?
    var shape: SkygramBubbleShape?
}

private func skygramStyleEntries(data: PresentationData, isPreviewDark: Bool, draft: StyleDraft = StyleDraft()) -> [StyleEntry] {
    let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    let selected = draft.style ?? DesignStyle.current
    let seed = draft.seed ?? SkygramVisualStyle.accent(for: .material)
    let brightness = draft.brightness ?? SkygramVisualStyle.materialBrightness
    let saturation = draft.saturation ?? SkygramVisualStyle.materialSaturation
    let shape = draft.shape ?? SkygramVisualStyle.bubbleShape
    func previewStyle(_ part: SkygramDesignPart) -> DesignStyle {
        if SkygramDesignPart.enabled, let override = part.selection { return override }
        return part == .composer ? previewStyle(.messages) : selected
    }
    let editor: [Int32] = SkygramDetail.bubbleEditor.enabled
        ? [SkygramDetail.topLeft, .topRight, .bottomLeft, .bottomRight, .gap, .opacity].map { $0.amount }
            + [SkygramDetail.bubbleGradient.enabled ? 1 : 0, SkygramDetail.bubbleTails.enabled ? 1 : 0]
        : []
    var entries: [StyleEntry] = [.preview(previewStyle(.messages), previewStyle(.chatList), previewStyle(.composer), SkygramDesignPart.composerRoundness, SkygramDesignPart.chatCardRoundness, SkygramStyledSurface.reaction.radius(10.0), isPreviewDark, seed, brightness, saturation, shape, editor)]
    for (index, style) in DesignStyle.allCases.enumerated() {
        entries.append(.option(index + 1, style, designTitle(style, russian: russian), selected == style))
    }
    if draft != StyleDraft() {
        entries.append(.commit(russian ? "Применить оформление" : "Apply appearance"))
        entries.append(.discard(russian ? "Отменить изменения" : "Discard changes"))
    }
    entries.append(.previewMode(russian ? (isPreviewDark ? "Превью: тёмное · переключить" : "Превью: светлое · переключить") : (isPreviewDark ? "Preview: dark · switch" : "Preview: light · switch")))
    if selected == .materialExpressive || SkygramDesignPart.allCases.contains(where: { $0.style == .materialExpressive }) {
        for (index, option) in MaterialSeed.allCases.enumerated() {
            entries.append(.seed(index, (russian ? "Seed-цвет: " : "Seed colour: ") + option.title, index == seed))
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
        note = russian ? "Проверьте цвета в превью и нажмите «Применить оформление». Ручной выбор цвета отключит подбор по обоям." : "Preview colours, then tap Apply appearance. Choosing a colour manually disables wallpaper matching."
    case .nothing:
        note = russian ? "Монохром Nothing, один красный акцент, острые формы, без теней и блюров." : "Nothing monochrome, a single red accent, sharp shapes, no shadows or blurs."
    case .iMessage:
        note = russian ? "Синие и серые пузыри, круглые аватары, blur на таб-баре. Светлая и тёмная схемы." : "Blue and grey bubbles, round avatars, blur on the tab bar. Light and dark schemes."
    case .classic:
        note = russian ? "Текущее оформление Telegram. Откат в любой момент." : "The current Telegram look. Rollback at any time."
    }
    entries.append(.footer(note))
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
            let surface: SkygramStyledSurface?
            switch part {
            case .menu: surface = .menu
            case .reactions: surface = .reaction
            case .navigation: surface = .navigation
            case .chatTitle: surface = .title
            default: surface = nil
            }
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
        case let .menu(_, name), let .detail(_, _, name, _), let .constructor(name, _), let .roundnessToggle(name, _), let .cardToggle(name, _), let .surface(_, _, name, _), let .option(_, _, name, _),
             let .seed(_, name, _), let .adjustmentLabel(_, name), let .shape(_, _, name, _):
            title = name
        default: return nil
        }
        return SkygramSearchRow(title: title, detail: detail) { context in
            skygramVisualStyleController(context: context, searchID: id)
        }
    }
}
