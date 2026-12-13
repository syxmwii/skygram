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
    case preview(DesignStyle, DesignStyle, DesignStyle, Int32?, Int32?, CGFloat, Bool, Int, Int32, Int32, SkygramBubbleShape)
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

    var section: ItemListSectionId { return self.stableId >= 50 ? 1 : 0 }
    var stableId: Int {
        switch self {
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
        case let .constructor(title, enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: enabled, maximumNumberOfLines: 0, sectionId: section, style: .blocks, updated: { SkygramDesignPart.enabled = $0 })
        case let .surface(_, part, title, label):
            let arguments = arguments as! StyleArguments
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: section, style: .blocks, action: { arguments.choosePart?(part, title) })
        case let .roundnessToggle(title, enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: enabled, maximumNumberOfLines: 0, sectionId: section, style: .blocks, updated: { SkygramDesignPart.composerRoundness = $0 ? 75 : nil })
        case let .roundness(value):
            return SliderPercentageItem(theme: presentationData.theme, strings: presentationData.strings, value: value, sectionId: section, systemStyle: .glass, updated: { SkygramDesignPart.composerRoundness = $0 })
        case let .cardToggle(title, enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: enabled, maximumNumberOfLines: 0, sectionId: section, style: .blocks, updated: { SkygramDesignPart.chatCardRoundness = $0 ? 65 : nil })
        case let .cardRadius(value):
            return SliderPercentageItem(theme: presentationData.theme, strings: presentationData.strings, value: value, sectionId: section, systemStyle: .glass, updated: { SkygramDesignPart.chatCardRoundness = $0 })
        case let .reset(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: section, style: .blocks, action: { SkygramDesignPart.reset() })
        case let .preview(style, list, composer, radius, cardRadius, reactionRadius, dark, seed, brightness, saturation, shape):
            return StylePreviewItem(style: style, list: list, composer: composer, radius: radius, cardRadius: cardRadius, reactionRadius: reactionRadius, shape: shape, dark: dark, seedIndex: seed, brightness: brightness, saturation: saturation, sectionId: section)
        case let .option(_, style, title, selected):
            let arguments = arguments as! StyleArguments
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: (selected ? "✓  " : "      ") + title, kind: selected ? .generic : .neutral, alignment: .natural, sectionId: section, style: .blocks, action: { arguments.select(style) })
        case let .previewMode(title):
            let arguments = arguments as! StyleArguments
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: section, style: .blocks, action: arguments.togglePreview)
        case let .seed(index, title, selected):
            let arguments = arguments as! StyleArguments
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: (selected ? "✓  " : "      ") + title, kind: selected ? .generic : .neutral, alignment: .natural, sectionId: section, style: .blocks, action: { arguments.selectSeed(index) })
        case let .adjustmentLabel(_, title):
            return ItemListTextItem(presentationData: presentationData, text: .plain(title), sectionId: section)
        case let .adjustment(_, value, brightness):
            let arguments = arguments as! StyleArguments
            return SliderPercentageItem(theme: presentationData.theme, strings: presentationData.strings, value: value, sectionId: section, systemStyle: .glass, updated: brightness ? arguments.setBrightness : arguments.setSaturation)
        case let .shape(_, shape, title, selected):
            let arguments = arguments as! StyleArguments
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: (selected ? "✓  " : "      ") + title, kind: selected ? .generic : .neutral, alignment: .natural, sectionId: section, style: .blocks, action: { arguments.selectShape(shape) })
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: section)
        }
    }
}

public func skygramVisualStyleController(context: AccountContext, searchID: Int? = nil) -> ViewController {
    let changes = Signal<Int, NoError> { subscriber in
        subscriber.putNext(0)
        let styleObserver = NotificationCenter.default.addObserver(forName: DesignStyle.didChange, object: nil, queue: .main) { _ in subscriber.putNext(0) }
        let accentObserver = NotificationCenter.default.addObserver(forName: SkygramVisualStyle.didChange, object: nil, queue: .main) { _ in subscriber.putNext(0) }
        return ActionDisposable {
            NotificationCenter.default.removeObserver(styleObserver)
            NotificationCenter.default.removeObserver(accentObserver)
        }
    }
    var previewDarkValue = context.sharedContext.currentPresentationData.with { $0.theme.overallDarkAppearance }
    let previewDark = ValuePromise<Bool>(previewDarkValue, ignoreRepeated: true)
    // Sliders fire on every drag step; the preview follows immediately, the app theme once the finger settles.
    var pendingThemeApply: DispatchWorkItem?
    let scheduleThemeApply = {
        pendingThemeApply?.cancel()
        let work = DispatchWorkItem { skygramApplyDesignStyle(DesignStyle.current, context: context) }
        pendingThemeApply = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }
    let arguments = StyleArguments(select: { style in
        skygramApplyDesignStyle(style, context: context)
    }, selectSeed: { index in
        SkygramVisualStyle.selectAccent(index, for: .material)
        NotificationCenter.default.post(name: DesignStyle.didChange, object: nil)
    }, togglePreview: {
        previewDarkValue.toggle()
        previewDark.set(previewDarkValue)
    }, selectShape: { shape in
        SkygramVisualStyle.selectBubbleShape(shape)
        skygramApplyDesignStyle(DesignStyle.current, context: context)
    }, setBrightness: { value in
        SkygramVisualStyle.setMaterialBrightness(value)
        scheduleThemeApply()
    }, setSaturation: { value in
        SkygramVisualStyle.setMaterialSaturation(value)
        scheduleThemeApply()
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
    private var outgoingTail: CAShapeLayer?

    init() {
        super.init(layerBacked: false)
        self.panel.clipsToBounds = true
        self.header.clipsToBounds = true
        self.incoming.clipsToBounds = true
        self.outgoing.clipsToBounds = true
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

        self.outgoing.frame = CGRect(x: max(14.0, width - bubbleWidth * 0.8 - 14.0), y: 100.0, width: bubbleWidth * 0.8, height: 32.0)
        let outgoingRadius = customRadius ?? min(18.0, shapes.outgoingBubble.corner)
        self.outgoing.layer.cornerRadius = outgoingRadius
        self.outgoingText.frame = self.outgoing.bounds.insetBy(dx: 8.0, dy: 6.0)

        self.outgoingTail?.removeFromSuperlayer()
        self.outgoingTail = nil
        if item.shape == .style && shapes.outgoingBubble.hasTail {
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
            tail.fillColor = colors.outgoingBubble.cgColor
            self.outgoing.layer.addSublayer(tail)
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

private func skygramStyleEntries(data: PresentationData, isPreviewDark: Bool) -> [StyleEntry] {
    let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    let selected = DesignStyle.current
    let seed = SkygramVisualStyle.accent(for: .material)
    let brightness = SkygramVisualStyle.materialBrightness
    let saturation = SkygramVisualStyle.materialSaturation
    let shape = SkygramVisualStyle.bubbleShape
    var entries: [StyleEntry] = [.preview(SkygramDesignPart.messages.style, SkygramDesignPart.chatList.style, SkygramDesignPart.composer.style, SkygramDesignPart.composerRoundness, SkygramDesignPart.chatCardRoundness, SkygramStyledSurface.reaction.radius(10.0), isPreviewDark, seed, brightness, saturation, shape)]
    for (index, style) in DesignStyle.allCases.enumerated() {
        entries.append(.option(index + 1, style, designTitle(style, russian: russian), selected == style))
    }
    entries.append(.previewMode(russian ? (isPreviewDark ? "Превью: тёмное · переключить" : "Превью: светлое · переключить") : (isPreviewDark ? "Preview: dark · switch" : "Preview: light · switch")))
    if selected == .materialExpressive || SkygramDesignPart.allCases.contains(where: { $0.style == .materialExpressive }) {
        for (index, option) in MaterialSeed.allCases.enumerated() {
            entries.append(.seed(index, (russian ? "Seed-цвет: " : "Seed colour: ") + option.title, index == seed))
        }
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
    case .materialExpressive:
        note = russian ? "Токены M3 Expressive: seed-схема, тональные контейнеры и пружины. Применяется мгновенно." : "M3 Expressive tokens: seed scheme, tonal containers and springs. Applies instantly."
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
    return entries
}

func skygramStyleSearch(data: PresentationData) -> [SkygramSearchRow] {
    return skygramStyleEntries(data: data, isPreviewDark: false).compactMap { entry in
        let id = entry.stableId
        let title: String
        let detail = ""
        switch entry {
        case let .constructor(name, _), let .roundnessToggle(name, _), let .cardToggle(name, _), let .surface(_, _, name, _), let .option(_, _, name, _),
             let .seed(_, name, _), let .adjustmentLabel(_, name), let .shape(_, _, name, _):
            title = name
        default: return nil
        }
        return SkygramSearchRow(title: title, detail: detail) { context in
            skygramVisualStyleController(context: context, searchID: id)
        }
    }
}
