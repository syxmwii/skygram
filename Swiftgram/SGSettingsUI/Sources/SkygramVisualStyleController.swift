import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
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
    case preview(DesignStyle, Bool, Int, Int32, Int32)
    case option(Int, DesignStyle, String, Bool)
    case previewMode(String)
    case seed(Int, String, Bool)
    case adjustmentLabel(Int, String)
    case adjustment(Int, Int32, Bool)
    case shape(Int, SkygramBubbleShape, String, Bool)
    case footer(String)

    var section: ItemListSectionId { return 0 }
    var stableId: Int {
        switch self {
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
        case let .preview(style, dark, seed, brightness, saturation):
            return StylePreviewItem(style: style, dark: dark, seedIndex: seed, brightness: brightness, saturation: saturation, sectionId: section)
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

public func skygramVisualStyleController(context: AccountContext) -> ViewController {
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
        SkygramVisualStyle.selectAccent(index)
        skygramApplyDesignStyle(.materialExpressive, context: context)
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
        let selected = DesignStyle.current
        let seed = SkygramVisualStyle.accent
        let brightness = SkygramVisualStyle.materialBrightness
        let saturation = SkygramVisualStyle.materialSaturation
        let shape = SkygramVisualStyle.bubbleShape
        var entries: [StyleEntry] = [.preview(selected, isPreviewDark, seed, brightness, saturation)]
        for (index, style) in DesignStyle.allCases.enumerated() {
            entries.append(.option(index + 1, style, designTitle(style, russian: russian), selected == style))
        }
        entries.append(.previewMode(russian ? (isPreviewDark ? "Превью: тёмное · переключить" : "Превью: светлое · переключить") : (isPreviewDark ? "Preview: dark · switch" : "Preview: light · switch")))
        if selected == .materialExpressive {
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
        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text(russian ? "Стиль интерфейса" : "Interface style"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks, animateChanges: true), arguments))
    }
    return ItemListController(context: context, state: signal)
}

private final class StylePreviewItem: ListViewItem, ItemListItem {
    let style: DesignStyle
    let dark: Bool
    let seedIndex: Int
    let brightness: Int32
    let saturation: Int32
    let sectionId: ItemListSectionId
    var isAlwaysPlain: Bool { return true }

    init(style: DesignStyle, dark: Bool, seedIndex: Int, brightness: Int32, saturation: Int32, sectionId: ItemListSectionId) {
        self.style = style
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
        self.inputHint.text = "iMessage"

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
        if tokens.borders.usesShadows {
            self.panel.layer.shadowColor = UIColor.black.cgColor
            self.panel.layer.shadowOpacity = 0.08
            self.panel.layer.shadowRadius = 10.0
            self.panel.layer.shadowOffset = CGSize(width: 0.0, height: 4.0)
        }

        self.header.backgroundColor = colors.background
        self.avatar.backgroundColor = colors.accent
        let avatarRadius: CGFloat = tokens.style == .iMessage || shapes.avatar >= 100.0 ? 18.0 : (tokens.style == .materialExpressive ? min(14.0, 18.0) : min(8.0, 18.0))
        self.avatar.layer.cornerRadius = tokens.style == .iMessage ? 18.0 : (tokens.style == .nothing ? 0.0 : avatarRadius)
        if tokens.style == .nothing {
            self.avatar.layer.borderWidth = 0.0
            self.avatar.backgroundColor = colors.accentContainer
        }
        self.nameLabel.font = typography.listName.font
        self.nameLabel.textColor = colors.text
        self.timeLabel.font = typography.metadata.font
        self.timeLabel.textColor = colors.secondaryText
        self.timeLabel.text = tokens.typography.monospacedMetadata ? "12:41" : "12:41"
        self.badge.font = typography.metadata.font
        self.badge.textColor = colors.unreadBadgeText
        self.badge.backgroundColor = colors.unreadBadge
        let badgeSize: CGFloat = tokens.style == .nothing ? 4.0 : 18.0
        self.badge.text = tokens.style == .nothing ? "" : "3"
        self.badge.layer.cornerRadius = badgeSize / 2.0
        self.badge.isHidden = false

        self.incoming.backgroundColor = colors.incomingBubble
        self.incomingText.textColor = colors.incomingBubbleText
        self.incomingText.font = typography.messageBody.font
        self.outgoing.backgroundColor = colors.outgoingBubble
        self.outgoingText.textColor = colors.outgoingBubbleText
        self.outgoingText.font = typography.messageBody.font

        self.reaction.backgroundColor = colors.accentContainer
        self.reactionText.font = UIFont.systemFont(ofSize: 12.0)

        self.inputBar.backgroundColor = colors.secondaryBackground
        if tokens.style == .nothing {
            self.inputField.backgroundColor = .clear
            self.inputField.layer.borderWidth = 0.0
        } else {
            self.inputField.backgroundColor = colors.raisedSurface
        }
        self.inputField.layer.cornerRadius = min(shapes.input, 18.0)
        self.sendButton.backgroundColor = colors.outgoingBubble
        self.sendButton.layer.cornerRadius = 8.0
        self.inputHint.font = typography.metadata.font
        self.inputHint.textColor = colors.tertiaryText
        self.inputHint.isHidden = true

        let width = max(1.0, params.width - params.leftInset - params.rightInset - 32.0)
        self.panel.frame = CGRect(x: params.leftInset + 16.0, y: 8.0, width: width, height: 190.0)
        self.header.frame = CGRect(x: 0.0, y: 0.0, width: width, height: 52.0)
        self.avatar.frame = CGRect(x: 16.0, y: 12.0, width: 28.0, height: 28.0)
        self.nameLabel.frame = CGRect(x: 54.0, y: 11.0, width: max(1.0, width - 130.0), height: 18.0)
        self.timeLabel.frame = CGRect(x: max(54.0, width - 68.0), y: 13.0, width: 52.0, height: 14.0)
        self.timeLabel.textAlignment = .right
        self.badge.frame = CGRect(x: max(54.0, width - 92.0), y: 13.0, width: badgeSize, height: 14.0)
        if tokens.style == .nothing {
            self.badge.frame = CGRect(x: max(54.0, width - 92.0), y: 18.0, width: badgeSize, height: badgeSize)
        }

        let bubbleWidth = min(150.0, max(40.0, width * 0.5))
        self.incoming.frame = CGRect(x: 14.0, y: 60.0, width: bubbleWidth, height: 32.0)
        let incomingRadius = min(18.0, shapes.incomingBubble.corner)
        self.incoming.layer.cornerRadius = incomingRadius
        self.incoming.layer.mask = nil
        self.incomingText.frame = self.incoming.bounds.insetBy(dx: 8.0, dy: 6.0)

        self.outgoing.frame = CGRect(x: max(14.0, width - bubbleWidth * 0.8 - 14.0), y: 100.0, width: bubbleWidth * 0.8, height: 32.0)
        let outgoingRadius = min(18.0, shapes.outgoingBubble.corner)
        self.outgoing.layer.cornerRadius = outgoingRadius
        self.outgoingText.frame = self.outgoing.bounds.insetBy(dx: 8.0, dy: 6.0)

        self.outgoingTail?.removeFromSuperlayer()
        self.outgoingTail = nil
        if shapes.outgoingBubble.hasTail {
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
        self.reaction.layer.cornerRadius = 10.0
        self.reactionText.frame = self.reaction.bounds

        self.inputBar.frame = CGRect(x: 12.0, y: 164.0, width: max(0.0, width - 24.0), height: 20.0)
        self.inputBar.layer.cornerRadius = min(shapes.input, 10.0)
        let fieldWidth = max(0.0, self.inputBar.bounds.width - 32.0)
        self.inputField.frame = CGRect(x: 4.0, y: 3.0, width: fieldWidth, height: 14.0)
        self.sendButton.frame = CGRect(x: self.inputBar.bounds.width - 24.0, y: 3.0, width: 18.0, height: 14.0)
        self.sendButton.layer.cornerRadius = tokens.style == .iMessage ? 7.0 : min(shapes.button, 4.0)
        self.inputHint.frame = self.inputField.bounds

        return ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: 206.0), insets: .zero)
    }
}
