import Foundation
import UIKit
import AsyncDisplayKit
import Display
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import SGSimpleSettings
import SGStrings
import ChatMessageSwipeToReplyNode
import ChatSwipeToReplyRecognizer

final class SkygramSwipeSettingsController: ViewController, UITableViewDataSource, UITableViewDelegate {
    private let context: AccountContext
    private let russian: Bool
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private var order = SkygramSwipeSettings.order
    private var observer: NSObjectProtocol?

    private let demo = UIView()
    private let previewRow = UIView()
    private let bubble = UILabel()
    private var indicator: ChatMessageSwipeToReplyNode?
    private var preview: ChatSwipeActionsSession?
    private var isReordering = false
    private var data: PresentationData { context.sharedContext.currentPresentationData.with { $0 } }
    private var animatePreview: Bool {
        !data.reduceMotion && SkygramStyledSurface.motion.enabled && !UIAccessibility.isReduceMotionEnabled
    }

    private func resetPreview() {
        preview?.cancel()
        preview = nil
        indicator?.view.removeFromSuperview()
        indicator = nil
        previewRow.layer.removeAllAnimations()
        previewRow.transform = .identity
        demo.accessibilityValue = SkygramSwipeAction.title(SkygramSwipeSettings.enabled ? SkygramSwipeSettings.right : .reply, russian: russian)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        resetPreview()
    }

    @objc private func previewSwipe(_ gesture: UIPanGestureRecognizer) {
        let delta = gesture.translation(in: demo)
        let threshold: CGFloat = 60
        switch gesture.state {
        case .began:
            resetPreview()
            let data = self.data
            let fill = selectDateFillStaticColor(theme: data.theme, wallpaper: data.chatWallpaper)
            let foreground = bubbleVariableColor(variableColor: data.theme.chat.message.shareButtonForegroundColor, wallpaper: data.chatWallpaper)
            let indicator = ChatMessageSwipeToReplyNode(fillColor: fill, enableBlur: !UIAccessibility.isReduceTransparencyEnabled, foregroundColor: foreground, backgroundNode: nil, action: .reply)
            indicator.bounds = CGRect(x: 0, y: 0, width: 33, height: 33)
            previewRow.insertSubview(indicator.view, belowSubview: bubble)
            self.indicator = indicator
            if SkygramSwipeSettings.enabled {
                preview = ChatSwipeActionsSession(strings: data.strings, theme: data.theme, labelFill: fill, enableBlur: true, animated: animatePreview)
            }
            fallthrough
        case .changed:
            guard let indicator else { return }
            let distance = max(0, -delta.x)
            let offset = distance <= threshold ? distance : threshold + 100 * (1 - 1 / (1 + (distance - threshold) * 0.004))
            previewRow.transform = CGAffineTransform(translationX: -offset, y: 0)
            indicator.position = CGPoint(x: bubble.frame.maxX + 30, y: bubble.center.y)
            if let preview {
                preview.update(indicator: indicator, translation: delta, threshold: threshold)
                demo.accessibilityValue = preview.selectedTitle
            } else {
                indicator.updateProgress(distance / threshold, animateSuccess: animatePreview)
            }
        case .cancelled, .failed, .ended:
            _ = preview?.finish(ended: gesture.state == .ended, horizontal: delta.x, threshold: threshold)
            preview = nil
            let outgoing = indicator
            indicator = nil
            UIView.animate(withDuration: animatePreview ? 0.3 : 0, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
                self.previewRow.transform = .identity
                outgoing?.view.alpha = 0
            }, completion: { _ in outgoing?.view.removeFromSuperview() })
        default:
            break
        }
    }

    private func configurePreview() {
        let theme = data.theme
        let spec = SkygramStyleSpecs.current(dark: theme.overallDarkAppearance, part: .messages)
        demo.isAccessibilityElement = true
        demo.accessibilityLabel = russian ? "Пример свайпа" : "Swipe preview"
        bubble.text = russian ? "Проведи влево" : "Swipe left"
        bubble.font = Font.medium(16)
        bubble.textAlignment = .center
        bubble.adjustsFontSizeToFitWidth = true
        bubble.textColor = theme.chat.message.outgoing.primaryTextColor
        bubble.backgroundColor = theme.chat.message.outgoing.bubble.withoutWallpaper.fill.first ?? spec.outgoingFill
        bubble.layer.cornerRadius = min(22, data.chatBubbleCorners.mainRadius)
        bubble.clipsToBounds = true
        demo.addSubview(previewRow)
        previewRow.addSubview(bubble)
        let pan = ChatSwipeToReplyRecognizer(target: self, action: #selector(previewSwipe(_:)))
        pan.allowBothDirections = false
        demo.addGestureRecognizer(pan)
        table.panGestureRecognizer.require(toFail: pan)
        resetPreview()
    }

    init(context: AccountContext) {
        self.context = context
        let data = context.sharedContext.currentPresentationData.with { $0 }
        self.russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: data))
        self.title = self.russian ? "Быстрые свайпы" : "Quick swipes"
        self.statusBar.statusBarStyle = data.theme.rootController.statusBarStyle.style
        self.observer = NotificationCenter.default.addObserver(forName: SkygramSwipeSettings.didChange, object: nil, queue: .main) { [weak self] _ in
            guard let self, !self.isReordering else { return }
            self.order = SkygramSwipeSettings.order
            self.table.reloadData()
            self.resetPreview()
        }
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let observer = self.observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private var slotValues: [(String, SkygramSwipeAction)] {
        return [
            (self.russian ? "Вверх" : "Up", SkygramSwipeSettings.up),
            (self.russian ? "По центру" : "Center", SkygramSwipeSettings.right),
            (self.russian ? "Вниз" : "Down", SkygramSwipeSettings.down)
        ]
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNode.backgroundColor = data.theme.list.blocksBackgroundColor
        self.table.backgroundColor = .clear
        self.table.dataSource = self
        self.table.delegate = self
        table.contentInsetAdjustmentBehavior = .never
        table.separatorColor = data.theme.list.itemBlocksSeparatorColor
        table.rowHeight = 54
        let toggle = UISwitch()
        toggle.isOn = SkygramSwipeSettings.enabled
        toggle.accessibilityLabel = russian ? "Быстрые действия" : "Quick actions"
        toggle.addTarget(self, action: #selector(self.changeQuickActions(_:)), for: .valueChanged)
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: toggle)
        configurePreview()
        self.table.isEditing = true
        self.table.allowsSelectionDuringEditing = true
        self.displayNode.view.addSubview(self.table)
        self.table.reloadData()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = navigationLayout(layout: layout).navigationFrame.maxY
        let width = layout.size.width - layout.safeInsets.left - layout.safeInsets.right
        table.frame = CGRect(x: layout.safeInsets.left, y: top, width: width, height: max(0, layout.size.height - top))
        table.contentInset.bottom = layout.intrinsicInsets.bottom
        demo.frame = CGRect(x: 0, y: 0, width: width, height: 166)
        previewRow.bounds = demo.bounds
        previewRow.center = CGPoint(x: demo.bounds.midX, y: demo.bounds.midY)
        bubble.bounds = CGRect(x: 0, y: 0, width: max(1, min(160, width - 116)), height: 44)
        bubble.center = CGPoint(x: width - 20 - bubble.bounds.width / 2, y: demo.bounds.midY)
        if table.tableHeaderView !== demo { table.tableHeaderView = demo }
    }

    @objc private func changeQuickActions(_ sender: UISwitch) {
        SkygramSwipeSettings.enabled = sender.isOn
        self.table.reloadData()
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return SkygramSwipeSettings.enabled ? 2 : 1
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard SkygramSwipeSettings.enabled else { return 0 }
        return section == 0 ? 3 : self.order.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return section == 0 ? (self.russian ? "Действие на жест" : "Action per gesture") : (self.russian ? "Порядок в списке (перетащите)" : "List order (drag to reorder)")
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 0 else { return nil }
        if !SkygramSwipeSettings.enabled {
            return russian ? "Свои действия выключены. В чате работает обычный ответ. Настройки ниже сохранятся." : "Custom actions are off. Swiping replies as usual. Your choices are saved."
        }
        return russian ? "Потяните сообщение влево. Не отпуская палец, сдвиньте его вверх или вниз. Отпустите палец для выбора или сдвиньте вправо для отмены. Попробуйте на примере сверху." : "Swipe left, then move up or down without lifting your finger. Release to choose or slide back right to cancel. Try it above."
    }

    func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        return indexPath.section == 1
    }

    func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle {
        return .none
    }

    func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool {
        return false
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell") ?? UITableViewCell(style: .value1, reuseIdentifier: "cell")
        let theme = data.theme
        cell.backgroundColor = theme.list.itemBlocksBackgroundColor
        cell.tintColor = theme.list.itemAccentColor
        cell.detailTextLabel?.font = Font.medium(15)
        cell.detailTextLabel?.adjustsFontSizeToFitWidth = true
        cell.detailTextLabel?.textColor = theme.list.itemAccentColor
        cell.editingAccessoryType = indexPath.section == 0 ? .disclosureIndicator : .none
        cell.textLabel?.font = .systemFont(ofSize: 17.0)
        cell.textLabel?.textColor = theme.list.itemPrimaryTextColor
        if indexPath.section == 0 {
            let slot = self.slotValues[indexPath.row]
            cell.textLabel?.text = slot.0
            cell.imageView?.image = UIImage(systemName: ["arrow.up", "arrow.left", "arrow.down"][indexPath.row])
            cell.detailTextLabel?.text = SkygramSwipeAction.title(slot.1, russian: russian)
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
        } else {
            let action = self.order[indexPath.row]
            cell.imageView?.image = UIImage(systemName: action.symbol)
            cell.detailTextLabel?.text = nil
            cell.textLabel?.text = SkygramSwipeAction.title(action, russian: self.russian)
            cell.accessoryType = .none
            cell.selectionStyle = .none
        }
        return cell
    }

    func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt sourceIndexPath: IndexPath, toProposedIndexPath proposedDestinationIndexPath: IndexPath) -> IndexPath {
        return proposedDestinationIndexPath.section == 1 ? proposedDestinationIndexPath : IndexPath(row: 0, section: 1)
    }

    func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        guard sourceIndexPath.section == 1, destinationIndexPath.section == 1 else { return }
        var order = self.order
        guard sourceIndexPath.row < order.count else { return }
        let item = order.remove(at: sourceIndexPath.row)
        order.insert(item, at: min(destinationIndexPath.row, order.count))
        self.order = order
        isReordering = true
        SkygramSwipeSettings.order = order
        isReordering = false
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 0 else { return }
        let slot = indexPath.row
        let data = self.context.sharedContext.currentPresentationData.with { $0 }
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = []
        for action in self.order {
            let current = self.slotValues[slot].1
            items.append(ActionSheetButtonItem(title: (action == current ? "✓ " : "") + SkygramSwipeAction.title(action, russian: self.russian), color: .accent, action: { [weak sheet, weak self] in
                sheet?.dismissAnimated()
                guard let self else { return }
                switch slot {
                case 0:
                    SkygramSwipeSettings.up = action
                case 1:
                    SkygramSwipeSettings.right = action
                default:
                    SkygramSwipeSettings.down = action
                }
                if let cell = self.table.cellForRow(at: indexPath), !data.reduceMotion && SkygramStyledSurface.motion.enabled && !UIAccessibility.isReduceMotionEnabled {
                    cell.detailTextLabel?.layer.animateAlpha(from: 0.25, to: 1, duration: 0.2)
                }
            }))
        }
        items.append(ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in
            sheet?.dismissAnimated()
        }))
        sheet.setItemGroups([ActionSheetItemGroup(items: items)])
        self.present(sheet, in: .window(.root))
    }
}

func skygramSwipeSettingsController(context: AccountContext) -> ViewController {
    return SkygramSwipeSettingsController(context: context)
}
