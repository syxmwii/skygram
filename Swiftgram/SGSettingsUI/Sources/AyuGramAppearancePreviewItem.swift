import UIKit
import Display
import SwiftSignalKit
import TelegramPresentationData
import ItemListUI
import SGSimpleSettings

final class AyuGramAppearancePreviewItem: ListViewItem, ItemListItem {
    let data: ItemListPresentationData
    let scope: AyuGramAppearanceScope
    let settings: AyuGramAppearanceSettings
    let sectionId: ItemListSectionId
    var isAlwaysPlain: Bool { true }
    init(data: ItemListPresentationData, scope: AyuGramAppearanceScope, settings: AyuGramAppearanceSettings, sectionId: ItemListSectionId) {
        self.data = data
        self.scope = scope
        self.settings = settings
        self.sectionId = sectionId
    }
    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        Queue.mainQueue().async {
            let node = AyuGramAppearancePreviewNode(scope: self.scope)
            let layout = node.update(self, params: params)
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            completion(node, { (nil, { _ in }) })
        }
    }
    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let node = node() as? AyuGramAppearancePreviewNode else { return }
            completion(node.update(self, params: params), { _ in })
        }
    }
}

private final class AyuGramPreviewChatRow: UIView {
    private let avatar = UILabel()
    private let name = UILabel()
    private let message = UILabel()
    private let tagLabel = UILabel()
    private let date = UILabel()
    private let pin = UIImageView()
    private let separator = UIView()
    private let index: Int

    init(index: Int) {
        self.index = index
        super.init(frame: .zero)
        for child in [avatar, name, message, tagLabel, date, pin, separator] { addSubview(child) }
        avatar.text = index == 0 ? "A" : "NG"
        avatar.textColor = .white
        avatar.textAlignment = .center
        avatar.font = ayuUIFont(20, .medium)
        avatar.layer.cornerRadius = 27
        avatar.clipsToBounds = true
        name.font = ayuUIFont(16, .medium)
        message.font = ayuUIFont(14)
        message.lineBreakMode = .byTruncatingTail
        tagLabel.font = ayuUIFont(10, .medium)
        tagLabel.layer.cornerRadius = 4
        tagLabel.clipsToBounds = true
        tagLabel.textAlignment = .center
        date.font = ayuUIFont(11)
        date.textAlignment = .right
        pin.image = UIImage(systemName: index == 0 ? "pin.fill" : "checkmark")
        pin.contentMode = .scaleAspectFit
        isAccessibilityElement = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(data: ItemListPresentationData, opacity: CGFloat, width: CGFloat) {
        let theme = data.theme.chatList
        backgroundColor = (index == 0 ? theme.pinnedItemBackgroundColor : theme.itemBackgroundColor).withAlphaComponent(opacity)
        avatar.backgroundColor = index == 0 ? UIColor(red: 0.36, green: 0.68, blue: 0.88, alpha: 1) : UIColor(red: 0.66, green: 0.52, blue: 0.85, alpha: 1)
        let style = SkygramDesignPart.chatList.style
        avatar.layer.cornerRadius = style == .nothing ? 6 : 27
        name.font = style == .nothing ? .monospacedSystemFont(ofSize: 16, weight: .medium) : ayuUIFont(16, .medium)
        name.text = index == 0 ? data.strings.Appearance_PreviewReplyAuthor : "NortGram"
        avatar.text = index == 0 ? String((name.text ?? "").prefix(1)).uppercased() : "NG"
        name.textColor = theme.titleColor
        message.text = index == 0 ? data.strings.Appearance_PreviewIncomingText : data.strings.Appearance_PreviewOutgoingText
        message.textColor = theme.messageTextColor
        date.text = index == 0 ? "21:20" : "21:18"
        date.textColor = theme.dateTextColor
        pin.tintColor = index == 0 ? theme.pinnedBadgeColor : theme.checkmarkColor
        tagLabel.text = index == 0 ? data.strings.Notifications_PrivateChats : data.strings.IntentsSettings_SuggestedChatsGroups
        tagLabel.textColor = data.theme.list.itemAccentColor
        tagLabel.backgroundColor = data.theme.list.itemAccentColor.withAlphaComponent(0.15)
        separator.backgroundColor = theme.itemSeparatorColor
        avatar.frame = CGRect(x: 12, y: 15, width: 54, height: 54)
        let textX: CGFloat = 78
        name.frame = CGRect(x: textX, y: 10, width: max(1, width - textX - 62), height: 21)
        message.frame = CGRect(x: textX, y: 33, width: max(1, width - textX - 35), height: 20)
        let tagWidth = min(max(1, width - textX - 40), ceil(tagLabel.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: 20)).width) + 10)
        tagLabel.frame = CGRect(x: textX, y: 57, width: tagWidth, height: 17)
        date.frame = CGRect(x: width - 59, y: 13, width: 47, height: 16)
        pin.frame = CGRect(x: width - 28, y: 37, width: 16, height: 16)
        separator.frame = CGRect(x: textX, y: 83, width: max(1, width - textX - 12), height: 0.5)
        separator.isHidden = index == 1
        accessibilityLabel = [name.text, message.text, tagLabel.text].compactMap { $0 }.joined(separator: ". ")
    }
}

private final class AyuGramAppearancePreviewNode: ListViewItemNode {
    private let card = UIView()
    private let backdrop: AyuGramBackdropView
    private let rows = [AyuGramPreviewChatRow(index: 0), AyuGramPreviewChatRow(index: 1)]
    private let scope: AyuGramAppearanceScope
    init(scope: AyuGramAppearanceScope) {
        self.scope = scope
        self.backdrop = AyuGramBackdropView(scope: scope)
        super.init(layerBacked: false)
        card.isUserInteractionEnabled = false
        card.clipsToBounds = true
        card.layer.cornerRadius = 20
        view.addSubview(card)
        card.addSubview(backdrop)
        for row in rows { card.addSubview(row) }
    }
    func update(_ item: AyuGramAppearancePreviewItem, params: ListViewItemLayoutParams) -> ListViewItemNodeLayout {
        let width = max(160, params.width - params.leftInset - params.rightInset - 32)
        let material = SkygramDesignPart.chatList.style == .materialExpressive
        let gap: CGFloat = material ? 6 : 0
        let height: CGFloat = 168 + gap
        let opacity: CGFloat = item.settings.chatList && item.settings.fileName != nil ? CGFloat(item.settings.rowOpacity) : 1
        for (index, row) in rows.enumerated() {
            row.frame = CGRect(x: 0, y: CGFloat(index) * (84 + gap), width: width, height: 84)
            row.layer.cornerRadius = material ? 18 : 0
            row.clipsToBounds = true
            row.update(data: item.data, opacity: opacity, width: width)
        }
        card.frame = CGRect(x: params.leftInset + 16, y: 12, width: width, height: height)
        card.backgroundColor = item.data.theme.chatList.backgroundColor
        backdrop.frame = card.bounds
        backdrop.overlayColor = item.data.theme.list.blocksBackgroundColor
        backdrop.reload()
        return ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: height + 24), insets: .zero)
    }
}
