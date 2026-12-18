import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import AccountContext
import PeerInfoPaneNode
import PresentationDataUtils
import PromptUI
import SGSettingsUI
import TelegramCore
import TelegramPresentationData

private final class GuestbookCell: UITableViewCell {
    let title = UILabel()
    let detail = UILabel()
    private let option = UISwitch()

    func showSwitch(enabled: Bool, color: UIColor, ru: Bool) {
        self.option.onTintColor = color
        self.option.isOn = enabled
        self.option.isUserInteractionEnabled = false
        self.option.isAccessibilityElement = false
        self.accessoryView = self.option
        self.accessibilityValue = enabled ? (ru ? "Включено" : "On") : (ru ? "Выключено" : "Off")
    }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        let stack = UIStackView(arrangedSubviews: [self.title, self.detail])
        stack.axis = .vertical
        stack.spacing = 4.0
        stack.translatesAutoresizingMaskIntoConstraints = false
        self.contentView.addSubview(stack)
        let margins = self.contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            stack.topAnchor.constraint(equalTo: margins.topAnchor, constant: 3),
            stack.bottomAnchor.constraint(equalTo: margins.bottomAnchor, constant: -3)
        ])
        for label in [self.title, self.detail] {
            label.numberOfLines = 0
            label.adjustsFontForContentSizeCategory = true
        }
        self.isAccessibilityElement = true
    }

    required init?(coder: NSCoder) { return nil }
}

/// Separate from the linked Telegram channel. Opening a book or posting a
/// comment never edits a channel and never sends a Telegram chat message.
final class PeerInfoGuestbookPaneNode: ASDisplayNode, PeerInfoPaneNode, UITableViewDelegate, UITableViewDataSource {
    private enum Row {
        case discovery, visibility, compose, refresh, more, empty, loading
        case entry(NortGramGuestbookPage.Entry)
    }
    private let context: AccountContext
    private let client: NortGramGuestbook
    private let owner: Bool
    private let expand: () -> Void
    private let table = UITableView(frame: .zero, style: .plain)
    private var data: PresentationData
    private var ru: Bool { self.data.strings.baseLanguageCode.hasPrefix("ru") }
    private var entries: [NortGramGuestbookPage.Entry] = []
    private var rows: [Row] = []
    private var cursor: String?
    private var enabled: Bool?
    private var busy = false
    private var failed = false
    private var draft = ""
    private var started = false

    weak var parentController: ViewController?
    var tabBarOffsetUpdated: ((ContainedViewLayoutTransition) -> Void)?
    var tabBarOffset: CGFloat { 0 }
    var isReady: Signal<Bool, NoError> { .single(true) }
    var status: Signal<PeerInfoStatusData?, NoError> { .single(nil) }

    init(context: AccountContext, peerId: EnginePeer.Id, expandIfNeeded: @escaping () -> Void) {
        self.context = context
        self.client = NortGramGuestbook(context: context, peerId: peerId)
        self.owner = peerId == context.account.peerId
        self.expand = expandIfNeeded
        self.data = context.sharedContext.currentPresentationData.with { $0 }
        super.init()
        self.clipsToBounds = true
        self.table.delegate = self
        self.table.dataSource = self
        self.table.contentInsetAdjustmentBehavior = .never
        self.table.rowHeight = UITableView.automaticDimension
        self.table.estimatedRowHeight = 75
        self.table.tableFooterView = UIView()
        self.table.register(GuestbookCell.self, forCellReuseIdentifier: "guest")
        self.view.addSubview(self.table)
    }

    func update(size: CGSize, topInset: CGFloat, sideInset: CGFloat, bottomInset: CGFloat, deviceMetrics: DeviceMetrics, visibleHeight: CGFloat, isScrollingLockedAtTop: Bool, expandProgress: CGFloat, navigationHeight: CGFloat, presentationData: PresentationData, synchronous: Bool, transition: ContainedViewLayoutTransition) {
        let changed = self.data.theme !== presentationData.theme || self.data.strings !== presentationData.strings
        self.data = presentationData
        transition.updateFrame(view: self.table, frame: CGRect(x: sideInset, y: topInset, width: max(0, size.width - 2 * sideInset), height: max(0, size.height - topInset)))
        self.table.contentInset.bottom = bottomInset
        self.table.isScrollEnabled = !isScrollingLockedAtTop
        if self.table.backgroundColor == nil || changed || self.rows.isEmpty {
            self.table.backgroundColor = self.data.theme.list.itemBlocksBackgroundColor
            self.table.separatorColor = self.data.theme.list.itemBlocksSeparatorColor
            self.table.tintColor = self.data.theme.list.itemAccentColor
            self.render()
        }
    }

    // The profile also lays out both neighbours while another tab is open.
    // Never send an author's credentials just because that happened.
    func loadIfNeeded() {
        guard !self.started else { return }
        self.started = true
        self.perform(.load(nil))
    }

    private func render() {
        self.rows = self.owner ? [.discovery] : []
        if self.owner, self.enabled != nil { self.rows.append(.visibility) }
        if self.enabled == true { self.rows.append(.compose) }
        self.rows.append(self.busy || !self.started ? .loading : .refresh)
        if self.entries.isEmpty && self.enabled != nil && !self.busy && !self.failed { self.rows.append(.empty) }
        self.rows += self.entries.map(Row.entry)
        if self.cursor?.isEmpty == false { self.rows.append(.more) }
        self.table.reloadData()
    }

    private func perform(_ action: NortGramGuestbook.Action) {
        guard !self.busy else { return }
        self.busy = true
        self.render()
        self.client.perform(action) { [weak self] status, page in
            guard let self else { return }
            self.busy = false
            self.failed = status != 200
            if let page {
                self.enabled = page.enabled
                if !page.enabled { self.entries.removeAll(); self.cursor = nil }
                switch action {
                case let .load(cursor):
                    if cursor == nil { self.entries.removeAll() }
                    let known = Set(self.entries.map { $0.id })
                    self.entries += page.entries.filter { !known.contains($0.id) }
                    self.cursor = page.cursor
                case .publish:
                    self.draft = ""
                    self.entries.insert(contentsOf: page.entries, at: 0)
                case let .delete(id, _): self.entries.removeAll(where: { $0.id == id })
                case .setEnabled:
                    self.entries = page.entries
                    self.cursor = page.cursor
                }
            }
            self.render()
            if status == 403, case let .setEnabled(value, nil) = action {
                self.askCode(enabled: value)
            } else if status == 403, self.owner, case let .delete(id, nil) = action {
                self.askCode(removing: id)
            } else if self.failed {
                if case .load = action { return }
                let message: String
                switch status {
                case -1: message = self.ru ? "Не удалось сохранить ключ на устройстве." : "Could not save your key on this device."
                case 400: message = self.ru ? "Проверьте текст записи. Максимум 500 символов без управляющих знаков." : "Check the comment. The limit is 500 characters without control characters."
                case 403: message = self.ru ? "Книга закрыта или код профиля недействителен. Обновите книгу и повторите попытку." : "The book is closed or the profile code is invalid. Refresh and try again."
                case 429: message = self.ru ? "Слишком много записей. Подождите минуту." : "Too many comments. Please wait a minute."
                default: message = self.ru ? "Не удалось сохранить изменения. Попробуйте ещё раз." : "Could not save changes. Please try again."
                }
                self.present(textAlertController(context: self.context, title: nil, text: message, actions: [TextAlertAction(type: .defaultAction, title: self.data.strings.Common_OK, action: {})]))
            }
        }
    }

    private func present(_ controller: ViewController) {
        self.parentController?.present(controller, in: .window(.root))
    }

    private func askCode(enabled: Bool? = nil, removing: String? = nil) {
        self.present(securePromptController(context: self.context, text: self.ru ? "Код профиля NortGram" : "NortGram profile code", subtitle: self.ru ? "Получите код у администратора NortGram. Он подтверждает право управлять этой книгой." : "Get a code from a NortGram administrator to verify ownership of this book.", placeholder: self.ru ? "Код профиля" : "Profile code", characterLimit: 64, apply: { [weak self] value in
            guard let value else { return }
            let code = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let removing { self?.perform(.delete(removing, code: code)) }
            else if let enabled { self?.perform(.setEnabled(enabled, code: code)) }
        }))
    }

    private func compose() {
        let notice: String
        let signed = self.client.hasProfile
        if signed {
            notice = self.ru ? "Текст и ваш Telegram ID будут публичны до 90 дней." : "Your comment and Telegram ID will be public for up to 90 days."
        } else {
            notice = self.ru ? "Комментарий будет виден всем до 90 дней. Вы выступаете как гость и сможете удалить его с этого устройства." : "Your guest comment will be public for up to 90 days. You can delete it from this device."
        }
        self.present(promptController(context: self.context, text: self.ru ? "Новая запись" : "New comment", subtitle: notice, value: self.draft, placeholder: self.ru ? "Оставьте комментарий" : "Leave a comment", characterLimit: 500, displayCharacterLimit: true, apply: { [weak self] value in
            guard let self, let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
            self.draft = text
            self.perform(.publish(text, signed: signed))
        }))
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { self.rows.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "guest", for: indexPath) as! GuestbookCell
        let theme = self.data.theme.list
        cell.backgroundColor = theme.itemBlocksBackgroundColor
        cell.title.font = UIFont.preferredFont(forTextStyle: .body)
        cell.title.textColor = theme.itemAccentColor
        cell.detail.font = UIFont.preferredFont(forTextStyle: .footnote)
        cell.detail.textColor = theme.itemSecondaryTextColor
        cell.detail.text = nil
        cell.accessoryView = nil
        cell.accessibilityValue = nil
        var interactive = true
        switch self.rows[indexPath.row] {
        case .visibility:
            let enabled = self.enabled == true
            cell.title.text = self.ru ? "Принимать комментарии" : "Allow comments"
            cell.detail.text = self.ru ? "Записи видны всем до 90 дней. Выключите, чтобы скрыть их и закрыть книгу." : "Entries are public for up to 90 days. Turn off to hide them and stop new comments."
            cell.showSwitch(enabled: enabled, color: theme.itemAccentColor, ru: self.ru)
        case .discovery:
            cell.title.text = self.ru ? "Книги в других профилях" : "Guestbooks on other profiles"
            cell.detail.text = self.ru ? "При просмотре профиля его Telegram ID отправляется на сервер NortGram для проверки доступности книги." : "NortGram receives a profile’s Telegram ID when you open it to check for a public book."
            cell.showSwitch(enabled: self.client.discovery, color: theme.itemAccentColor, ru: self.ru)
        case .compose: cell.title.text = self.ru ? "Оставить комментарий" : "Leave a comment"
        case .more: cell.title.text = self.ru ? "Показать ещё" : "Show more"
        case .refresh:
            cell.title.text = self.failed ? (self.ru ? "Не удалось обновить · Повторить" : "Update failed · Retry") : (self.ru ? "Обновить" : "Refresh")
        case .empty:
            cell.title.text = self.enabled == true ? (self.ru ? "Здесь пока нет записей" : "No comments yet") : (self.ru ? "Книга закрыта" : "Guestbook closed")
            cell.title.textColor = theme.itemSecondaryTextColor
            interactive = false
        case .loading:
            cell.title.text = self.ru ? "Загрузка…" : "Loading…"
            cell.title.textColor = theme.itemSecondaryTextColor
            interactive = false
        case let .entry(entry):
            cell.title.text = entry.text
            cell.title.textColor = theme.itemPrimaryTextColor
            let date = DateFormatter.localizedString(from: Date(timeIntervalSince1970: entry.created / 1000), dateStyle: .short, timeStyle: .short)
            let author = entry.author.map { "ID " + $0 } ?? (self.ru ? "Гость #" : "Guest #") + (entry.guest ?? "")
            interactive = entry.mine || self.owner
            cell.detail.text = author + " · " + date + (interactive ? " · " + self.data.strings.Common_Delete : "")
        }
        cell.detail.isHidden = cell.detail.text == nil
        cell.selectionStyle = interactive ? .default : .none
        cell.accessibilityLabel = [cell.title.text, cell.detail.text].compactMap { $0 }.joined(separator: ", ")
        cell.accessibilityTraits = interactive ? .button : .staticText
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard self.rows.indices.contains(indexPath.row) else { return }
        let row = self.rows[indexPath.row]
        if case .discovery = row {
            self.client.discovery.toggle()
            self.render()
            return
        }
        guard !self.busy else { return }
        switch row {
        case .refresh: self.perform(.load(nil))
        case .more: self.perform(.load(self.cursor))
        case .compose: self.compose()
        case .visibility:
            guard let enabled = self.enabled else { return }
            if self.client.hasProfile { self.perform(.setEnabled(!enabled, code: nil)) }
            else { self.askCode(enabled: !enabled) }
        case let .entry(entry) where self.owner || entry.mine:
            self.present(textAlertController(context: self.context, title: self.ru ? "Удалить запись?" : "Delete comment?", text: String(entry.text.prefix(140)), actions: [
                TextAlertAction(type: .genericAction, title: self.data.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .destructiveAction, title: self.data.strings.Common_Delete, action: { [weak self] in
                    guard let self else { return }
                    if self.owner && !self.client.hasProfile && !entry.mine { self.askCode(removing: entry.id); return }
                    self.perform(.delete(entry.id, code: nil))
                })
            ]))
        default: break
        }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { self.expand() }
    func scrollToTop() -> Bool {
        guard self.table.contentOffset.y > 0 else { return false }
        self.table.setContentOffset(.zero, animated: true)
        return true
    }
    func transferVelocity(_ velocity: CGFloat) {}
    func cancelPreviewGestures() {}
    func findLoadedMessage(id: EngineMessage.Id) -> EngineMessage? { nil }
    func transitionNodeForGallery(messageId: EngineMessage.Id, media: EngineMedia) -> (ASDisplayNode, CGRect, () -> (UIView?, UIView?))? { nil }
    func addToTransitionSurface(view: UIView) {}
    func updateHiddenMedia() {}
    func updateSelectedMessages(animated: Bool) {}
    func ensureMessageIsVisible(id: EngineMessage.Id) {}
}
