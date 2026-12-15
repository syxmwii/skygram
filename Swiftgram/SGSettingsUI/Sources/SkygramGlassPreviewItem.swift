import UIKit
import Display
import SwiftSignalKit
import ItemListUI

/// Lightweight, illustrative preview; it does not instantiate a chat or a scrolling backdrop.
final class SkygramGlassPreviewItem: ListViewItem, ItemListItem {
    let data: ItemListPresentationData
    let title: String
    let usesGlass: Bool
    let nativeGlass: Bool
    let sectionId: ItemListSectionId
    var isAlwaysPlain: Bool { true }

    init(data: ItemListPresentationData, title: String, usesGlass: Bool, nativeGlass: Bool, sectionId: ItemListSectionId) {
        self.data = data
        self.title = title
        self.usesGlass = usesGlass
        self.nativeGlass = nativeGlass
        self.sectionId = sectionId
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        Queue.mainQueue().async {
            let node = SkygramGlassPreviewNode()
            let layout = node.update(self, params: params)
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            completion(node, { (nil, { _ in }) })
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let node = node() as? SkygramGlassPreviewNode else { return }
            completion(node.update(self, params: params), { _ in })
        }
    }
}

private final class SkygramGlassPreviewNode: ListViewItemNode {
    private let backdrop = UIView()
    private let bubble = UIVisualEffectView(effect: nil)
    private let message = UILabel()
    private var appliedGlass: Bool?
    private var appliedNative: Bool?

    init() {
        super.init(layerBacked: false)
        backdrop.backgroundColor = UIColor(red: 0.18, green: 0.31, blue: 0.49, alpha: 1.0)
        backdrop.layer.cornerRadius = 16.0
        backdrop.clipsToBounds = true
        bubble.layer.cornerRadius = 17.0
        bubble.clipsToBounds = true
        message.font = .systemFont(ofSize: 15.0)
        message.numberOfLines = 2
        message.textColor = .white
        message.isAccessibilityElement = true
        view.addSubview(backdrop)
        backdrop.addSubview(bubble)
        bubble.contentView.addSubview(message)
        NotificationCenter.default.addObserver(self, selector: #selector(transparencyChanged), name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
    }

    @objc private func transparencyChanged() {
        let solid = UIAccessibility.isReduceTransparencyEnabled
        bubble.layer.borderWidth = solid ? 1 : 0
        bubble.layer.borderColor = UIColor(white: 0.8, alpha: 1).cgColor
        if appliedGlass == true && !solid {
            if #available(iOS 26.0, *), appliedNative == true {
                bubble.effect = UIGlassEffect(style: .regular)
            } else {
                bubble.effect = UIBlurEffect(style: .systemMaterialDark)
            }
            bubble.backgroundColor = UIColor.white.withAlphaComponent(0.10)
        } else {
            bubble.effect = nil
            bubble.backgroundColor = UIColor(red: 0.20, green: 0.37, blue: 0.56, alpha: 1.0)
        }
    }

    func update(_ item: SkygramGlassPreviewItem, params: ListViewItemLayoutParams) -> ListViewItemNodeLayout {
        if appliedGlass != item.usesGlass || appliedNative != item.nativeGlass {
            appliedGlass = item.usesGlass
            appliedNative = item.nativeGlass
            transparencyChanged()
        }
        message.text = item.title
        let width = max(1.0, params.width - params.leftInset - params.rightInset - 32.0)
        backdrop.frame = CGRect(x: params.leftInset + 16.0, y: 8.0, width: width, height: 100.0)
        let bubbleWidth = min(235.0, max(1.0, width - 32.0))
        bubble.frame = CGRect(x: 12.0, y: 24.0, width: bubbleWidth, height: 52.0)
        message.frame = bubble.bounds.insetBy(dx: 14.0, dy: 6.0)
        return ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: 116.0), insets: .zero)
    }
}
