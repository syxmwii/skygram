import Foundation
import UIKit
import Display
import SwiftSignalKit
import ItemListUI
import AppBundle
import SGSimpleSettings
import GlassBackgroundComponent

struct NortGramChipAction {
    let title: String
    let symbol: String?
    let selected: Bool
    let enabled: Bool
    let toggle: () -> Void
    let unpin: () -> Void
}

private final class NortGramFavoriteButton: UIControl {
    private let glass = GlassBackgroundView()
    private let glyph = UIImageView()
    private let label = UILabel()
    private var action: NortGramChipAction?

    override init(frame: CGRect) {
        super.init(frame: frame)
        glass.isUserInteractionEnabled = false
        glyph.contentMode = .scaleAspectFit
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        addSubview(glass)
        addSubview(glyph)
        addSubview(label)
        isAccessibilityElement = true
        addTarget(self, action: #selector(tap), for: .touchUpInside)
        addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(hold(_:))))
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func tap() { SkygramTapSound.play(); action?.toggle() }
    @objc private func hold(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began { action?.unpin() }
    }
    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.7 : 1 }
    }
    func configure(_ chip: NortGramChipAction, data: ItemListPresentationData, x: CGFloat) {
        let changed = action?.title == chip.title && action?.selected != chip.selected
        action = chip
        isEnabled = chip.enabled
        accessibilityLabel = chip.title
        accessibilityTraits = chip.selected ? [.selected, .button] : .button
        if !chip.enabled { accessibilityTraits.insert(.notEnabled) }
        let theme = data.theme
        label.text = chip.title
        let config = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        glyph.image = chip.symbol.flatMap { UIImage(systemName: $0, withConfiguration: config) }
        let color = chip.enabled ? (chip.selected ? theme.list.itemCheckColors.foregroundColor : theme.list.itemPrimaryTextColor) : theme.list.itemSecondaryTextColor
        glyph.tintColor = color
        label.textColor = color
        let left: CGFloat = glyph.image == nil ? 13 : 36
        let width = ceil(label.intrinsicContentSize.width)
        frame = CGRect(x: x, y: 0, width: left + width + 13, height: 44)
        label.frame = CGRect(x: left, y: 0, width: width, height: 44)
        glyph.frame = CGRect(x: 12, y: 13, width: 18, height: 18)
        glass.frame = bounds.insetBy(dx: 0, dy: 5)
        let material = DesignStyle.current == .materialExpressive
        glass.isHidden = material
        if material {
            let colors = ThemeTokensProvider.current(dark: theme.overallDarkAppearance).colors
            let ink = chip.selected ? colors.onAccentContainer : colors.text
            glyph.tintColor = chip.enabled ? ink : colors.secondaryText
            label.textColor = glyph.tintColor
            layer.cornerRadius = chip.selected ? 16 : 12
            layer.borderWidth = chip.selected ? 0 : 1 / UIScreen.main.scale
            layer.borderColor = colors.outline.cgColor
            backgroundColor = chip.selected ? colors.accentContainer : colors.surfaceContainerHigh
            return
        }
        layer.borderWidth = 0
        backgroundColor = .clear
        let tint: GlassBackgroundView.TintColor = chip.selected ? .init(kind: .custom(style: .default, color: theme.list.itemCheckColors.fillColor)) : .init(kind: .panel)
        glass.update(size: glass.bounds.size, cornerRadius: 17, isDark: theme.overallDarkAppearance, tintColor: tint, transition: changed && !UIAccessibility.isReduceMotionEnabled ? .easeInOut(duration: 0.16) : .immediate)
    }
}

/// Rounded, Settings-style icon with a white SF Symbol (iOS 13+).
func ayuGramFittedRowImage(_ image: UIImage?) -> UIImage? {
    guard let image, image.size.width > 0.0, image.size.height > 0.0 else {
        return nil
    }
    let size = CGSize(width: 29.0, height: 29.0)
    if image.size == size {
        return image
    }
    return UIGraphicsImageRenderer(size: size).image { _ in
        image.draw(in: CGRect(origin: .zero, size: size))
    }
}

func ayuGramRowIcon(_ symbol: String, color: UIColor, dark: Bool = false) -> UIImage {
    let color = AyuGramAdaptiveIcons.resolve(color)
    let size = CGSize(width: 29.0, height: 29.0)
    return UIGraphicsImageRenderer(size: size).image { _ in
        let pack = SkygramDetail.iconPack
        let style: SkygramVisualStyle = pack == 1 ? .classic : pack == 2 ? .material : pack == 3 ? .nothing : SkygramVisualStyle.current
        let colors = ThemeTokensProvider.current(dark: dark).colors
        let fill = style == .material ? colors.accentContainer : (style == .nothing ? UIColor(white: 0.18, alpha: 1.0) : color)
        fill.setFill()
        let radius: CGFloat = style == .material ? (symbol.contains("person") || symbol.contains("bubble") ? 14.5 : 10) : (style == .nothing ? 3.0 : 7.0)
        UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: radius).fill()
        let configuration = UIImage.SymbolConfiguration(pointSize: 14.0, weight: style == .nothing ? .light : (style == .material ? .bold : .semibold))
        let outline = symbol.replacingOccurrences(of: ".fill", with: "")
        var preferred = style == .nothing || pack == 1 ? outline : symbol
        var custom: UIImage?
        if pack == 4 {
            if let bytes = SkygramIconPack.bitmap(symbol) {
                custom = UIImage(data: bytes, scale: 3)
            } else if let mapped = SkygramIconPack.installed?.symbols[symbol] {
                preferred = mapped
            }
        }
        guard let glyph = (custom ?? UIImage(systemName: preferred, withConfiguration: configuration) ?? UIImage(systemName: symbol, withConfiguration: configuration))?.withTintColor(style == .material ? colors.onAccentContainer : .white, renderingMode: .alwaysOriginal) else {
            return
        }
        let fitted = glyph.size.width > 0.0 && glyph.size.height > 0.0 ? min(1.0, min(19.0 / glyph.size.width, 19.0 / glyph.size.height)) : 1.0
        let glyphSize = CGSize(width: glyph.size.width * fitted, height: glyph.size.height * fitted)
        glyph.draw(in: CGRect(x: (size.width - glyphSize.width) / 2.0, y: (size.height - glyphSize.height) / 2.0, width: glyphSize.width, height: glyphSize.height))
    }
}

/// A bundled picture cut to the same rounded square as the symbol icons.
func ayuGramRowImage(_ name: String) -> UIImage? {
    guard let image = UIImage(bundleImageName: name) else {
        return nil
    }
    let size = CGSize(width: 29.0, height: 29.0)
    return UIGraphicsImageRenderer(size: size).image { _ in
        UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 7.0).addClip()
        image.draw(in: CGRect(origin: .zero, size: size))
    }
}

enum AyuGramRowColor {
    static let purple = UIColor(red: 0.50, green: 0.30, blue: 0.95, alpha: 1.0)
    static let indigo = UIColor(red: 0.35, green: 0.34, blue: 0.84, alpha: 1.0)
    static let blue = UIColor(red: 0.0, green: 0.48, blue: 1.0, alpha: 1.0)
    static let teal = UIColor(red: 0.19, green: 0.69, blue: 0.78, alpha: 1.0)
    static let green = UIColor(red: 0.20, green: 0.78, blue: 0.35, alpha: 1.0)
    static let orange = UIColor(red: 1.0, green: 0.58, blue: 0.0, alpha: 1.0)
    static let red = UIColor(red: 1.0, green: 0.23, blue: 0.19, alpha: 1.0)
    static let pink = UIColor(red: 1.0, green: 0.18, blue: 0.33, alpha: 1.0)
    static let gray = UIColor(red: 0.56, green: 0.56, blue: 0.58, alpha: 1.0)
}

/// The app identity shown above the settings list.
final class AyuGramSettingsHeroItem: ListViewItem, ItemListItem {
    let data: ItemListPresentationData
    let title: String
    let sectionId: ItemListSectionId
    var isAlwaysPlain: Bool { true }

    let chips: [NortGramChipAction]
    let admin: () -> Void
    init(data: ItemListPresentationData, title: String, sectionId: ItemListSectionId, chips: [NortGramChipAction], admin: @escaping () -> Void) {
        self.chips = chips
        self.admin = admin
        self.data = data
        self.title = title
        self.sectionId = sectionId
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        Queue.mainQueue().async {
            let node = AyuGramSettingsHeroNode()
            let layout = node.update(self, params: params)
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            completion(node, { (nil, { _ in }) })
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let node = node() as? AyuGramSettingsHeroNode else { return }
            completion(node.update(self, params: params), { _ in })
        }
    }
}

private final class AyuGramSettingsHeroNode: ListViewItemNode {
    private var admin: (() -> Void)?
    @objc private func revealAdmin() {
        if !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.1, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
                self.iconView.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
            }, completion: { [weak self] _ in
                UIView.animate(withDuration: 0.18) { self?.iconView.transform = .identity }
            })
        }
        self.admin?()
    }
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let versionLabel = UILabel()
    private let strip = UIScrollView()
    private var chips: [NortGramFavoriteButton] = []

    init() {
        super.init(layerBacked: false)
        iconView.image = UIImage(bundleImageName: "SkygramIcon")
        iconView.contentMode = .scaleAspectFit
        iconView.layer.cornerRadius = 21.0
        iconView.clipsToBounds = true
        titleLabel.font = .systemFont(ofSize: 20.0, weight: .semibold)
        titleLabel.textAlignment = .center
        versionLabel.font = .systemFont(ofSize: 14.0)
        versionLabel.textAlignment = .center
        iconView.isUserInteractionEnabled = true
        let gesture = UITapGestureRecognizer(target: self, action: #selector(self.revealAdmin))
        gesture.numberOfTapsRequired = 5
        iconView.addGestureRecognizer(gesture)
        view.addSubview(iconView)
        view.addSubview(titleLabel)
        view.addSubview(versionLabel)
        strip.showsHorizontalScrollIndicator = false
        strip.alwaysBounceHorizontal = false
        strip.contentInsetAdjustmentBehavior = .never
        view.addSubview(strip)
        titleLabel.isAccessibilityElement = true
    }

    func update(_ item: AyuGramSettingsHeroItem, params: ListViewItemLayoutParams) -> ListViewItemNodeLayout {
        let centerX = params.leftInset + (params.width - params.leftInset - params.rightInset) / 2.0
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        switch DesignStyle.current {
        case .nothing:
            iconView.layer.cornerRadius = 9
            titleLabel.font = .monospacedSystemFont(ofSize: 20, weight: .medium)
            versionLabel.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        case .materialExpressive:
            iconView.layer.cornerRadius = 30
            titleLabel.font = .systemFont(ofSize: 22, weight: .bold)
            versionLabel.font = .systemFont(ofSize: 14, weight: .medium)
        case .classic, .iMessage, .telegramX:
            iconView.layer.cornerRadius = 21
            titleLabel.font = .systemFont(ofSize: 20, weight: .semibold)
            versionLabel.font = .systemFont(ofSize: 14)
        }
        self.admin = item.admin
        titleLabel.text = item.title
        titleLabel.textColor = item.data.theme.list.itemPrimaryTextColor
        versionLabel.text = version
        versionLabel.textColor = item.data.theme.list.itemSecondaryTextColor
        iconView.frame = CGRect(x: centerX - 44.0, y: 12.0, width: 88.0, height: 88.0)
        titleLabel.frame = CGRect(x: params.leftInset, y: 110.0, width: params.width - params.leftInset - params.rightInset, height: 26.0)
        versionLabel.frame = CGRect(x: params.leftInset, y: 138.0, width: params.width - params.leftInset - params.rightInset, height: 20.0)
        strip.isHidden = item.chips.isEmpty
        strip.frame = CGRect(x: params.leftInset, y: 164, width: titleLabel.bounds.width, height: 44)
        while chips.count > item.chips.count { chips.removeLast().removeFromSuperview() }
        var x: CGFloat = 16
        for (index, action) in item.chips.enumerated() {
            if index == chips.count {
                let button = NortGramFavoriteButton(frame: .zero)
                strip.addSubview(button)
                chips.append(button)
            }
            chips[index].configure(action, data: item.data, x: x)
            x = chips[index].frame.maxX + 8
        }
        strip.contentSize = CGSize(width: x + 8, height: 44)
        strip.contentOffset.x = min(max(0, strip.contentOffset.x), max(0, strip.contentSize.width - strip.bounds.width))
        versionLabel.isAccessibilityElement = false
        titleLabel.accessibilityLabel = version.isEmpty ? item.title : "\(item.title), \(version)"
        return ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: item.chips.isEmpty ? 174.0 : 219.0), insets: .zero)
    }
}
