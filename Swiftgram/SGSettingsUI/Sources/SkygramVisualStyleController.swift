import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import ItemListUI
import SGItemListUI
import SGSimpleSettings

private func styleTitle(_ style: SkygramVisualStyle, russian: Bool) -> String {
    switch style {
    case .skygram: return "Skygram"
    case .material: return "Material Expressive"
    case .nothing: return "Nothing"
    case .classic: return russian ? "Классический Telegram" : "Classic Telegram"
    case .iMessage: return "iMessage"
    }
}

private final class StyleArguments {
    let select: (SkygramVisualStyle) -> Void
    let selectAccent: (Int) -> Void
    let selectShape: (SkygramBubbleShape) -> Void
    let setBrightness: (Int32) -> Void
    let setSaturation: (Int32) -> Void
    let togglePreview: () -> Void
    init(select: @escaping (SkygramVisualStyle) -> Void, selectAccent: @escaping (Int) -> Void, selectShape: @escaping (SkygramBubbleShape) -> Void, setBrightness: @escaping (Int32) -> Void, setSaturation: @escaping (Int32) -> Void, togglePreview: @escaping () -> Void) { self.select = select; self.selectAccent = selectAccent; self.selectShape = selectShape; self.setBrightness = setBrightness; self.setSaturation = setSaturation; self.togglePreview = togglePreview }
}

private enum StyleEntry: ItemListNodeEntry {
    case preview(SkygramVisualStyle, Bool, Int, SkygramBubbleShape, Int32, Int32)
    case option(Int, SkygramVisualStyle, String, Bool)
    case previewMode(String)
    case accent(Int, String, Bool)
    case adjustmentLabel(Int, String)
    case adjustment(Int, Int32, Bool)
    case shape(Int, SkygramBubbleShape, String, Bool)
    case footer(String)

    var section: ItemListSectionId { return 0 }
    var stableId: Int {
        switch self { case .preview: return 0; case let .option(id, _, _, _): return id; case .previewMode: return 10; case let .accent(index, _, _): return 11 + index; case let .adjustmentLabel(id, _), let .adjustment(id, _, _): return id; case let .shape(index, _, _, _): return 30 + index; case .footer: return 40 }
    }
    static func < (lhs: StyleEntry, rhs: StyleEntry) -> Bool { return lhs.stableId < rhs.stableId }
    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        switch self {
        case let .preview(style, dark, accent, shape, brightness, saturation):
            return StylePreviewItem(style: style, dark: dark, accent: accent, shape: shape, brightness: brightness, saturation: saturation, sectionId: section)
        case let .option(_, style, title, selected):
            let arguments = arguments as! StyleArguments
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: (selected ? "✓  " : "      ") + title, kind: selected ? .generic : .neutral, alignment: .natural, sectionId: section, style: .blocks, action: { arguments.select(style) })
        case let .previewMode(title):
            let arguments = arguments as! StyleArguments
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: section, style: .blocks, action: arguments.togglePreview)
        case let .accent(index, title, selected):
            let arguments = arguments as! StyleArguments
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: (selected ? "✓  " : "      ") + title, kind: selected ? .generic : .neutral, alignment: .natural, sectionId: section, style: .blocks, action: { arguments.selectAccent(index) })
        case let .adjustmentLabel(_, title):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: title, sectionId: section)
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
        let observer = NotificationCenter.default.addObserver(forName: SkygramVisualStyle.didChange, object: nil, queue: .main) { _ in subscriber.putNext(0) }
        return ActionDisposable { NotificationCenter.default.removeObserver(observer) }
    }
    var previewDarkValue = context.sharedContext.currentPresentationData.with { $0.theme.overallDarkAppearance }
    let previewDark = ValuePromise<Bool>(previewDarkValue, ignoreRepeated: true)
    let arguments = StyleArguments(select: { SkygramVisualStyle.select($0) }, selectAccent: { SkygramVisualStyle.selectAccent($0) }, selectShape: { SkygramVisualStyle.selectBubbleShape($0) }, setBrightness: { SkygramVisualStyle.setMaterialBrightness($0) }, setSaturation: { SkygramVisualStyle.setMaterialSaturation($0) }, togglePreview: {
        previewDarkValue.toggle()
        previewDark.set(previewDarkValue)
    })
    let signal = combineLatest(context.sharedContext.presentationData, changes, previewDark.get())
    |> deliverOnMainQueue
    |> map { data, _, isPreviewDark -> (ItemListControllerState, (ItemListNodeState, StyleArguments)) in
        let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        let selected = SkygramVisualStyle.selected
        let accent = SkygramVisualStyle.accent
        let shape = SkygramVisualStyle.bubbleShape
        let brightness = SkygramVisualStyle.materialBrightness
        let saturation = SkygramVisualStyle.materialSaturation
        var entries: [StyleEntry] = [.preview(selected, isPreviewDark, accent, shape, brightness, saturation)]
        for (index, style) in SkygramVisualStyle.allCases.enumerated() {
            entries.append(.option(index + 1, style, styleTitle(style, russian: russian), selected == style))
        }
        entries.append(.previewMode(russian ? (isPreviewDark ? "Превью: тёмное · переключить" : "Превью: светлое · переключить") : (isPreviewDark ? "Preview: dark · switch" : "Preview: light · switch")))
        if selected == .material || selected == .nothing {
            let names = selected == .material ? (russian ? ["Фиолетовый", "Синий", "Зелёный", "Розовый", "Золотой", "Бирюзовый", "Коралловый", "Индиго"] : ["Purple", "Blue", "Green", "Pink", "Gold", "Teal", "Coral", "Indigo"]) : (russian ? ["Красный", "Монохромный", "Янтарный"] : ["Red", "Monochrome", "Amber"])
            for (index, name) in names.enumerated() {
                entries.append(.accent(index, (russian ? "Акцент: " : "Accent: ") + name, index == accent))
            }
        }
        if selected == .material {
            entries.append(.adjustmentLabel(20, russian ? "ЯРКОСТЬ КАРТОЧЕК" : "CARD BRIGHTNESS"))
            entries.append(.adjustment(21, brightness, true))
            entries.append(.adjustmentLabel(22, russian ? "НАСЫЩЕННОСТЬ" : "SATURATION"))
            entries.append(.adjustment(23, saturation, false))
        }
        let shapeNames = russian ? ["Форма сообщений: как в стиле", "Форма сообщений: округлая", "Форма сообщений: прямоугольная"] : ["Message shape: style default", "Message shape: rounded", "Message shape: rectangular"]
        for (index, option) in SkygramBubbleShape.allCases.enumerated() {
            entries.append(.shape(index, option, shapeNames[index], option == shape))
        }
        let pending = selected != SkygramVisualStyle.atLaunch || (selected == .classic) != AyuLegacyUILaunch.isEnabled || ((selected == .material || selected == .nothing) && accent != SkygramVisualStyle.accentAtLaunch) || shape != SkygramVisualStyle.bubbleShapeAtLaunch || (selected == .material && (brightness != SkygramVisualStyle.materialBrightnessAtLaunch || saturation != SkygramVisualStyle.materialSaturationAtLaunch))
        let footer = russian ? "Предпросмотр приблизительный. Стиль применяется после перезапуска. В iMessage фон и пузыри меняются временно; ваши настройки сохраняются. Системные и отдельные встроенные экраны могут отличаться." : "Preview is illustrative. The style applies after restarting. iMessage temporarily changes the wallpaper and bubbles; your settings are preserved. System and some built-in screens may differ."
        entries.append(.footer(pending ? (russian ? "Перезапустите Skygram, чтобы применить стиль.\n\n" : "Restart Skygram to apply the style.\n\n") + footer : footer))
        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text(russian ? "Стиль интерфейса" : "Interface style"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks, animateChanges: true), arguments))
    }
    return ItemListController(context: context, state: signal)
}

private final class StylePreviewItem: ListViewItem, ItemListItem {
    let style: SkygramVisualStyle
    let dark: Bool
    let accent: Int
    let shape: SkygramBubbleShape
    let brightness: Int32
    let saturation: Int32
    let sectionId: ItemListSectionId
    var isAlwaysPlain: Bool { return true }
    init(style: SkygramVisualStyle, dark: Bool, accent: Int, shape: SkygramBubbleShape, brightness: Int32, saturation: Int32, sectionId: ItemListSectionId) { self.style = style; self.dark = dark; self.accent = accent; self.shape = shape; self.brightness = brightness; self.saturation = saturation; self.sectionId = sectionId }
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
    private let bar = UIView()
    private let avatar = UIView()
    private let label = UILabel()
    private let incoming = UILabel()
    private let outgoing = UILabel()
    private let tabBar = UIView()
    private let tabSelection = UIView()
    private let tabIcons: [UIImageView] = ["person.2", "bubble.left.and.bubble.right", "music.note", "gearshape"].map { UIImageView(image: UIImage(systemName: $0)) }
    init() {
        super.init(layerBacked: false)
        panel.clipsToBounds = true
        panel.layer.cornerRadius = 16.0
        label.font = .systemFont(ofSize: 14.0, weight: .semibold)
        incoming.font = .systemFont(ofSize: 13.0)
        outgoing.font = .systemFont(ofSize: 13.0)
        incoming.textAlignment = .center
        outgoing.textAlignment = .center
        incoming.clipsToBounds = true
        outgoing.clipsToBounds = true
        avatar.layer.cornerRadius = 12.0
        label.text = "Skygram"
        incoming.text = "Привет!"
        outgoing.text = "Hello!"
        view.addSubview(panel)
        panel.addSubview(bar)
        bar.addSubview(avatar)
        bar.addSubview(label)
        panel.addSubview(incoming)
        panel.addSubview(outgoing)
        panel.addSubview(tabBar)
        tabBar.addSubview(tabSelection)
        for icon in tabIcons {
            icon.contentMode = .scaleAspectFit
            tabBar.addSubview(icon)
        }
        panel.isAccessibilityElement = true
        panel.accessibilityLabel = "Skygram · preview"
    }
    func update(_ item: StylePreviewItem, params: ListViewItemLayoutParams) -> ListViewItemNodeLayout {
        let dark = item.dark
        let style = item.style
        let isCustom = style == .material || style == .nothing || style == .iMessage
        let spec = SkygramStyleSpecs.spec(for: style, dark: dark, accent: item.accent, brightness: item.brightness, saturation: item.saturation)
        let background = isCustom ? spec.background : UIColor(rgb: dark ? 0x263442 : 0xddeaf5)
        let surface = isCustom ? spec.surface : UIColor(rgb: dark ? 0x252525 : 0xffffff)
        let accent = isCustom ? spec.accent : UIColor(rgb: 0x2481cc)
        let text = isCustom ? spec.foreground : UIColor(rgb: dark ? 0xf4f1f5 : 0x1b1b1d)
        let incomingText = isCustom ? spec.incomingText : text
        let outgoingText = isCustom ? spec.outgoingText : text
        let incomingFill = isCustom ? spec.incomingFill : surface
        let outgoingFill = isCustom ? spec.outgoingFill : UIColor(rgb: dark ? 0x3f657e : 0xd0edc2)
        panel.backgroundColor = background
        bar.backgroundColor = surface
        avatar.backgroundColor = accent
        label.textColor = text
        incoming.textColor = incomingText
        outgoing.textColor = outgoingText
        incoming.backgroundColor = incomingFill
        outgoing.backgroundColor = outgoingFill
        tabBar.backgroundColor = surface
        tabSelection.backgroundColor = accent.withAlphaComponent(spec.tabIndicator == .underline ? 1.0 : 0.16)
        label.font = spec.monospacedTitles ? .monospacedSystemFont(ofSize: 14.0, weight: spec.titleWeight.uiFontWeight) : .systemFont(ofSize: 14.0, weight: spec.titleWeight.uiFontWeight)
        avatar.layer.cornerRadius = spec.monospacedTitles ? 4.0 : 12.0
        incoming.layer.cornerRadius = item.shape == .rounded ? 16.0 : (item.shape == .square ? 6.0 : (isCustom ? min(16.0, spec.bubbleCorner) : 14.0))
        outgoing.layer.cornerRadius = incoming.layer.cornerRadius
        let width = max(1.0, params.width - params.leftInset - params.rightInset - 32.0)
        panel.frame = CGRect(x: params.leftInset + 16.0, y: 8.0, width: width, height: 190.0)
        bar.frame = CGRect(x: 0.0, y: 0.0, width: width, height: 45.0)
        avatar.frame = CGRect(x: 13.0, y: 10.0, width: 24.0, height: 24.0)
        label.frame = CGRect(x: 46.0, y: 0.0, width: max(1.0, width - 58.0), height: 45.0)
        let bubbleWidth = min(130.0, max(1.0, width - 24.0))
        incoming.frame = CGRect(x: 12.0, y: 57.0, width: bubbleWidth, height: 32.0)
        outgoing.frame = CGRect(x: max(12.0, width - bubbleWidth - 12.0), y: 101.0, width: bubbleWidth, height: 32.0)
        tabBar.frame = CGRect(x: 0.0, y: 146.0, width: width, height: 44.0)
        let tabWidth = width / CGFloat(tabIcons.count)
        for (index, icon) in tabIcons.enumerated() {
            icon.frame = CGRect(x: tabWidth * CGFloat(index) + floor((tabWidth - 20.0) / 2.0), y: 10.0, width: 20.0, height: 20.0)
            icon.tintColor = index == 1 ? accent : text.withAlphaComponent(0.55)
        }
        let underline = spec.tabIndicator == .underline
        let indicatorWidth = min(tabWidth - 4.0, underline ? 18.0 : 50.0)
        let indicatorHeight: CGFloat = underline ? 3.0 : 30.0
        tabSelection.frame = CGRect(x: tabWidth + floor((tabWidth - indicatorWidth) / 2.0), y: underline ? 37.0 : 5.0, width: max(0.0, indicatorWidth), height: indicatorHeight)
        tabSelection.layer.cornerRadius = underline ? 0.0 : indicatorHeight / 2.0
        tabSelection.isHidden = spec.tabIndicator == .none
        return ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: 206.0), insets: .zero)
    }
}
