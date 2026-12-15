import UIKit
import ComponentFlow
import Display
import GlassBackgroundComponent
import TabSelectorComponent
import TelegramPresentationData

/// Same scrolling selector as Telegram's media panes. Keep the content
/// scrollable on small phones instead of truncating the section names.
public final class SkygramSectionTabs: UIView {
    private let selector = ComponentView<Empty>()
    private let panel = GlassBackgroundView()
    private let titles: [String]
    private let symbols: [String]
    private var theme: PresentationTheme
    private var glass: Bool
    private var font: UIFont
    private var accent: UIColor
    private var surface: UIColor
    private var animateSelection = false
    public var selectedIndexChanged: ((Int) -> Void)?
    public var selectedIndex = 0 {
        didSet {
            if oldValue != selectedIndex {
                animateSelection = window != nil
                setNeedsLayout()
            }
        }
    }

    public init(titles: [String], symbols: [String] = [], theme: PresentationTheme, glass: Bool) {
        self.symbols = symbols
        self.titles = titles
        self.theme = theme
        self.glass = glass
        self.font = Font.semibold(14)
        self.accent = theme.list.itemAccentColor
        self.surface = theme.list.itemBlocksBackgroundColor
        super.init(frame: .zero)
        panel.isUserInteractionEnabled = false
        addSubview(panel)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshSurface), name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public func update(theme: PresentationTheme, glass: Bool, font: UIFont, accent: UIColor, surface: UIColor) {
        self.theme = theme
        self.glass = glass
        self.font = font
        self.accent = accent
        self.surface = surface
        setNeedsLayout()
    }

    @objc private func refreshSurface() { setNeedsLayout() }

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 8, bounds.height > 8 else { return }
        let useGlass = glass && !UIAccessibility.isReduceTransparencyEnabled
        layer.cornerRadius = bounds.height / 2
        backgroundColor = useGlass ? .clear : surface.withAlphaComponent(1)
        layer.borderWidth = UIAccessibility.isReduceTransparencyEnabled ? 1 : 0
        layer.borderColor = UIColor(white: 0.53, alpha: 1).cgColor
        panel.isHidden = !useGlass
        if useGlass {
            panel.frame = bounds
            panel.update(size: bounds.size, cornerRadius: layer.cornerRadius, isDark: theme.overallDarkAppearance, tintColor: .init(kind: .panel), transition: .immediate)
        }
        let transition: ComponentTransition = animateSelection && !UIAccessibility.isReduceMotionEnabled ? .easeInOut(duration: 0.19) : .immediate
        animateSelection = false
        let box = bounds.insetBy(dx: 4, dy: 4)
        let size = selector.update(transition: transition, component: AnyComponent(TabSelectorComponent(
            colors: .init(foreground: accent, selection: accent.withAlphaComponent(theme.overallDarkAppearance ? 0.23 : 0.13), normal: theme.list.itemPrimaryTextColor),
            theme: theme, style: useGlass ? .glass : .legacy,
            customLayout: .init(font: font, spacing: 2, innerSpacing: 10, fillWidth: true, height: box.height),
            items: titles.enumerated().map { index, text in
                guard symbols.indices.contains(index) else { return TabSelectorComponent.Item(id: index, title: text) }
                let label = NortGramTabLabel(text: text, icon: symbols[index], font: font, normal: theme.list.itemPrimaryTextColor, accent: accent)
                return TabSelectorComponent.Item(id: index, content: .component(AnyComponent(label)))
            },
            selectedId: selectedIndex, setSelectedId: { [weak self] id in
                guard let self, let index = id.base as? Int, self.titles.indices.contains(index), self.selectedIndex != index else { return }
                self.selectedIndex = index
                self.selectedIndexChanged?(index)
            }
        )), environment: {}, containerSize: box.size)
        if let view = selector.view {
            if view.superview == nil { addSubview(view) }
            view.frame = CGRect(x: box.minX, y: box.midY - size.height / 2, width: box.width, height: size.height)
        }
    }
}

private final class NortGramTabLabel: Component {
    typealias EnvironmentType = TabSelectorComponent.ItemEnvironment
    let text: String
    let icon: String
    let font: UIFont
    let normal: UIColor
    let accent: UIColor

    init(text: String, icon: String, font: UIFont, normal: UIColor, accent: UIColor) {
        self.text = text
        self.icon = icon
        self.font = font
        self.normal = normal
        self.accent = accent
    }
    static func == (lhs: NortGramTabLabel, rhs: NortGramTabLabel) -> Bool {
        lhs.text == rhs.text && lhs.icon == rhs.icon && lhs.font == rhs.font && lhs.normal == rhs.normal && lhs.accent == rhs.accent
    }
    final class View: UIView {
        let glyph = UIImageView()
        let title = UILabel()
        override init(frame: CGRect) {
            super.init(frame: frame)
            glyph.contentMode = .scaleAspectFit
            addSubview(glyph)
            addSubview(title)
        }
        required init?(coder: NSCoder) { fatalError() }
    }
    func makeView() -> View { View(frame: .zero) }
    func update(view: View, availableSize: CGSize, state: EmptyComponentState, environment: Environment<EnvironmentType>, transition: ComponentTransition) -> CGSize {
        let color = normal.mixedWith(accent, alpha: environment[EnvironmentType.self].value.selectionFraction)
        view.glyph.image = UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        view.glyph.tintColor = color
        view.title.font = font
        view.title.text = text
        view.title.textColor = color
        let left: CGFloat = view.glyph.image == nil ? 0 : 22
        let width = min(availableSize.width, left + ceil(view.title.intrinsicContentSize.width))
        view.glyph.frame = CGRect(x: 0, y: 1, width: 17, height: 18)
        view.title.frame = CGRect(x: left, y: 0, width: max(0, width - left), height: 20)
        return CGSize(width: width, height: 20)
    }
}
