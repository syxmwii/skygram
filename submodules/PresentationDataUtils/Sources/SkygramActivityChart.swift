import AnimatedCountLabelNode
import UIKit
import Display
import AsyncDisplayKit
import ComponentFlow
import TelegramPresentationData
import GlassBackgroundComponent
import SegmentedControlNode
import SGSimpleSettings

public enum SkygramChartMotion {
    public static var light: Bool {
        SkygramChartSettings.light || ProcessInfo.processInfo.isLowPowerModeEnabled || UIAccessibility.isReduceTransparencyEnabled
    }

    public static func animated(_ data: PresentationData) -> Bool {
        !light && !data.reduceMotion && !UIAccessibility.isReduceMotionEnabled && SkygramStyledSurface.motion.enabled
    }
}

public final class SkygramSegments: UIView {
    private let node: SegmentedControlNode
    public var selectedSegmentIndex: Int { node.selectedIndex }
    public var changed: ((Int) -> Void)?

    public init(theme: PresentationTheme, titles: [String], selected: Int) {
        node = SegmentedControlNode(theme: SegmentedControlTheme(theme: theme), items: titles.map { SegmentedControlItem(title: $0) }, selectedIndex: selected)
        super.init(frame: .zero)
        addSubview(node.view)
        node.selectedIndexChanged = { [weak self] index in self?.changed?(index) }
        heightAnchor.constraint(equalToConstant: 40).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        let size = node.updateLayout(.stretchToFill(width: bounds.width), transition: .immediate)
        node.frame = CGRect(x: 0, y: floor((bounds.height - size.height) / 2), width: size.width, height: size.height)
    }
}

public final class SkygramActivityChart: UIView, UIGestureRecognizerDelegate {
    private let data: PresentationData
    private let glass: GlassBackgroundView?
    private let readout = UILabel()
    private let counter = AnimatedCountLabelView(frame: .zero)
    private let caption = UILabel()
    private let stripe = UIView()
    private let sky = CAGradientLayer()
    private var bars: [UIView] = []
    private var ticks: [UILabel] = []
    private var samples: [Double?] = []
    private var times: [String] = []
    private var labels: [String] = []
    private var daylight: [Bool] = []
    private var tint: UIColor
    private var selected = 0
    private var baseline = 0.0
    private var span = 1.0
    private let feedback = HapticFeedback()

    public init(data: PresentationData) {
        self.data = data
        tint = data.theme.list.itemAccentColor
        glass = SkygramChartMotion.light ? nil : GlassBackgroundView()
        super.init(frame: .zero)
        layer.cornerRadius = 24
        if let glass {
            glass.isUserInteractionEnabled = false
            addSubview(glass)
        } else {
            backgroundColor = data.theme.list.itemBlocksBackgroundColor
        }
        sky.cornerRadius = 24
        layer.addSublayer(sky)
        readout.font = .monospacedDigitSystemFont(ofSize: 32, weight: .semibold)
        readout.adjustsFontSizeToFitWidth = true
        readout.textColor = data.theme.list.itemPrimaryTextColor
        caption.font = Font.medium(14)
        caption.textColor = data.theme.list.itemSecondaryTextColor
        caption.adjustsFontSizeToFitWidth = true
        stripe.layer.cornerRadius = 3
        addSubview(stripe)
        addSubview(readout)
        addSubview(counter)
        addSubview(caption)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(track(_:)))
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(track(_:))))
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        let height = heightAnchor.constraint(equalToConstant: 220)
        height.priority = UILayoutPriority(999)
        height.isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public func update(samples: [Double?], times: [String], labels: [String], title: String, tint: UIColor, index: Int? = nil, daylight: [Bool] = [], fromZero: Bool = true, animated: Bool = true) {
        guard !samples.isEmpty, samples.count == times.count, samples.count == labels.count else { return }
        self.samples = samples
        self.times = times
        self.labels = labels
        self.daylight = daylight
        self.tint = tint
        accessibilityLabel = title
        selected = min(samples.count - 1, max(0, index ?? selected))
        let values = samples.compactMap { $0 }
        baseline = fromZero ? min(0, values.min() ?? 0) : (values.min() ?? 0)
        span = max(1, (values.max() ?? 0) - baseline)
        if bars.count != samples.count {
            bars.forEach { $0.removeFromSuperview() }
            ticks.forEach { $0.removeFromSuperview() }
            bars = samples.map { _ in
                let bar = UIView()
                bar.layer.cornerRadius = 3
                addSubview(bar)
                return bar
            }
            ticks = (0..<(samples.count <= 7 ? samples.count : 5)).map { _ in
                let tick = UILabel()
                tick.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
                tick.textColor = data.theme.list.itemSecondaryTextColor
                tick.textAlignment = .center
                addSubview(tick)
                return tick
            }
        }
        refreshSelection(animate: animated && SkygramChartMotion.animated(data))
        setNeedsLayout()
        if animated && window != nil && SkygramChartMotion.animated(data) {
            UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut], animations: { self.layoutIfNeeded() })
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 40, !bars.isEmpty else { return }
        if readout.bounds.width != bounds.width - 58 {
            refreshSelection(animate: false)
        }
        stripe.frame.origin.x = bounds.width - 26
        glass?.frame = bounds
        glass?.update(size: bounds.size, cornerRadius: 24, isDark: data.theme.overallDarkAppearance, tintColor: .init(kind: .panel), transition: .immediate)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sky.frame = bounds
        CATransaction.commit()
        readout.frame = CGRect(x: 20, y: 12, width: bounds.width - 58, height: 40)
        caption.frame = CGRect(x: 20, y: 54, width: bounds.width - 58, height: 20)
        let width = bounds.width - 32
        let step = width / CGFloat(bars.count)
        for (i, bar) in bars.enumerated() {
            let height = samples[i].map { 4 + 94 * CGFloat(($0 - baseline) / span) } ?? 2
            bar.frame = CGRect(x: 17 + CGFloat(i) * step, y: 183 - height, width: max(1, step - 3), height: height)
        }
        for (i, tick) in ticks.enumerated() {
            let k = Int((Double(i * (bars.count - 1)) / Double(max(1, ticks.count - 1))).rounded())
            tick.text = times[k]
            tick.frame = CGRect(x: min(bounds.width - 52, max(4, bars[k].center.x - 24)), y: 189, width: 48, height: 18)
        }
    }

    private func refreshSelection(animate: Bool) {
        let value = labels[selected]
        let width = bounds.width - 58
        let numeric = value.first?.isNumber == true || value.hasPrefix("-")
        let useCounter = numeric && width >= 176 && !SkygramChartMotion.light
        counter.isHidden = !useCounter
        readout.isHidden = useCounter
        if useCounter {
            let text = NSAttributedString(string: value, attributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: 32, weight: .semibold), .foregroundColor: data.theme.list.itemPrimaryTextColor])
            let number = Int(exactly: ((samples[selected] ?? 0) * 10).rounded()) ?? 0
            let layout = counter.update(size: CGSize(width: width, height: 44), segments: [.number(number, text)], transition: animate ? .animated(duration: 0.25, curve: .easeInOut) : .immediate)
            counter.frame = CGRect(x: 20, y: floor(32 - layout.size.height / 2), width: layout.size.width, height: layout.size.height)
        } else {
            readout.text = value
        }
        caption.text = times[selected] + " · " + (accessibilityLabel ?? "")
        accessibilityValue = times[selected] + ", " + value
        let fraction = samples[selected].map { CGFloat(($0 - baseline) / span) } ?? 0
        stripe.backgroundColor = tint
        stripe.frame = CGRect(x: max(0, bounds.width - 26), y: 66 - 46 * fraction, width: 6, height: 6 + 46 * fraction)
        for (i, bar) in bars.enumerated() {
            bar.backgroundColor = tint.withAlphaComponent(samples[i] == nil ? 0.12 : (i == selected ? 1 : 0.36))
        }
        if daylight.indices.contains(selected), !SkygramChartMotion.light {
            let color = daylight[selected] ? UIColor.systemOrange : UIColor.systemIndigo
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            sky.colors = [color.withAlphaComponent(0.20).cgColor, color.withAlphaComponent(0).cgColor]
            CATransaction.commit()
        }
    }

    public override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: self)
        return abs(velocity.x) > abs(velocity.y)
    }

    @objc private func track(_ gesture: UIGestureRecognizer) {
        guard gesture.state == .began || gesture.state == .changed || gesture.state == .ended else { return }
        let x = gesture.location(in: self).x - 16
        if let index = SkygramChartSettings.index(x: Double(x), width: Double(bounds.width - 32), count: samples.count) {
            select(index)
        }
    }

    private func select(_ index: Int) {
        guard samples.indices.contains(index), index != selected else { return }
        selected = index
        refreshSelection(animate: false)
        if SkygramChartMotion.animated(data) { feedback.tap() }
    }

    public override func accessibilityIncrement() { select(selected + 1) }
    public override func accessibilityDecrement() { select(selected - 1) }
}
