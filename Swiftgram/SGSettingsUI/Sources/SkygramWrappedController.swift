import Foundation
import UIKit
import AsyncDisplayKit
import Display
import AccountContext
import TelegramCore
import SwiftSignalKit
import TelegramPresentationData
import PresentationDataUtils
import SGSimpleSettings

struct SkygramActivitySummary {
    private(set) var sent = 0
    private(set) var received = 0
    private(set) var days: Set<Date> = []
    private(set) var activeChats = 0
    private(set) var busiest = 0
    private(set) var name = ""
    private let calendar = Calendar.current

    mutating func add(_ page: [(Int32, Bool)]) {
        for (timestamp, outgoing) in page {
            if outgoing { sent += 1 } else { received += 1 }
            days.insert(calendar.startOfDay(for: Date(timeIntervalSince1970: Double(timestamp))))
        }
    }

    mutating func finishChat(_ title: String, messages: Int) {
        guard messages > 0 else { return }
        activeChats += 1
        if messages > busiest {
            busiest = messages
            name = title
        }
    }
}

final class SkygramWrappedController: ViewController {
    private let context: AccountContext
    private let ru: Bool
    private let period: UISegmentedControl
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let progress = UILabel()
    private let work = MetaDisposable()
    private var generation = 0
    private var summary = SkygramActivitySummary()
    private var peers: [(EnginePeer.Id, String)] = []
    private var since: Int32 = 0
    private var partial = false

    init(context: AccountContext) {
        self.context = context
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        self.ru = ru
        self.period = UISegmentedControl(items: ru ? ["7 дней", "30 дней", "365 дней"] : ["7 days", "30 days", "365 days"])
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: data))
        self.title = "Skygram Wrapped"
        self.statusBar.statusBarStyle = data.theme.rootController.statusBarStyle.style
        self.period.selectedSegmentIndex = 0
        self.period.addTarget(self, action: #selector(self.refresh), for: .valueChanged)
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit {
        work.dispose()
        NotificationCenter.default.removeObserver(self)
    }

    override func loadDisplayNode() {
        let theme = context.sharedContext.currentPresentationData.with { $0.theme }
        self.displayNode = ASDisplayNode()
        self.displayNode.backgroundColor = theme.list.blocksBackgroundColor
        self.displayNode.view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -16),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32)
        ])
        stack.addArrangedSubview(period)
        progress.font = .preferredFont(forTextStyle: .footnote)
        progress.adjustsFontForContentSizeCategory = true
        progress.textColor = theme.list.itemSecondaryTextColor
        progress.numberOfLines = 0
        stack.addArrangedSubview(progress)
        self.displayNodeDidLoad()
        for name in [SkygramChatLock.didChange, AyuGramHiddenChats.didChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(self.refresh), name: name, object: nil)
        }
        refresh()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = self.navigationLayout(layout: layout).navigationFrame.maxY
        scroll.frame = CGRect(x: layout.safeInsets.left, y: top, width: max(0, layout.size.width - layout.safeInsets.left - layout.safeInsets.right), height: max(0, layout.size.height - top - layout.intrinsicInsets.bottom))
    }

    @objc private func refresh() {
        generation += 1
        let token = generation
        work.set(nil)
        peers.removeAll()
        summary = SkygramActivitySummary()
        for view in stack.arrangedSubviews.dropFirst(2) { view.removeFromSuperview() }
        guard SkygramChatFeature.wrapped.enabled else { progress.text = nil; return }
        let calendar = Calendar.current
        let durations = [7, 30, 365]
        guard durations.indices.contains(period.selectedSegmentIndex) else { return }
        let days = durations[period.selectedSegmentIndex]
        let today = calendar.startOfDay(for: Date())
        since = Int32((calendar.date(byAdding: .day, value: 1 - days, to: today) ?? today).timeIntervalSince1970)
        progress.text = ru ? "Считаем сообщения на устройстве…" : "Counting messages on this device…"
        work.set((context.engine.messages.chatList(group: .root, count: 500)
        |> take(1)
        |> deliverOnMainQueue).startStrict(next: { [weak self] list in
            guard let self, self.generation == token else { return }
            self.partial = list.hasEarlier
            let locked = SkygramChatLock.lockedPeers(account: self.context.account.id.int64)
            self.peers = list.items.compactMap { item in
                guard case let .user(user) = item.renderedPeer.peer, user.botInfo == nil,
                      user.id != self.context.account.peerId, !user.id.isReplies,
                      !locked.contains(user.id.toInt64()), !AyuGramHiddenChats.shared.isHidden(user.id.toInt64()),
                      item.messages.contains(where: { $0.timestamp >= self.since }) else { return nil }
                return (user.id, EnginePeer(user).compactDisplayTitle)
            }
            DispatchQueue.main.async { [weak self] in self?.scan(token, index: 0) }
        }))
    }

    private func scan(_ token: Int, index: Int, before: EngineMessage.Index? = nil, count: Int = 0) {
        guard token == generation, SkygramChatFeature.wrapped.enabled else { return }
        guard peers.indices.contains(index) else { showResult(); return }
        let (peer, title) = peers[index]
        progress.text = (ru ? "Обработано чатов " : "Chats processed ") + "\(index) / \(peers.count)"
        work.set((context.engine.messages.skygramActivity(peerId: peer, since: since, before: before)
        |> deliverOnMainQueue).startStrict(next: { [weak self] rows, next in
            guard let self, self.generation == token else { return }
            self.summary.add(rows)
            let total = count + rows.count
            if next == nil { self.summary.finishChat(title, messages: total) }
            DispatchQueue.main.async { [weak self] in
                self?.scan(token, index: next == nil ? index + 1 : index, before: next, count: next == nil ? 0 : total)
            }
        }))
    }

    private func showResult() {
        progress.text = ru ? "По загруженной истории личных чатов. Без архива, ботов, скрытых и заблокированных чатов." : "Based on locally available private chats. Excludes archived, hidden and locked chats and bots."
        if partial { progress.text = (progress.text ?? "") + (ru ? " Учтены до 500 диалогов основного списка." : " Up to 500 main list conversations included.") }
        card(String(summary.sent + summary.received), ru ? "Сообщений за период" : "Messages in this period", accent: true)
        card(String(summary.sent), ru ? "Отправлено" : "Sent")
        card(String(summary.received), ru ? "Получено" : "Received")
        card(String(summary.days.count), ru ? "Дней с перепиской" : "Days with messages")
        card(String(summary.activeChats), ru ? "Активных диалогов" : "Active chats")
        if summary.busiest > 0 {
            card(summary.name, (ru ? "Самый активный диалог · " : "Most active chat · ") + String(summary.busiest))
        }
        peers.removeAll()
    }

    private func card(_ value: String, _ caption: String, accent: Bool = false) {
        let list = context.sharedContext.currentPresentationData.with { $0.theme.list }
        let holder = UIView()
        holder.backgroundColor = accent ? list.itemAccentColor.withAlphaComponent(0.13) : list.itemBlocksBackgroundColor
        holder.layer.cornerRadius = 16
        let valueLabel = UILabel()
        valueLabel.font = .preferredFont(forTextStyle: .title1)
        valueLabel.textColor = accent ? list.itemAccentColor : list.itemPrimaryTextColor
        valueLabel.text = value
        let detail = UILabel()
        detail.font = .preferredFont(forTextStyle: .subheadline)
        detail.textColor = list.itemSecondaryTextColor
        detail.text = caption
        for label in [valueLabel, detail] {
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
        }
        let labels = UIStackView(arrangedSubviews: [valueLabel, detail])
        labels.axis = .vertical
        labels.spacing = 4
        labels.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(labels)
        NSLayoutConstraint.activate([
            labels.topAnchor.constraint(equalTo: holder.topAnchor, constant: 16),
            labels.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 18),
            labels.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -18),
            labels.bottomAnchor.constraint(equalTo: holder.bottomAnchor, constant: -16)
        ])
        stack.addArrangedSubview(holder)
    }
}
