import Foundation
import UIKit
import AsyncDisplayKit
import Display
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import SGSimpleSettings
import SGStrings

final class SkygramSwipeSettingsController: ViewController, UITableViewDataSource, UITableViewDelegate {
    private let context: AccountContext
    private let russian: Bool
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private var order = SkygramSwipeSettings.order
    private var observer: NSObjectProtocol?

    private let demo = UIView()
    private let bubble = UILabel()
    private let indicator = UIImageView()
    private let actionTitle = UILabel()
    private var activeSlot = 1
    private var displayedAction: SkygramSwipeAction?
    private var isReordering = false
    private var data: PresentationData { context.sharedContext.currentPresentationData.with { $0 } }

    private func showSlot(_ slot: Int, animated: Bool) {
        let oldSlot = activeSlot
        activeSlot = slot
        let action = SkygramSwipeSettings.enabled ? slotValues[slot].1 : .reply
        let animate = animated && !data.reduceMotion && SkygramStyledSurface.motion.enabled && !UIAccessibility.isReduceMotionEnabled
        if animate && displayedAction != action {
            for target in [indicator, actionTitle] as [UIView] {
                let swap = CATransition()
                swap.type = oldSlot == slot ? .fade : .push
                swap.subtype = slot < oldSlot ? .fromBottom : .fromTop
                swap.duration = 0.18
                swap.timingFunction = CAMediaTimingFunction(name: .easeOut)
                target.layer.add(swap, forKey: "skygram.slot")
            }
        }
        displayedAction = action
        indicator.image = UIImage(systemName: action.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        actionTitle.text = slotValues[slot].0 + " · " + SkygramSwipeAction.title(action, russian: russian)
        demo.accessibilityValue = actionTitle.text
    }

    @objc private func previewSwipe(_ gesture: UIPanGestureRecognizer) {
        let delta = gesture.translation(in: demo)
        if gesture.state == .began || gesture.state == .changed {
            bubble.transform = CGAffineTransform(translationX: max(-36, min(0, delta.x)), y: 0)
            let slot = SkygramSwipeSettings.enabled ? SkygramSwipeSettings.slot(verticalOffset: Double(delta.y), previous: activeSlot - 1) + 1 : 1
            if slot != activeSlot { showSlot(slot, animated: true) }
        } else {
            showSlot(1, animated: true)
            let duration = data.reduceMotion || UIAccessibility.isReduceMotionEnabled || !SkygramStyledSurface.motion.enabled ? 0.0 : 0.2
            UIView.animate(withDuration: duration, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut], animations: { self.bubble.transform = .identity })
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
        indicator.contentMode = .center
        indicator.tintColor = theme.list.itemAccentColor
        indicator.backgroundColor = theme.list.itemBlocksBackgroundColor
        indicator.layer.cornerRadius = 19
        actionTitle.font = Font.medium(15)
        actionTitle.textColor = theme.list.itemPrimaryTextColor
        actionTitle.textAlignment = .center
        actionTitle.adjustsFontSizeToFitWidth = true
        for view in [bubble, indicator, actionTitle] as [UIView] { demo.addSubview(view) }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(previewSwipe(_:)))
        demo.addGestureRecognizer(pan)
        table.panGestureRecognizer.require(toFail: pan)
        showSlot(1, animated: false)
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
            self.showSlot(1, animated: true)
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
        demo.frame = CGRect(x: 0, y: 0, width: width, height: 110)
        let x = floor((width - 210) / 2)
        bubble.bounds = CGRect(x: 0, y: 0, width: 160, height: 44)
        bubble.center = CGPoint(x: x + 80, y: 44)
        indicator.frame = CGRect(x: x + 172, y: 25, width: 38, height: 38)
        actionTitle.frame = CGRect(x: 12, y: 76, width: width - 24, height: 22)
        if table.tableHeaderView !== demo { table.tableHeaderView = demo }
    }

    @objc private func changeQuickActions(_ sender: UISwitch) {
        SkygramSwipeSettings.enabled = sender.isOn
        self.showSlot(1, animated: false)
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
        return russian ? "Потяните сообщение влево. Не отпуская палец, сдвиньте его вверх или вниз. Верните в центр для среднего действия. Попробуйте на примере сверху." : "Swipe left, then move up or down without lifting your finger. Return to the center for the middle action. Try it above."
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
                self.showSlot(slot, animated: true)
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
