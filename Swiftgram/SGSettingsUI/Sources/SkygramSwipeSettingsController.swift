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

    private let slots: [(title: String, get: () -> SkygramSwipeAction, set: (SkygramSwipeAction) -> Void)] = []

    init(context: AccountContext) {
        self.context = context
        let data = context.sharedContext.currentPresentationData.with { $0 }
        self.russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: data))
        self.title = self.russian ? "Быстрые свайпы" : "Quick swipes"
        self.statusBar.statusBarStyle = data.theme.rootController.statusBarStyle.style
        self.observer = NotificationCenter.default.addObserver(forName: SkygramSwipeSettings.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.order = SkygramSwipeSettings.order
            self?.table.reloadData()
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
            (self.russian ? "Свайп вверх" : "Swipe up", SkygramSwipeSettings.up),
            (self.russian ? "Свайп по сообщению" : "Message swipe", SkygramSwipeSettings.right),
            (self.russian ? "Свайп вниз" : "Swipe down", SkygramSwipeSettings.down)
        ]
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNode.backgroundColor = .systemGroupedBackground
        self.table.backgroundColor = .clear
        self.table.dataSource = self
        self.table.delegate = self
        self.table.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        self.table.isEditing = true
        self.table.allowsSelectionDuringEditing = true
        self.displayNode.view.addSubview(self.table)
        self.table.reloadData()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.table.frame = CGRect(origin: CGPoint(), size: layout.size)
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return 2
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return section == 0 ? 3 : self.order.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return section == 0 ? (self.russian ? "Действие на жест" : "Action per gesture") : (self.russian ? "Порядок в списке (перетащите)" : "List order (drag to reorder)")
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 0 else { return nil }
        return self.russian ? "Свайп по сообщению сработает, когда палец идёт горизонтально." : "The message swipe acts when the finger moves horizontally."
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
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        cell.textLabel?.font = .systemFont(ofSize: 17.0)
        cell.textLabel?.textColor = .label
        if indexPath.section == 0 {
            let slot = self.slotValues[indexPath.row]
            cell.textLabel?.text = slot.0
            cell.detailTextLabel?.text = nil
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
        } else {
            let action = self.order[indexPath.row]
            cell.textLabel?.text = SkygramSwipeAction.title(action, russian: self.russian)
            cell.accessoryType = .none
            cell.selectionStyle = .none
        }
        return cell
    }

    func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        guard sourceIndexPath.section == 1, destinationIndexPath.section == 1 else { return }
        var order = self.order
        guard sourceIndexPath.row < order.count else { return }
        let item = order.remove(at: sourceIndexPath.row)
        order.insert(item, at: min(destinationIndexPath.row, order.count))
        self.order = order
        SkygramSwipeSettings.order = order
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
            items.append(ActionSheetButtonItem(title: (action == current ? "✓ " : "") + SkygramSwipeAction.title(action, russian: self.russian), color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                switch slot {
                case 0:
                    SkygramSwipeSettings.up = action
                case 1:
                    SkygramSwipeSettings.right = action
                default:
                    SkygramSwipeSettings.down = action
                }
                tableView.reloadData()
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
