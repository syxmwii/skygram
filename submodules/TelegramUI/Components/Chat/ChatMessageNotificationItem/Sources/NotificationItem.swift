import Foundation
import UIKit
import AsyncDisplayKit
import Display

public protocol NotificationItem {
    var groupingKey: AnyHashable? { get }
    
    func node(compact: Bool) -> NotificationItemNode
    func tapped(_ take: @escaping () -> (ASDisplayNode?, () -> Void))
    func canBeExpanded() -> Bool
    func expand(_ take: @escaping () -> (ASDisplayNode?, () -> Void))
}

public class NotificationItemNode: ASDisplayNode {
    public func updateLayout(width: CGFloat, transition: ContainedViewLayoutTransition) -> CGFloat {
        return 32.0
    }
    
    public var acceptsTouches: Bool = false
}


/// Uses the normal notification container without reading or sending any messages.
public final class SkygramPreviewNotification: NotificationItem {
    private let title: String
    private let subtitle: String
    private let color: UIColor
    public let groupingKey: AnyHashable? = UUID()

    public init(title: String, subtitle: String, color: UIColor) {
        self.title = title
        self.subtitle = subtitle
        self.color = color
    }

    public func node(compact: Bool) -> NotificationItemNode {
        let node = PreviewNode()
        node.titleLabel.text = title
        node.subtitleLabel.text = subtitle
        node.titleLabel.textColor = color
        node.subtitleLabel.textColor = color.withAlphaComponent(0.76)
        return node
    }

    public func tapped(_ take: @escaping () -> (ASDisplayNode?, () -> Void)) { take().1() }
    public func canBeExpanded() -> Bool { false }
    public func expand(_ take: @escaping () -> (ASDisplayNode?, () -> Void)) {}

    private final class PreviewNode: NotificationItemNode {
        let titleLabel = UILabel()
        let subtitleLabel = UILabel()
        let icon = UIImageView()

        override func didLoad() {
            super.didLoad()
            titleLabel.font = .preferredFont(forTextStyle: .headline)
            subtitleLabel.font = .preferredFont(forTextStyle: .subheadline)
            subtitleLabel.numberOfLines = 2
            icon.image = UIImage(systemName: "bell.circle.fill")
            icon.tintColor = .systemBlue
            icon.contentMode = .scaleAspectFit
            view.addSubview(icon)
            view.addSubview(titleLabel)
            view.addSubview(subtitleLabel)
        }

        override func updateLayout(width: CGFloat, transition: ContainedViewLayoutTransition) -> CGFloat {
            _ = self.view
            let available = CGSize(width: max(1, width - 78), height: 110)
            let first = titleLabel.sizeThatFits(available).height
            let second = subtitleLabel.sizeThatFits(available).height
            let height = max(60, first + second + 22)
            let y = floor((height - first - second - 2) / 2)
            icon.frame = CGRect(x: 12, y: (height - 38) / 2, width: 38, height: 38)
            titleLabel.frame = CGRect(x: 60, y: y, width: available.width, height: first)
            subtitleLabel.frame = CGRect(x: 60, y: y + first + 2, width: available.width, height: second)
            return height
        }
    }
}
