import Display
import UIKit
import TelegramPresentationData
import TelegramCore
import SGSimpleSettings

enum NortGramAssistantAction {
    case microphone, recordAndSend, send, loading, stopStream

    init(text: String, hasPhoto: Bool, recording: Bool, loading: Bool, streaming: Bool) {
        if recording {
            self = .recordAndSend
        } else if streaming {
            self = .stopStream
        } else if loading {
            self = .loading
        } else if hasPhoto || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self = .send
        } else {
            self = .microphone
        }
    }
}

// Render once per presentation change. The stretchable images keep Telegram's tail geometry.
struct NortGramAssistantBubbles {
    private let variants: [UIImage?]

    func image(outgoing: Bool, above: Bool, below: Bool) -> UIImage? {
        return variants[(outgoing ? 4 : 0) + (above ? 1 : 0) + (below ? 2 : 0)]
    }

    init(_ data: PresentationData) {
        let corners = data.chatBubbleCorners
        let effects = AyuGramSettings.shared.effects
        func make(_ incoming: Bool, _ neighbors: MessageBubbleImageNeighbors) -> UIImage? {
            guard corners.bubbleMode else { return nil }
            let colors = incoming ? data.theme.chat.message.incoming : data.theme.chat.message.outgoing
            let bubble = data.chatWallpaper.isEmpty ? colors.bubble.withoutWallpaper : colors.bubble.withWallpaper
            return messageBubbleImage(
                maxCornerRadius: corners.mainRadius, minCornerRadius: corners.auxiliaryRadius,
                incoming: incoming, fillColor: bubble.fill.first ?? data.theme.list.itemBlocksBackgroundColor,
                strokeColor: effects.enabled && effects.bubbleOutline ? colors.primaryTextColor.withAlphaComponent(0.32) : bubble.stroke, neighbors: neighbors, theme: data.theme.chat,
                wallpaper: data.chatWallpaper, knockout: false, alwaysFillColor: true, tail: corners.hasTails
            )
        }
        let shapes: [MessageBubbleImageNeighbors] = [.none, .bottom, .top(side: false), .both]
        self.variants = [true, false].flatMap { incoming in shapes.map { make(incoming, $0) } }
    }
}

func nortGramAssistantMotion(_ data: PresentationData) -> Bool {
    return !data.reduceMotion && !UIAccessibility.isReduceMotionEnabled && SkygramStyledSurface.motion.enabled
}

// A single gradient and a small mask, independent of the text view's layout.
final class NortGramVoiceMeter: UIView {
    private let timeLabel = UILabel()
    private let gradient = CAGradientLayer()
    private let waveform = CAShapeLayer()
    private let dot = UIView()
    private var levels = [CGFloat](repeating: 0.0, count: 72)
    private var lastSecond = -1
    private var reduced = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.isUserInteractionEnabled = false
        self.timeLabel.font = .monospacedDigitSystemFont(ofSize: 15.0, weight: .medium)
        self.dot.layer.cornerRadius = 4.0
        self.addSubview(self.dot)
        self.addSubview(self.timeLabel)
        self.gradient.startPoint = CGPoint(x: 0.0, y: 0.5)
        self.gradient.endPoint = CGPoint(x: 1.0, y: 0.5)
        self.gradient.mask = self.waveform
        self.layer.addSublayer(self.gradient)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(_ data: PresentationData) {
        let panel = data.theme.chat.inputPanel
        self.timeLabel.textColor = panel.inputTextColor
        self.dot.backgroundColor = panel.mediaRecordingDotColor
        self.gradient.colors = [panel.panelControlAccentColor.cgColor, UIColor.systemIndigo.cgColor, UIColor.systemPink.cgColor]
        self.reduced = !nortGramAssistantMotion(data)
        self.setNeedsLayout()
    }

    func reset() {
        self.levels = Array(repeating: 0, count: self.levels.count)
        self.lastSecond = -1
        self.update(seconds: 0, power: -160)
        self.setNeedsLayout()
    }

    func update(seconds: TimeInterval, power: Float) {
        let second = Int(seconds)
        if self.lastSecond != second {
            self.lastSecond = second
            self.timeLabel.text = String(format: "%d:%02d", second / 60, second % 60)
        }
        guard !self.reduced else { return }
        self.levels.removeFirst()
        self.levels.append(CGFloat(max(0, min(1, (power + 54) / 48))))
        self.redrawWave()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.dot.frame = CGRect(x: 0, y: self.bounds.midY - 4, width: 8, height: 8)
        self.timeLabel.frame = CGRect(x: 15, y: 0, width: 46, height: self.bounds.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.gradient.frame = CGRect(x: 68, y: self.bounds.midY - 14, width: max(0, self.bounds.width - 68), height: 28)
        self.waveform.frame = self.gradient.bounds
        CATransaction.commit()
        self.redrawWave()
    }

    private func redrawWave() {
        let path = UIBezierPath()
        let count = min(self.levels.count, Int(self.gradient.bounds.width / 4))
        for index in 0 ..< count {
            let value = self.reduced ? 0 : self.levels[self.levels.count - count + index]
            let height = 3 + value * 24
            path.append(UIBezierPath(roundedRect: CGRect(x: CGFloat(index * 4), y: (28 - height) / 2, width: 2.5, height: height), cornerRadius: 1.25))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.waveform.path = path.cgPath
        CATransaction.commit()
    }
}

final class NortGramAssistantTitleView: UIControl, NavigationBarTitleView {
    var requestUpdate: ((ContainedViewLayoutTransition) -> Void)?
    private let name = UILabel()
    private let detail = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.isAccessibilityElement = true
        self.accessibilityTraits = [.header, .button]
        self.name.font = ayuUIFont(17, .semibold)
        self.detail.font = ayuUIFont(12)
        for label in [self.name, self.detail] {
            label.textAlignment = .center
            label.lineBreakMode = .byTruncatingTail
            self.addSubview(label)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(data: PresentationData, name: String, status: String, active: Bool) {
        let bar = data.theme.rootController.navigationBar
        self.name.text = name + " ⌄"
        self.name.textColor = bar.primaryTextColor
        self.detail.text = status
        self.detail.textColor = active ? bar.accentTextColor : bar.secondaryTextColor
        self.accessibilityLabel = name + ", " + status
    }

    func updateLayout(availableSize: CGSize, transition: ContainedViewLayoutTransition) -> CGSize {
        let compact = availableSize.height < 34
        let y = floor((availableSize.height - (compact ? 21 : 36)) / 2)
        self.name.frame = CGRect(x: 0, y: y, width: availableSize.width, height: 21)
        self.detail.isHidden = compact
        self.detail.frame = CGRect(x: 0, y: y + 21, width: availableSize.width, height: 15)
        return availableSize
    }

    func animateLayoutTransition() {}
}
