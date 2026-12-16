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

    private var phrases: [String: Int] = [:]
    private(set) var hours = Array(repeating: 0, count: 24)
    private(set) var phraseLimitReached = false

    static func period(_ index: Int, now: Date) -> (Int32, Int32) {
        let calendar = Calendar(identifier: .gregorian)
        if index == 3 {
            let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1))!
            let end = calendar.date(byAdding: .year, value: 1, to: start)!
            return (Int32(start.timeIntervalSince1970), Int32(end.timeIntervalSince1970))
        }
        let durations = [7, 30, 365]
        let days = durations.indices.contains(index) ? durations[index] : 7
        let today = calendar.startOfDay(for: now)
        return (Int32((calendar.date(byAdding: .day, value: 1 - days, to: today) ?? today).timeIntervalSince1970), Int32.max)
    }

    var sentShare: Float {
        let total = sent + received
        return total == 0 ? 0 : Float(sent) / Float(total)
    }

    var favorite: (key: String, value: Int)? {
        guard let best = phrases.max(by: { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }), best.value > 1 else { return nil }
        return best
    }

    mutating func record(_ page: [(Int32, Bool, String)]) {
        add(page.map { ($0.0, $0.1) })
        for (_, outgoing, text) in page where outgoing && !text.isEmpty {
            let phrase = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased()
            guard !phrase.isEmpty, phrase.count <= 80, !phrase.contains("://"), !phrase.contains(where: { $0.isNumber }) else { continue }
            guard phrases.count < 25000 || phrases[phrase] != nil else { phraseLimitReached = true; continue }
            phrases[phrase, default: 0] += 1
        }
    }

    mutating func add(_ page: [(Int32, Bool)]) {
        for (timestamp, outgoing) in page {
            if outgoing { sent += 1 } else { received += 1 }
            let date = Date(timeIntervalSince1970: Double(timestamp))
            days.insert(calendar.startOfDay(for: date))
            hours[calendar.component(.hour, from: date)] += 1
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
    private let period: SkygramSegments
    private let chart: SkygramActivityChart
    private var lastPlot = Date.distantPast
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let progress = UILabel()
    private let single: (EnginePeer.Id, String)?
    private var job: WrappedJob?
    private var summary: SkygramActivitySummary { job?.summary ?? SkygramActivitySummary() }
    private var loading = false
    private let meter = UIProgressView(progressViewStyle: .default)
    private let loadButton = UIButton(type: .system)

    init(context: AccountContext, single: (EnginePeer.Id, String)? = nil) {
        self.single = single
        self.context = context
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        self.ru = ru
        self.chart = SkygramActivityChart(data: data)
        self.period = SkygramSegments(theme: data.theme, titles: ru ? ["7 дней", "30 дней", "365 дней", "2026"] : ["7 days", "30 days", "365 days", "2026"], selected: WrappedJob.existing(context, single)?.selection ?? 3)
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: data))
        self.title = ru ? "Итоги общения" : "Chat highlights"
        self.statusBar.statusBarStyle = data.theme.rootController.statusBarStyle.style
        self.period.changed = { [weak self] _ in self?.refresh() }
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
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
        meter.progressTintColor = theme.list.itemAccentColor
        stack.addArrangedSubview(meter)
        loadButton.tintColor = theme.list.itemAccentColor
        loadButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        loadButton.titleLabel?.adjustsFontSizeToFitWidth = true
        loadButton.backgroundColor = theme.list.itemAccentColor.withAlphaComponent(0.10)
        loadButton.layer.cornerRadius = 20
        loadButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        loadButton.addTarget(self, action: #selector(toggleLoad), for: .touchUpInside)
        stack.addArrangedSubview(loadButton)
        stack.addArrangedSubview(chart)
        self.displayNodeDidLoad()
        if SkygramChatFeature.wrapped.enabled, let current = WrappedJob.existing(context, single), current.selection == period.selectedSegmentIndex {
            attach(current)
        } else {
            refresh()
        }
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = self.navigationLayout(layout: layout).navigationFrame.maxY
        scroll.frame = CGRect(x: layout.safeInsets.left, y: top, width: max(0, layout.size.width - layout.safeInsets.left - layout.safeInsets.right), height: max(0, layout.size.height - top - layout.intrinsicInsets.bottom))
    }

    @objc private func refresh() {
        if let cached = WrappedJob.existing(context, single, selection: period.selectedSegmentIndex), !cached.excluded {
            job?.changed = nil
            attach(cached)
        } else {
            start(remote: false)
        }
    }

    @objc private func toggleLoad() {
        SkygramTapSound.play()
        if loading {
            job?.cancel()
            job = nil
            chart.isHidden = true
            progress.text = ru ? "Загрузка отменена" : "Loading cancelled"
            setLoading(false)
        } else {
            start(remote: job?.excluded != true)
        }
    }

    private func setLoading(_ value: Bool) {
        loading = value
        let title = value ? (ru ? "Отменить" : "Cancel") : (single == nil ? (ru ? "Загрузить все личные чаты" : "Load all private chats") : (ru ? "Загрузить историю чата" : "Load chat history"))
        loadButton.setTitle(title, for: .normal)
        meter.isHidden = !value
    }

    private func start(remote: Bool) {
        // Each period owns its work. Switching tabs only detaches the view.
        self.job?.changed = nil
        self.job = nil
        guard SkygramChatFeature.wrapped.enabled else { loadButton.isHidden = true; return }
        let task = WrappedJob(context: context, single: single, selection: period.selectedSegmentIndex, remote: remote, ru: ru)
        attach(task)
        task.start()
    }

    private func attach(_ task: WrappedJob) {
        task.lastViewed = Date()
        job = task
        chart.isHidden = true
        scroll.setContentOffset(.zero, animated: false)
        lastPlot = .distantPast
        task.changed = { [weak self] in self?.render() }
        render()
    }

    private func render() {
        guard let job else { return }
        setLoading(!job.finished)
        meter.progress = job.finished ? 1 : job.fraction
        progress.text = job.message
        loadButton.isHidden = !SkygramChatFeature.wrapped.enabled
        if job.finished || chart.isHidden {
            for view in stack.arrangedSubviews.dropFirst(5) { view.removeFromSuperview() }
        }
        if job.excluded {
            loadButton.setTitle(ru ? "Пересчитать" : "Recalculate", for: .normal)
            chart.isHidden = true
        } else if job.finished {
            showResult(remote: job.remote, partial: job.partial)
        } else if job.remote && Date().timeIntervalSince(lastPlot) >= 0.35 {
            hourlyChart()
        }
    }

    private func showResult(remote: Bool, partial: Bool) {
        let scope = single?.1 ?? (ru ? "Личные чаты и архив без ботов, скрытых и заблокированных диалогов" : "Private chats and archive excluding bots, hidden and locked chats")
        progress.text = scope + "\n" + (remote ? (ru ? "По истории Telegram" : "Telegram history") : (ru ? "Быстрый подсчёт по локальной истории" : "Quick count from local history"))
        if partial { progress.text = (progress.text ?? "") + (ru ? " · Данные неполные" : " · Incomplete data") }
        let firstResult = stack.arrangedSubviews.count
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        func count(_ value: Int) -> String { formatter.string(from: NSNumber(value: value)) ?? String(value) }
        let total = summary.sent + summary.received
        guard total > 0 else {
            chart.isHidden = true
            let hint = remote ? (ru ? "Выберите другой период" : "Try a different period") : (ru ? "Загрузите историю Telegram или выберите другой период" : "Load Telegram history or try another period")
            card(ru ? "Нет сообщений" : "No messages", hint)
            return
        }
        let days = count(summary.days.count)
        card(count(total), ru ? "Сообщений за период · активных дней " + days : "Messages · active days " + days, accent: true)
        let share = Int((summary.sentShare * 100).rounded())
        let balance = UIProgressView(progressViewStyle: .default)
        let list = context.sharedContext.currentPresentationData.with { $0.theme.list }
        balance.progressTintColor = list.itemAccentColor
        balance.trackTintColor = list.itemAccentColor.withAlphaComponent(0.23)
        balance.progress = summary.sentShare
        balance.isAccessibilityElement = false
        balance.heightAnchor.constraint(equalToConstant: 6).isActive = true
        balance.layer.cornerRadius = 3
        balance.clipsToBounds = true
        stack.addArrangedSubview(balance)
        let comparison = UIStackView()
        comparison.axis = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
        comparison.distribution = .fillEqually
        comparison.spacing = 10
        comparison.addArrangedSubview(makeCard(count(summary.sent), (ru ? "Отправлено" : "Sent") + " · \(share)%"))
        comparison.addArrangedSubview(makeCard(count(summary.received), (ru ? "Получено" : "Received") + " · \(100 - share)%"))
        stack.addArrangedSubview(comparison)
        if let phrase = summary.favorite {
            card(phrase.key, (ru ? "Частое исходящее сообщение · " : "Frequent outgoing message · ") + String(phrase.value) + "×" + (summary.phraseLimitReached ? " ≈" : ""))
        }
        if let peak = summary.hours.indices.max(by: { summary.hours[$0] < summary.hours[$1] }), summary.hours[peak] > 0 {
            card(String(format: "%02d:00", peak), ru ? "Самый активный час" : "Busiest hour")
        }
        hourlyChart()
        if single == nil { card(String(summary.activeChats), ru ? "Активных диалогов" : "Active chats") }
        if single == nil && summary.busiest > 0 {
            card(summary.name, (ru ? "Самый активный диалог · " : "Most active chat · ") + String(summary.busiest))
        }
        if !UIAccessibility.isReduceMotionEnabled, SkygramStyledSurface.motion.enabled, !context.sharedContext.currentPresentationData.with({ $0.reduceMotion }), isViewLoaded, view.window != nil {
            for (index, holder) in stack.arrangedSubviews.dropFirst(firstResult).prefix(5).enumerated() {
                holder.alpha = 0
                holder.transform = CGAffineTransform(translationX: 0, y: 10)
                UIView.animate(withDuration: 0.24, delay: Double(index) * 0.035, options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction], animations: {
                    holder.alpha = 1
                    holder.transform = .identity
                })
            }
        }
    }

    private func hourlyChart() {
        lastPlot = Date()
        let counts = summary.hours
        guard let peak = counts.indices.max(by: { counts[$0] < counts[$1] }), counts[peak] > 0 else {
            chart.isHidden = true
            return
        }
        let first = chart.isHidden
        chart.isHidden = false
        chart.update(samples: counts.map { Double($0) }, times: counts.indices.map { String(format: "%02d:00", $0) },
                     labels: counts.map { String($0) }, title: ru ? "Сообщений за час" : "Messages by hour",
                     tint: context.sharedContext.currentPresentationData.with { $0.theme.list.itemAccentColor },
                     index: first ? peak : nil)
    }

    private func card(_ value: String, _ caption: String, accent: Bool = false) {
        stack.addArrangedSubview(makeCard(value, caption, accent: accent))
    }

    private func makeCard(_ value: String, _ caption: String, accent: Bool = false) -> UIView {
        let list = context.sharedContext.currentPresentationData.with { $0.theme.list }
        let holder = UIView()
        holder.isAccessibilityElement = true
        holder.accessibilityLabel = caption
        holder.accessibilityValue = value
        holder.backgroundColor = accent ? list.itemAccentColor.withAlphaComponent(0.13) : list.itemBlocksBackgroundColor
        holder.layer.cornerRadius = accent ? 24 : 16
        holder.layer.cornerCurve = .continuous
        let valueLabel = UILabel()
        let font = accent ? UIFont.monospacedDigitSystemFont(ofSize: 38, weight: .bold) : UIFont.systemFont(ofSize: 22, weight: .semibold)
        valueLabel.font = UIFontMetrics(forTextStyle: accent ? .largeTitle : .title2).scaledFont(for: font)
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
        labels.spacing = 5
        if accent { labels.alignment = .center }
        labels.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(labels)
        NSLayoutConstraint.activate([
            labels.topAnchor.constraint(equalTo: holder.topAnchor, constant: 16),
            labels.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 18),
            labels.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -18),
            labels.bottomAnchor.constraint(equalTo: holder.bottomAnchor, constant: -16)
        ])
        return holder
    }
}

public func skygramChatReport(context: AccountContext, peer: EnginePeer.Id, title: String) -> ViewController {
    SkygramWrappedController(context: context, single: (peer, title))
}

// Main-queue jobs own their subscriptions independently of the navigation stack.
private final class WrappedJob: NSObject {
    private static var jobs: [String: WrappedJob] = [:]
    private var protectedPeers = Set<Int64>()
    var lastViewed = Date()
    private var completedAt: Date?
    static func key(_ context: AccountContext, _ single: (EnginePeer.Id, String)?) -> String {
        "\(context.account.id.int64)/" + (single.map { String($0.0.toInt64()) } ?? "all")
    }

    private var cacheKey: String { Self.key(context, single) + "/period/" + String(selection) }
    static func existing(_ context: AccountContext, _ single: (EnginePeer.Id, String)?, selection: Int? = nil) -> WrappedJob? {
        let prefix = key(context, single) + "/period/"
        if let selection { return jobs[prefix + String(selection)] }
        return jobs.filter { $0.key.hasPrefix(prefix) }.values.max {
            $0.lastViewed < $1.lastViewed
        }
    }

    let context: AccountContext
    let selection: Int
    let ru: Bool
    var changed: (() -> Void)?
    var message: String? { didSet { notify() } }
    var fraction: Float = 0
    var excluded = false
    var finished = false
    private var background: UIBackgroundTaskIdentifier = .invalid
    private var lastPlot = Date.distantPast
    private let work = MetaDisposable()
    private var generation = 0
    var summary = SkygramActivitySummary()
    private var peers: [(EnginePeer.Id, String)] = []
    private var since: Int32 = 0
    var partial = false

    private let single: (EnginePeer.Id, String)?
    private var users: [EnginePeer.Id: TelegramUser] = [:]
    private var until = Int32.max
    var remote = false

    init(context: AccountContext, single: (EnginePeer.Id, String)?, selection: Int, remote: Bool, ru: Bool) {
        self.context = context
        self.single = single
        self.selection = selection
        self.remote = remote
        self.ru = ru
        super.init()
        for name in [SkygramChatLock.didChange, AyuGramHiddenChats.didChangeNotification, SkygramLocalFolders.didChange, AyuGramSettings.didChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged(_:)), name: name, object: nil)
        }
    }

    @objc private func settingsChanged(_ note: Notification) {
        guard note.name != AyuGramSettings.didChange || !SkygramChatFeature.wrapped.enabled else { return }
        let folderChange = note.name == SkygramLocalFolders.didChange
        let check = { [weak self] in
            guard let self else { return }
            if folderChange && self.protectedPeers == SkygramLocalFolders.protectedPeers(account: self.context.account.id.int64) { return }
            self.invalidate()
        }
        if Thread.isMainThread { check() }
        else { DispatchQueue.main.async(execute: check) }
    }

    private func notify() { changed?() }

    func cancel() {
        generation += 1
        work.dispose()
        endBackground()
        changed = nil
        NotificationCenter.default.removeObserver(self)
        let key = self.cacheKey
        if Self.jobs[key] === self { Self.jobs[key] = nil }
        peers.removeAll()
        users.removeAll()
        summary = SkygramActivitySummary()
    }

    private func invalidate() {
        let callback = changed
        cancel()
        excluded = true
        finished = true
        message = ru ? "Расчёт остановлен из-за изменения приватности" : "Stopped because privacy settings changed"
        callback?()
    }

    private func endBackground() {
        guard background != .invalid else { return }
        let task = background
        background = .invalid
        UIApplication.shared.endBackgroundTask(task)
    }

    private func finish() {
        work.set(nil)
        endBackground()
        finished = true
        completedAt = Date()
        let cached = Self.jobs.filter { $0.value.completedAt != nil }.sorted {
            ($0.value.completedAt ?? .distantPast) < ($1.value.completedAt ?? .distantPast)
        }
        for entry in cached.dropLast(4) { Self.jobs[entry.key] = nil }
        peers.removeAll()
        users.removeAll()
        notify()
        // Drop the cache entry without invalidating a report still on screen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 600) { [weak self] in
            guard let self else { return }
            let key = self.cacheKey
            if Self.jobs[key] === self { Self.jobs[key] = nil }
        }
    }

    func start() {
        let key = self.cacheKey
        Self.jobs[key]?.cancel()
        Self.jobs[key] = self
        protectedPeers = SkygramLocalFolders.protectedPeers(account: context.account.id.int64)
        background = UIApplication.shared.beginBackgroundTask(withName: "SkygramWrapped") { [weak self] in
            self?.endBackground()
        }
        let token = generation
        let bounds = SkygramActivitySummary.period(selection, now: Date())
        since = bounds.0
        until = bounds.1
        if let single {
            guard allowed(single.0) else {
                excluded = true
                message = ru ? "Чат исключён настройками приватности" : "Excluded by privacy settings"
                finish()
                return
            }
            peers = [single]
            scan(token, index: 0)
        } else if remote {
            dialogs(token, archive: false, cursor: nil)
        } else {
            message = ru ? "Считаем сообщения на устройстве…" : "Counting messages on this device…"
            work.set((combineLatest(context.engine.messages.chatList(group: .root, count: 500), context.engine.messages.chatList(group: .archive, count: 500))
            |> take(1) |> deliverOnMainQueue).startStrict(next: { [weak self] main, archive in
                guard let self, self.generation == token else { return }
                self.partial = main.hasEarlier || archive.hasEarlier
                for item in main.items + archive.items {
                    guard case let .user(user) = item.renderedPeer.peer, item.messages.contains(where: { $0.timestamp >= self.since }) else { continue }
                    self.include(user)
                }
                DispatchQueue.main.async { [weak self] in self?.scan(token, index: 0) }
            }))
        }
    }

    private func allowed(_ id: EnginePeer.Id) -> Bool {
        !protectedPeers.contains(id.toInt64()) && !id.isRepliesOrVerificationCodes && !id.isTelegramNotifications && !SkygramChatLock.lockedPeers(account: context.account.id.int64).contains(id.toInt64()) && !AyuGramHiddenChats.shared.isHidden(id.toInt64())
    }

    private func include(_ user: TelegramUser) {
        let locked = SkygramChatLock.lockedPeers(account: context.account.id.int64)
        guard user.botInfo == nil, user.id != context.account.peerId, !user.id.isRepliesOrVerificationCodes, !user.id.isTelegramNotifications, users[user.id] == nil,
              !protectedPeers.contains(user.id.toInt64()), !locked.contains(user.id.toInt64()), !AyuGramHiddenChats.shared.isHidden(user.id.toInt64()) else { return }
        users[user.id] = user
        peers.append((user.id, EnginePeer(user).compactDisplayTitle))
    }

    private func dialogs(_ token: Int, archive: Bool, cursor: SkygramDialogCursor?) {
        guard token == generation else { return }
        message = (archive ? (ru ? "Загружаем архив" : "Loading archive") : (ru ? "Загружаем диалоги" : "Loading chats")) + " · \(peers.count)"
        work.set((context.engine.messages.skygramPrivateDialogs(archive: archive, cursor: cursor) |> deliverOnMainQueue).startStrict(next: { [weak self] page in
            guard let self, self.generation == token else { return }
            if let page { page.users.forEach(self.include) }
            if page?.incomplete != false { self.partial = true }
            DispatchQueue.main.async { [weak self] in
                if let next = page?.next { self?.dialogs(token, archive: archive, cursor: next) }
                else if !archive { self?.dialogs(token, archive: true, cursor: nil) }
                else { self?.scan(token, index: 0) }
            }
        }))
    }

    private func scan(_ token: Int, index: Int, before: EngineMessage.Index? = nil, offset: Int32 = 0, count: Int = 0) {
        guard token == generation else { return }
        guard SkygramChatFeature.wrapped.enabled else { invalidate(); return }
        guard peers.indices.contains(index) else { finish(); return }
        let (peer, title) = peers[index]
        guard allowed(peer) else { invalidate(); return }
        fraction = Float(index) / Float(peers.count)
        message = (remote ? (ru ? "Загрузка" : "Loading") : (ru ? "Подсчёт" : "Counting")) + " · \(index + 1)/\(peers.count) · \(title)\n" + (ru ? "Сообщений " : "Messages ") + String(summary.sent + summary.received)
        let advance: ([(Int32, Bool, String)], EngineMessage.Index?, Int32) -> Void = { [weak self] rows, next, older in
            guard let self, token == self.generation else { return }
            let valid = rows.filter { $0.0 >= self.since && $0.0 < self.until }
            self.summary.record(valid)
            if self.remote, Date().timeIntervalSince(self.lastPlot) >= 0.35 {
                self.lastPlot = Date()
                self.notify()
            }
            let total = count + valid.count
            let done = next == nil && older == 0
            if done { self.summary.finishChat(title, messages: total) }
            DispatchQueue.main.async { [weak self] in
                self?.scan(token, index: done ? index + 1 : index, before: next, offset: older, count: done ? 0 : total)
            }
        }
        if remote {
            let own = context.account.peerId
            let lower = since
            work.set((context.engine.messages.ayuExportHistoryPage(peerId: peer, offsetId: offset, reportUser: users[peer])
            |> deliverOnMainQueue).startStrict(next: { [weak self] page in
                guard let self, self.generation == token else { return }
                guard let page else { self.partial = true; advance([], nil, 0); return }
                var older: Int32 = 0
                if let last = page.messages.last, last.timestamp >= lower, last.id.id > 1 {
                    if offset == 0 || last.id.id < offset { older = last.id.id } else { self.partial = true }
                }
                let rows: [(Int32, Bool, String)] = page.messages.compactMap { message in
                    guard offset == 0 || message.id.id < offset, let author = message.author?.id, author == own || author == peer,
                          !message.media.contains(where: { $0 is TelegramMediaAction }) else { return nil }
                    return (message.timestamp, author == own, author == own && message.text.utf8.count <= 256 ? message.text : "")
                }
                advance(rows, nil, older)
            }))
        } else {
            work.set((context.engine.messages.skygramActivity(peerId: peer, since: since, before: before)
            |> deliverOnMainQueue).startStrict(next: { rows, next in advance(rows, next, 0) }))
        }
    }

}
