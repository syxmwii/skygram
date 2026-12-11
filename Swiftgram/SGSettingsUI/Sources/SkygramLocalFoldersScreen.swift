import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import SGSimpleSettings
import SGStrings
import PromptUI
import AlertUI

private let skygramFolderColors = ["🔵", "🟣", "🟢", "🟠", "🔴", "⚫️"]

private func skygramFolderLabel(_ folder: SkygramLocalFolder) -> String {
    let color = skygramFolderColors[max(0, min(skygramFolderColors.count - 1, folder.color))]
    return (folder.isProtected ? "🔒" : color) + " " + folder.name
}

func skygramLocalFoldersScreen(context: AccountContext) -> ViewController {
    return SkygramLocalFoldersScreen(context: context)
}

private final class SkygramLocalFoldersScreen: ViewController, UITableViewDataSource, UITableViewDelegate {
    private let context: AccountContext
    private let russian: Bool
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private var folders: [SkygramLocalFolder] = []
    private var observer: NSObjectProtocol?

    init(context: AccountContext) {
        self.context = context
        let data = context.sharedContext.currentPresentationData.with { $0 }
        self.russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: data))
        self.title = self.russian ? "Локальные папки" : "Local folders"
        self.statusBar.statusBarStyle = data.theme.rootController.statusBarStyle.style
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "plus"), style: .plain, target: self, action: #selector(self.addPressed))
        self.observer = NotificationCenter.default.addObserver(forName: SkygramLocalFolders.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.reload()
        }
        self.reload()
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let observer = self.observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private var account: Int64 {
        return self.context.account.id.int64
    }

    private func reload() {
        self.folders = SkygramLocalFolders.folders(account: self.account)
        self.table.reloadData()
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNode.backgroundColor = .systemGroupedBackground
        self.table.backgroundColor = .clear
        self.table.dataSource = self
        self.table.delegate = self
        self.table.register(UITableViewCell.self, forCellReuseIdentifier: "folder")
        self.displayNode.view.addSubview(self.table)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        self.table.frame = self.displayNode.view.bounds
    }

    @objc private func addPressed() {
        self.present(promptController(context: self.context, text: self.russian ? "Название папки" : "Folder name", value: "", placeholder: "", characterLimit: 50, apply: { [weak self] value in
            guard let self, let value else { return }
            let _ = SkygramLocalFolders.create(name: value, account: self.account, peer: 0)
        }), animated: true)
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return 1
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.folders.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "folder", for: indexPath)
        let folder = self.folders[indexPath.row]
        var configuration = cell.defaultContentConfiguration()
        configuration.text = skygramFolderLabel(folder)
        var details: [String] = []
        if folder.isProtected {
            details.append(self.russian ? "запаролена" : "password")
        }
        details.append(self.russian ? "чатов: \(folder.peers.count)" : "\(folder.peers.count) chats")
        configuration.secondaryText = details.joined(separator: " · ")
        cell.contentConfiguration = configuration
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let folder = self.folders[indexPath.row]
        self.navigationController?.pushViewController(SkygramLocalFolderChatsScreen(context: self.context, folderId: folder.id), animated: true)
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let folder = self.folders[indexPath.row]
        let data = self.context.sharedContext.currentPresentationData.with { $0 }
        let delete = UIContextualAction(style: .destructive, title: self.russian ? "Удалить" : "Delete", handler: { [weak self] _, _, completion in
            guard let self else { return completion(false) }
            let alert = textAlertController(context: self.context, title: skygramFolderLabel(folder), text: self.russian ? "Удалить папку? Чаты останутся." : "Delete this folder? Chats will stay.", actions: [
                TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .destructiveAction, title: self.russian ? "Удалить" : "Delete", action: { [weak self] in
                    guard let self else { return }
                    SkygramLocalFolders.remove(id: folder.id, account: self.account)
                })
            ])
            self.present(alert, animated: true)
            completion(true)
        })
        return UISwipeActionsConfiguration(actions: [delete])
    }

    func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        let folder = self.folders[indexPath.row]
        let data = self.context.sharedContext.currentPresentationData.with { $0 }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil, actionProvider: { [weak self] _ in
            guard let self else { return UIMenu(children: []) }
            var children: [UIMenuElement] = []
            children.append(UIAction(title: self.russian ? "Установить пароль" : "Set password", image: UIImage(systemName: folder.isProtected ? "lock.open" : "lock")) { [weak self] _ in
                guard let self else { return }
                let apply: (String?) -> Void = { value in
                    guard let value, value.count >= 4 else { return }
                    SkygramLocalFolders.setPassword(folder.isProtected ? nil : value, id: folder.id, account: self.account)
                    self.reload()
                }
                self.present(securePromptController(context: self.context, text: self.russian ? "Код папки" : "Folder code", placeholder: self.russian ? "Код" : "Code", characterLimit: 64, apply: apply), animated: true)
            })
            children.append(UIMenu(title: self.russian ? "Цвет" : "Color", children: skygramFolderColors.enumerated().map { index, color in
                UIAction(title: color, state: folder.color == index ? .on : .off) { [weak self] _ in
                    guard let self else { return }
                    SkygramLocalFolders.setColor(index, id: folder.id, account: self.account)
                    self.reload()
                }
            }))
            children.append(UIAction(title: self.russian ? "В начало" : "Move to top", image: UIImage(systemName: "arrow.up.to.line")) { [weak self] _ in
                guard let self else { return }
                SkygramLocalFolders.moveFirst(id: folder.id, account: self.account)
                self.reload()
            })
            children.append(UIAction(title: self.russian ? "Удалить" : "Delete", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                guard let self else { return }
                let alert = textAlertController(context: self.context, title: skygramFolderLabel(folder), text: self.russian ? "Удалить папку? Чаты останутся." : "Delete this folder? Chats will stay.", actions: [
                    TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
                    TextAlertAction(type: .destructiveAction, title: self.russian ? "Удалить" : "Delete", action: { SkygramLocalFolders.remove(id: folder.id, account: self.account) })
                ])
                self.present(alert, animated: true)
            })
            return UIMenu(children: children)
        })
    }
}

private final class SkygramLocalFolderChatsScreen: ViewController, UITableViewDataSource, UITableViewDelegate {
    private let context: AccountContext
    private let folderId: String
    private let russian: Bool
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private var peers: [EnginePeer] = []

    init(context: AccountContext, folderId: String) {
        self.context = context
        self.folderId = folderId
        let data = context.sharedContext.currentPresentationData.with { $0 }
        self.russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: data))
        let folder = SkygramLocalFolders.folders(account: context.account.id.int64).first(where: { $0.id == folderId })
        self.title = folder.map(skygramFolderLabel) ?? (self.russian ? "Папка" : "Folder")
        self.statusBar.statusBarStyle = data.theme.rootController.statusBarStyle.style
        self.loadPeers()
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var account: Int64 {
        return self.context.account.id.int64
    }

    private func loadPeers() {
        guard let folder = SkygramLocalFolders.folders(account: self.account).first(where: { $0.id == self.folderId }) else { return }
        let ids = folder.peers.filter { $0 != 0 }.map { EnginePeer.Id($0) }
        guard !ids.isEmpty else { return }
        let _ = (self.context.engine.data.get(EngineDataMap(ids.map { TelegramEngine.EngineData.Item.Peer.Peer(id: $0) }))
        |> deliverOnMainQueue).startStandalone(next: { [weak self] peers in
            guard let self else { return }
            self.peers = ids.compactMap { peers[$0] ?? nil }
            self.table.reloadData()
        })
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNode.backgroundColor = .systemGroupedBackground
        self.table.backgroundColor = .clear
        self.table.dataSource = self
        self.table.delegate = self
        self.table.register(UITableViewCell.self, forCellReuseIdentifier: "chat")
        self.displayNode.view.addSubview(self.table)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        self.table.frame = self.displayNode.view.bounds
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.peers.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "chat", for: indexPath)
        var configuration = cell.defaultContentConfiguration()
        configuration.text = self.peers[indexPath.row].compactDisplayTitle
        cell.contentConfiguration = configuration
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let navigationController = self.navigationController as? NavigationController else { return }
        self.context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: self.context, chatLocation: .peer(self.peers[indexPath.row])))
    }
}
