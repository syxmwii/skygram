import Foundation
import UIKit
import Display
import AsyncDisplayKit
import TelegramCore
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import SGSimpleSettings

public func skygramStreakScreen(context: AccountContext, peerId: EnginePeer.Id) -> ViewController? {
    guard SkygramStreakSettings.enabled, peerId.namespace == Namespaces.Peer.CloudUser,
          peerId != context.account.peerId, !peerId.isRepliesOrVerificationCodes, !peerId.isTelegramNotifications,
          !SkygramChatLock.isLocked(peer: peerId.toInt64(), account: context.account.id.int64),
          !AyuGramHiddenChats.shared.isHidden(peerId.toInt64()) else { return nil }
    return SkygramStreakScreen(context: context, peer: peerId)
}

private final class SkygramStreakScreen: ViewController {
    private let context: AccountContext
    private let peer: EnginePeer.Id
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let chart: SkygramActivityChart
    private let flame = UIImageView(image: UIImage(systemName: "flame.fill"))
    private let count = UILabel()
    private let note = UILabel()

    init(context: AccountContext, peer: EnginePeer.Id) {
        self.context = context
        self.peer = peer
        let data = context.sharedContext.currentPresentationData.with { $0 }
        chart = SkygramActivityChart(data: data)
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: data))
        title = data.strings.baseLanguageCode.hasPrefix("ru") ? "Огоньки" : "Message streak"
        statusBar.statusBarStyle = data.theme.rootController.statusBarStyle.style
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { NotificationCenter.default.removeObserver(self) }

    override func loadDisplayNode() {
        displayNode = ASDisplayNode()
        displayNode.view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -16),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32),
            flame.heightAnchor.constraint(equalToConstant: 80)
        ])
        flame.contentMode = .scaleAspectFit
        count.font = .monospacedDigitSystemFont(ofSize: 38, weight: .bold)
        note.font = .preferredFont(forTextStyle: .body)
        note.adjustsFontForContentSizeCategory = true
        for label in [note, count] {
            label.numberOfLines = 0
            label.textAlignment = .center
        }
        for element in [flame, count, chart, note] as [UIView] { stack.addArrangedSubview(element) }
        displayNodeDidLoad()
        for name in [SkygramChatLock.didChange, AyuGramHiddenChats.didChangeNotification, UIApplication.didBecomeActiveNotification, UIApplication.significantTimeChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
        refresh()
    }

    @objc private func refresh() {
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        let account = context.account.id.int64
        displayNode.backgroundColor = data.theme.list.blocksBackgroundColor
        note.textColor = data.theme.list.itemSecondaryTextColor
        guard SkygramStreakSettings.enabled, !SkygramChatLock.isLocked(peer: peer.toInt64(), account: account),
              !AyuGramHiddenChats.shared.isHidden(peer.toInt64()) else {
            chart.isHidden = true
            flame.isHidden = true
            count.text = nil
            note.text = ru ? "Серия недоступна" : "Streak unavailable"
            return
        }
        chart.isHidden = false
        flame.isHidden = false
        let snapshot = SkygramStreakStore.snapshot(account: account, peer: peer.toInt64())
        let now = Date()
        let days = snapshot.week(now: now)
        let score = snapshot.count(now: now)
        count.text = String(score)
        count.textColor = data.theme.list.itemPrimaryTextColor
        flame.tintColor = score == 0 ? data.theme.list.itemSecondaryTextColor : .systemOrange
        let scale = 0.60 + 0.40 * CGFloat(min(30, score)) / 30
        flame.transform = CGAffineTransform(scaleX: scale, y: scale)
        if score > 0 && SkygramChartMotion.animated(data) {
            flame.layer.animateScale(from: scale * 0.78, to: scale, duration: 0.4, timingFunction: kCAMediaTimingFunctionSpring)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: ru ? "ru_RU" : "en_US")
        formatter.dateFormat = "EE"
        let states = ru ? ["Нет сообщений", "Только вы", "Собеседник", "Оба писали"] : ["No messages", "Only you", "Only them", "Both wrote"]
        chart.update(samples: days.map { Double($0.state.nonzeroBitCount) }, times: days.map { formatter.string(from: $0.date) },
                     labels: days.map { states[Int($0.state & 3)] }, title: ru ? "Последние 7 дней" : "Last 7 days",
                     tint: .systemOrange, index: 6)
        note.text = ru ? "Первый огонёк появляется, когда вы оба пишете три дня подряд. Каждый следующий взаимный день добавляет один огонёк. Учитывается история на этом устройстве." : "Write to each other for three days in a row to earn the first flame. Each additional mutual day adds one. Based on history on this device."
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = navigationLayout(layout: layout).navigationFrame.maxY
        scroll.frame = CGRect(x: layout.safeInsets.left, y: top, width: layout.size.width - layout.safeInsets.left - layout.safeInsets.right, height: max(0, layout.size.height - top - layout.intrinsicInsets.bottom))
    }
}
