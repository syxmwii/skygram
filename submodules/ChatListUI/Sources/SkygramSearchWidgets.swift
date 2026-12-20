import Display
import TelegramCore
import SwiftSignalKit
import PromptUI
import AsyncDisplayKit
import AccountContext
import PresentationDataUtils
import Foundation
import UIKit
import SGSimpleSettings
import TelegramPresentationData
import ComponentFlow
import GlassBackgroundComponent

private final class NortGramWidgetPill: UIView {
    private let panel = GlassBackgroundView()
    let icon = UIImageView()
    var dark = false
    override init(frame: CGRect) {
        super.init(frame: frame)
        panel.isUserInteractionEnabled = false
        icon.contentMode = .scaleAspectFit
        addSubview(panel)
        addSubview(icon)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        panel.frame = bounds
        panel.update(size: bounds.size, cornerRadius: bounds.height / 2, isDark: dark, tintColor: .init(kind: .panel), transition: .immediate)
        icon.frame = CGRect(x: 10, y: (bounds.height - 16) / 2, width: 16, height: 16)
    }
}

/// Compact, horizontally scrolling pills hosted by the search accessory.
final class SkygramSearchWidgetsView: UIView {
    static let preferredHeight: CGFloat = 40.0
    static let verticalInset: CGFloat = 6.0
    static var slotHeight: CGFloat { preferredHeight + 2 * verticalInset }

    private let eventPill = SkygramSearchWidgetsView.makePill()
    private let contactsPill = SkygramSearchWidgetsView.makePill()
    private let musicPill = SkygramSearchWidgetsView.makePill()
    private var pills: [(UILabel, UILabel, UIView)] {
        [currencyPill, weatherPill, windPill, rainPill, clockPill, datePill, eventPill, contactsPill, musicPill]
    }
    private let lockState = MetaDisposable()
    private var unlocked = false
    weak var host: ChatListControllerImpl? {
        didSet {
            guard host !== oldValue else { return }
            unlocked = false
            conceal()
            lockState.set(nil)
            guard let host else { return }
            lockState.set((host.context.sharedContext.appLockContext.isPasscodeLocked
            |> deliverOnMainQueue).start(next: { [weak self] locked in
                self?.unlocked = !locked
                self?.liveChanged()
            }))
        }
    }
    var account: Int64 = 0
    private weak var contactsSheet: ActionSheetController?
    private var dragged = false
    private var startX: CGFloat = 0
    private var live: SkygramLiveStatus { SkygramLiveStatus.status(account) }
    private let scrollView = UIScrollView()
    private let stackView = UIStackView()
    private let currencyPill = SkygramSearchWidgetsView.makePill()
    private let weatherPill = SkygramSearchWidgetsView.makePill()
    private var currencyTitle: UILabel { return self.currencyPill.0 }
    private var currencyValue: UILabel { return self.currencyPill.1 }
    private var weatherTitle: UILabel { return self.weatherPill.0 }
    private var weatherValue: UILabel { return self.weatherPill.1 }
    private var currencyLoading = false
    private var city = SkygramWidgetsSettings.city
    private var ru = false
    private var configured = false
    private var timer: Foundation.Timer?
    private var requestNumber = 0
    private var weatherTask: NortGramForecastRequest?
    private var yandexWeather = false
    private var forecast: SkygramForecast?
    var showWeather: ((SkygramWidgetsSettings.City, SkygramForecast?) -> Void)?
    private let clockPill = SkygramSearchWidgetsView.makePill()
    private let datePill = SkygramSearchWidgetsView.makePill()
    private let windPill = SkygramSearchWidgetsView.makePill()
    private let rainPill = SkygramSearchWidgetsView.makePill()
    private var currencyLastLoad = Date.distantPast
    private var weatherLastLoad = Date.distantPast
    private var weatherFailed = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.scrollView.showsHorizontalScrollIndicator = false
        self.scrollView.alwaysBounceHorizontal = false
        self.scrollView.scrollsToTop = false
        self.scrollView.contentInsetAdjustmentBehavior = .never
        self.scrollView.contentInset = UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 4.0)
        self.addSubview(self.scrollView)
        self.stackView.axis = .horizontal
        self.stackView.spacing = 8.0
        self.stackView.alignment = .center
        self.stackView.distribution = .fill
        self.scrollView.addSubview(self.stackView)
        for (index, pill) in pills.enumerated() {
            pill.2.tag = index
            stackView.addArrangedSubview(pill.2)
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(reorder(_:)))
            hold.minimumPressDuration = 0.32
            pill.2.addGestureRecognizer(hold)
            if index >= 6 {
                pill.2.accessibilityTraits = .button
                let tap = UITapGestureRecognizer(target: self, action: #selector(openExtra(_:)))
                tap.require(toFail: hold)
                pill.2.addGestureRecognizer(tap)
                pill.1.widthAnchor.constraint(lessThanOrEqualToConstant: 188).isActive = true
            }
        }
        for name in [SkygramLiveStatus.changed, UIAccessibility.reduceMotionStatusDidChangeNotification, UIApplication.didBecomeActiveNotification, DesignStyle.didChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(liveChanged), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(conceal), name: UIApplication.willResignActiveNotification, object: nil)
        for name in [AyuGramHiddenChats.didChangeNotification, SkygramLocalPins.didChange, SkygramLocalFolders.didChange, SkygramChatLock.didChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(dismissContacts), name: name, object: nil)
        }
        for pill in [weatherPill, windPill, rainPill] {
            pill.2.accessibilityTraits = .button
            pill.2.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(openWeather)))
        }
        self.currencyTitle.text = "Курсы ЦБ"
        self.currencyValue.text = "—"
        self.weatherTitle.text = "Погода"
        self.weatherValue.text = "—"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func movePill(_ key: String, by delta: Int) -> Bool {
        let visible = stackView.arrangedSubviews.filter { !$0.isHidden }.map { SkygramWidgetsSettings.identifiers[$0.tag] }
        var order = SkygramWidgetsSettings.order
        guard let index = visible.firstIndex(of: key), visible.indices.contains(index + delta),
              let first = order.firstIndex(of: key), let second = order.firstIndex(of: visible[index + delta]) else { return false }
        order.swapAt(first, second)
        SkygramWidgetsSettings.order = order
        return true
    }

    @objc private func reorder(_ gesture: UILongPressGestureRecognizer) {
        guard let view = gesture.view else { return }
        let x = gesture.location(in: stackView).x
        let key = SkygramWidgetsSettings.identifiers[view.tag]
        switch gesture.state {
        case .began:
            startX = x
            dragged = false
            scrollView.isScrollEnabled = false
            stackView.bringSubviewToFront(view)
            view.alpha = 0.8
            UISelectionFeedbackGenerator().selectionChanged()
        case .changed:
            if abs(x - startX) > 5 { dragged = true }
            guard dragged else { return }
            view.transform = CGAffineTransform(translationX: x - startX, y: 0)
            let left = scrollView.contentOffset.x
            let delta: CGFloat = x < left + 24 ? -10 : (x > left + bounds.width - 24 ? 10 : 0)
            scrollView.contentOffset.x = max(0, min(left + delta, scrollView.contentSize.width - bounds.width))
        case .ended, .failed, .cancelled:
            scrollView.isScrollEnabled = true
            view.transform = .identity
            view.alpha = 1
            guard gesture.state == .ended else { return }
            if !dragged { SkygramWidgetsSettings.cycleSize(key); return }
            var order = SkygramWidgetsSettings.order.filter { $0 != key }
            let target = stackView.arrangedSubviews.first { $0 !== view && !$0.isHidden && $0.center.x > x }
            let next = target.flatMap { order.firstIndex(of: SkygramWidgetsSettings.identifiers[$0.tag]) } ?? order.count
            order.insert(key, at: next)
            SkygramWidgetsSettings.order = order
        default: break
        }
    }

    private var meterTimer: Foundation.Timer?
    private var readingLevels = false
    private var meterRevision = 0
    private func refreshMeter() {
        guard !readingLevels, window != nil, live.playing, !musicPill.2.isHidden,
              !UIAccessibility.isReduceMotionEnabled, UIApplication.shared.applicationState == .active,
              let read = live.readLevels else { return }
        let expected = account
        let revision = meterRevision
        readingLevels = true
        read { [weak self] levels in
            guard let self else { return }
            self.readingLevels = false
            guard self.account == expected, self.meterRevision == revision, self.live.playing, self.window != nil else { return }
            if let levels {
                self.musicPill.0.layer.removeAnimation(forKey: "levels")
                self.musicPill.0.text = levels
            }
        }
    }

    @objc private func dismissContacts() {
        contactsSheet?.dismissAnimated()
        contactsSheet = nil
    }

    @objc private func conceal() {
        dismissContacts()
        meterRevision &+= 1
        meterTimer?.invalidate()
        musicPill.0.layer.removeAnimation(forKey: "levels")
        for pill in [musicPill, eventPill] {
            pill.1.text = "—"
            pill.2.accessibilityLabel = nil
        }
    }

    @objc private func liveChanged() {
        guard unlocked, UIApplication.shared.applicationState == .active else { conceal(); return }
        if configured && window != nil { updateEvent(Date()) }
        meterRevision &+= 1
        meterTimer?.invalidate()
        meterTimer = nil
        guard window != nil, !musicPill.2.isHidden else {
            musicPill.0.layer.removeAnimation(forKey: "levels")
            musicPill.1.text = nil
            musicPill.2.accessibilityLabel = nil
            return
        }
        musicPill.1.text = live.title.isEmpty ? (ru ? "Нет трека" : "No track") : (SkygramDetail.islandPrivate.enabled ? (ru ? "Музыка" : "Music") : live.title)
        musicPill.0.text = live.playing ? "▂▆▃▅" : "▶"
        let layer = musicPill.0.layer
        if live.playing && !UIAccessibility.isReduceMotionEnabled && SkygramStyledSurface.motion.enabled {
            meterTimer = Foundation.Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.refreshMeter() }
            if layer.animation(forKey: "levels") == nil {
                let pulse = CAKeyframeAnimation(keyPath: "transform.scale.y")
                pulse.values = [0.55, 1, 0.7, 1.15, 0.55]
                pulse.duration = 0.85
                pulse.repeatCount = .infinity
                layer.add(pulse, forKey: "levels")
            }
        } else { layer.removeAnimation(forKey: "levels") }
        updateAccessibility()
        setNeedsLayout()
    }

    @objc private func openExtra(_ gesture: UITapGestureRecognizer) {
        guard unlocked, let host, let index = gesture.view?.tag else { return }
        let context = host.context
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let account = self.account
        let ru = self.ru
        if index == 8 {
            if !live.title.isEmpty { live.toggle?() }
            else {
                host.present(textAlertController(context: context, title: "V.Music", text: ru ? "Запустите трек на вкладке «Музыка»." : "Start a track on the Music tab.", actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]), in: .window(.root))
            }
            return
        }
        let sheet = ActionSheetController(presentationData: data)
        func show(_ items: [ActionSheetItem], on target: ChatListControllerImpl) {
            sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: data.strings.Common_Cancel, action: { [weak sheet] in sheet?.dismissAnimated() })
            ])])
            target.present(sheet, in: .window(.root))
        }
        if index == 6 {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: ru ? "ru_RU" : "en_US")
            formatter.setLocalizedDateFormatFromTemplate("EEE d MMM")
            var items: [ActionSheetItem] = []
            for day in 0..<7 {
                guard let date = Calendar.current.date(byAdding: .day, value: day, to: Date()) else { continue }
                let title = formatter.string(from: date)
                let value = SkygramWidgetsSettings.event(account, date)
                items.append(ActionSheetButtonItem(title: title + " · " + (value.isEmpty ? "+" : value), action: { [weak host, weak sheet] in
                    sheet?.dismissAnimated()
                    host?.present(promptController(context: context, text: title, subtitle: ru ? "Только на этом устройстве. Очистите поле для удаления." : "On this device only. Clear to delete.", value: value, placeholder: ru ? "Событие" : "Event", characterLimit: 100, apply: { text in
                        guard let text else { return }
                        SkygramWidgetsSettings.setEvent(text, account: account, date: date)
                    }), in: .window(.root))
                }))
            }
            show(items, on: host)
        } else if index == 7 {
            let excluded = skygramSearchExcludedPeers(account: account)
            func visible(_ id: EnginePeer.Id) -> Bool {
                !excluded.contains(id.toInt64()) && SkygramChatFeature.localPins.enabled && id.namespace == Namespaces.Peer.CloudUser && id != context.account.peerId &&
                !id.isRepliesOrVerificationCodes && !id.isTelegramNotifications &&
                !AyuGramHiddenChats.shared.isHidden(id.toInt64()) && !SkygramChatLock.isLocked(peer: id.toInt64(), account: account) &&
                SkygramLocalPins.contains(account: account, peer: id.toInt64())
            }
            let ids = Array(SkygramLocalPins.peers(account: account).lazy.map { EnginePeer.Id($0) }.filter(visible).prefix(12))
            let empty = ActionSheetTextItem(title: ru ? "Закрепите личный чат локально через меню чата." : "Pin a private chat locally using its chat menu.")
            guard !ids.isEmpty else { show([empty], on: host); return }
            let _ = (context.engine.data.get(EngineDataMap(ids.map { TelegramEngine.EngineData.Item.Peer.Peer(id: $0) }))
            |> deliverOnMainQueue).startStandalone(next: { [weak self, weak host] peers in
                guard let self, let host, self.unlocked, self.host === host, self.account == account,
                      self.window != nil, UIApplication.shared.applicationState == .active else { return }
                self.contactsSheet = sheet
                var items: [ActionSheetItem] = []
                let currentExcluded = skygramSearchExcludedPeers(account: account)
                for id in ids {
                    guard !currentExcluded.contains(id.toInt64()), visible(id), let peer = peers[id] ?? nil, case let .user(user) = peer, user.botInfo == nil else { continue }
                    items.append(ActionSheetButtonItem(title: peer.debugDisplayTitle, action: { [weak host, weak sheet] in
                        sheet?.dismissAnimated()
                        guard visible(id), !skygramSearchExcludedPeers(account: account).contains(id.toInt64()), let navigation = host?.navigationController as? NavigationController else { return }
                        context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigation, context: context, chatLocation: .peer(peer)))
                    }))
                }
                show(items.isEmpty ? [empty] : items, on: host)
            })
        }
    }

    private static func makePill() -> (UILabel, UILabel, UIView) {
        let container = NortGramWidgetPill(frame: .zero)
        container.layer.cornerRadius = 17.0
        container.layer.masksToBounds = true
        let title = UILabel()
        title.font = .systemFont(ofSize: 12.0, weight: .medium)
        let value = UILabel()
        value.font = .systemFont(ofSize: 13.0, weight: .medium)
        value.numberOfLines = 1
        container.isAccessibilityElement = true
        container.addSubview(title)
        container.addSubview(value)
        title.translatesAutoresizingMaskIntoConstraints = false
        value.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 31.0),
            title.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            value.leadingAnchor.constraint(equalTo: title.trailingAnchor, constant: 6.0),
            value.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10.0),
            value.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            container.heightAnchor.constraint(equalToConstant: 30.0)
        ])
        return (title, value, container)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.scrollView.frame = self.bounds
        let height = max(0.0, self.bounds.height)
        let size = self.stackView.systemLayoutSizeFitting(CGSize(width: UIView.layoutFittingCompressedSize.width, height: height), withHorizontalFittingPriority: .fittingSizeLevel, verticalFittingPriority: .required)
        self.stackView.frame = CGRect(x: 0.0, y: 0.0, width: size.width, height: max(height, 0.0))
        self.scrollView.contentSize = CGSize(width: size.width, height: height)
        if !scrollView.isDragging && !scrollView.isDecelerating {
            scrollView.contentOffset.x = min(max(0, scrollView.contentOffset.x), max(0, size.width + 4 - bounds.width))
        }
    }

    func update(theme: PresentationTheme, currency: Bool, weather: Bool, russian: Bool) {
        self.currencyPill.2.isHidden = !currency
        self.weatherPill.2.isHidden = !weather
        self.currencyTitle.text = russian ? "Курсы ЦБ" : "CBR"
        configured = true
        ru = russian
        let location = SkygramWidgetsSettings.city
        let wantsForecast = weather || SkygramWidgetsSettings.wind || SkygramWidgetsSettings.rain
        let useYandex = UserDefaults.standard.bool(forKey: "nortgram.yandex.weather")
        if location != city || !wantsForecast || useYandex != yandexWeather {
            yandexWeather = useYandex
            weatherFailed = false
            requestNumber += 1
            weatherTask?.cancel()
            weatherTask = nil
            weatherLastLoad = .distantPast
            city = location
            forecast = nil
            for pill in [weatherPill, windPill, rainPill] { pill.1.text = "—" }
        }
        self.weatherTitle.text = location.name == "Москва" && !russian ? "Moscow" : location.name
        clockPill.2.isHidden = !SkygramWidgetsSettings.clock
        datePill.2.isHidden = !SkygramWidgetsSettings.calendar
        windPill.2.isHidden = !SkygramWidgetsSettings.wind
        rainPill.2.isHidden = !SkygramWidgetsSettings.rain
        clockPill.0.text = russian ? "Время" : "Time"
        datePill.0.text = russian ? "Сегодня" : "Today"
        windPill.0.text = russian ? "Ветер" : "Wind"
        rainPill.0.text = russian ? "Осадки" : "Rain"
        eventPill.2.isHidden = !SkygramWidgetsSettings.events
        contactsPill.2.isHidden = !SkygramWidgetsSettings.contacts
        musicPill.2.isHidden = !SkygramWidgetsSettings.music
        contactsPill.0.text = russian ? "Контакты" : "Contacts"
        contactsPill.1.text = russian ? "Контакты" : "Contacts"
        eventPill.0.text = russian ? "Планы" : "Plans"
        let ids = SkygramWidgetsSettings.identifiers
        for (position, id) in SkygramWidgetsSettings.order.enumerated() {
            guard let index = ids.firstIndex(of: id) else { continue }
            let pill = pills[index]
            if stackView.arrangedSubviews[position] !== pill.2 {
                stackView.removeArrangedSubview(pill.2)
                stackView.insertArrangedSubview(pill.2, at: position)
            }
            let size = SkygramWidgetsSettings.size(id)
            let height: CGFloat = 34
            pill.2.constraints.first(where: { $0.firstAttribute == .height && $0.secondItem == nil })?.constant = height
            pill.2.layer.cornerRadius = height * 0.5
            pill.0.font = .systemFont(ofSize: CGFloat(10 + size * 2), weight: .medium)
            pill.1.font = .systemFont(ofSize: CGFloat(11 + size * 2), weight: .medium)
            pill.2.accessibilityCustomActions = [
                UIAccessibilityCustomAction(name: russian ? "Изменить размер" : "Change size", actionHandler: { _ in
                    SkygramWidgetsSettings.cycleSize(id)
                    return true
                }),
                UIAccessibilityCustomAction(name: russian ? "Переместить влево" : "Move left", actionHandler: { [weak self] _ in
                    self?.movePill(id, by: -1) ?? false
                }),
                UIAccessibilityCustomAction(name: russian ? "Переместить вправо" : "Move right", actionHandler: { [weak self] _ in
                    self?.movePill(id, by: 1) ?? false
                })
            ]
            pill.2.accessibilityHint = russian ? "Удерживайте для смены размера, перетащите для сортировки" : "Hold to resize or drag to reorder"
        }
        liveChanged()
        let searchTheme = theme.rootController.navigationSearchBar
        let icons = ["banknote", "cloud.sun", "wind", "cloud.rain", "clock", "calendar", "calendar.badge.clock", "person.2", "music.note"]
        for (index, pill) in pills.enumerated() {
            if let surface = pill.2 as? NortGramWidgetPill {
                surface.dark = theme.overallDarkAppearance
                surface.icon.image = UIImage(systemName: icons[index], withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
                surface.icon.tintColor = theme.list.itemAccentColor
                surface.setNeedsLayout()
            }
            pill.0.textColor = theme.list.itemSecondaryTextColor
            pill.1.textColor = searchTheme.inputTextColor
        }
        self.updateAccessibility()
        self.setNeedsLayout()
        // Each source has its own refresh clock so enabling one never waits for the other.
        tick()
    }

    private func updateAccessibility() {
        for pill in pills {
            if pill.2 === musicPill.2 {
                let action = live.playing ? (ru ? "Приостановить" : "Pause") : (ru ? "Воспроизвести" : "Play")
                pill.2.accessibilityLabel = [action, musicPill.1.text ?? ""].joined(separator: ", ")
                continue
            }
            pill.2.accessibilityLabel = [pill.0.text, pill.1.text].compactMap { $0 }.joined(separator: ", ")
        }
    }

    private func loadCurrency() {
        guard let url = URL(string: "https://www.cbr-xml-daily.ru/daily_json.js") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            var text: String?
            if let data, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let values = object["Valute"] as? [String: Any] {
                func value(_ code: String) -> Double? {
                    guard let entry = values[code] as? [String: Any], let nominal = entry["Nominal"] as? Double, nominal > 0, let raw = entry["Value"] as? Double else { return nil }
                    return raw / nominal
                }
                if let usd = value("USD"), let eur = value("EUR") {
                    text = String(format: "USD %.2f · EUR %.2f", usd, eur)
                }
            }
            DispatchQueue.main.async {
                if let text {
                    self?.currencyValue.text = text
                } else {
                    self?.currencyLastLoad = Date().addingTimeInterval(-840)
                }
                self?.currencyLoading = false
                self?.updateAccessibility()
                self?.setNeedsLayout()
            }
        }.resume()
    }

    private func loadWeather() {
        if let cached = SkygramForecast.cached(city), cached.date > weatherLastLoad {
            weatherLastLoad = cached.date
            weatherFailed = false
            displayForecast(cached.value)
        }
        guard weatherTask == nil, Date().timeIntervalSince(weatherLastLoad) > (weatherFailed ? 60 : 900) else { return }
        let location = city
        requestNumber += 1
        let request = requestNumber
        weatherTask = SkygramForecast.request(location) { [weak self] result in
            guard let self, self.requestNumber == request, self.city == location else { return }
            self.weatherTask = nil
            self.weatherLastLoad = Date()
            self.weatherFailed = result == nil
            self.displayForecast(result ?? self.forecast)
        }
    }

    private func displayForecast(_ result: SkygramForecast?) {
        forecast = result
        weatherValue.text = (result?.temperature ?? "—") + (weatherFailed && result != nil ? " · ↻" : "")
        windPill.1.text = result.map { String(format: "%.1f", $0.current.wind_speed_10m / 3.6) + (ru ? " м/с" : " m/s") } ?? "—"
        rainPill.1.text = (result?.hourly.precipitation_probability.first ?? nil).map { "\($0)%" } ?? "—"
        updateAccessibility()
        setNeedsLayout()
    }

    @objc private func openWeather() { showWeather?(city, forecast) }

    private func updateEvent(_ now: Date) {
        guard unlocked, !eventPill.2.isHidden, UIApplication.shared.applicationState == .active else { return }
        let text = SkygramWidgetsSettings.event(account, now)
        eventPill.1.text = text.isEmpty ? (ru ? "На неделю" : "This week") : text
        eventPill.2.accessibilityLabel = [eventPill.0.text, eventPill.1.text].compactMap { $0 }.joined(separator: ", ")
        setNeedsLayout()
    }

    @objc private func tick() {
        let now = Date()
        if !currencyPill.2.isHidden && !currencyLoading && now.timeIntervalSince(currencyLastLoad) > 900 {
            currencyLoading = true
            currencyLastLoad = now
            loadCurrency()
        }
        if !clockPill.2.isHidden {
            let values = Calendar.current.dateComponents([.hour, .minute], from: now)
            clockPill.1.text = String(format: "%02d:%02d", values.hour ?? 0, values.minute ?? 0)
        }
        updateEvent(now)
        if !datePill.2.isHidden {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: ru ? "ru_RU" : "en_US")
            formatter.setLocalizedDateFormatFromTemplate("EEE d MMM")
            datePill.1.text = formatter.string(from: now)
        }
        if !weatherPill.2.isHidden || !rainPill.2.isHidden || !windPill.2.isHidden { loadWeather() }
        updateAccessibility()
        setNeedsLayout()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        meterTimer?.invalidate()
        timer?.invalidate()
        guard window != nil else { liveChanged(); return }
        if configured { tick(); liveChanged() }
        timer = Foundation.Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.tick() }
    }

    deinit { lockState.dispose(); meterTimer?.invalidate(); timer?.invalidate(); weatherTask?.cancel() }
}

/// Keeps widgets and forum topic tags in the header's existing search attachment.
final class SkygramSearchAccessoryComponent: Component {
    let theme: PresentationTheme
    let topicTags: AnyComponent<Empty>?
    let currency: Bool
    let weather: Bool
    let russian: Bool
    let city = SkygramWidgetsSettings.city
    weak var host: ChatListControllerImpl?
    let account: Int64
    let privateMusic = SkygramDetail.islandPrivate.enabled
    let order = SkygramWidgetsSettings.order
    let sizes = SkygramWidgetsSettings.identifiers.map { SkygramWidgetsSettings.size($0) }
    let today: String
    let extras = [SkygramWidgetsSettings.music, SkygramWidgetsSettings.contacts, SkygramWidgetsSettings.events, SkygramWidgetsSettings.clock, SkygramWidgetsSettings.calendar, SkygramWidgetsSettings.wind, SkygramWidgetsSettings.rain]
    let showWeather: (SkygramWidgetsSettings.City, SkygramForecast?) -> Void

    init(host: ChatListControllerImpl?, account: Int64, theme: PresentationTheme, topicTags: AnyComponent<Empty>?, currency: Bool, weather: Bool, russian: Bool, showWeather: @escaping (SkygramWidgetsSettings.City, SkygramForecast?) -> Void) {
        self.host = host
        self.account = account
        self.today = SkygramWidgetsSettings.event(account, Date())
        self.showWeather = showWeather
        self.theme = theme
        self.topicTags = topicTags
        self.currency = currency
        self.weather = weather
        self.russian = russian
    }

    static func ==(lhs: SkygramSearchAccessoryComponent, rhs: SkygramSearchAccessoryComponent) -> Bool {
        return lhs.theme === rhs.theme && lhs.topicTags == rhs.topicTags && lhs.currency == rhs.currency && lhs.weather == rhs.weather && lhs.russian == rhs.russian && lhs.city == rhs.city && lhs.extras == rhs.extras && lhs.privateMusic == rhs.privateMusic && lhs.order == rhs.order && lhs.sizes == rhs.sizes && lhs.account == rhs.account && lhs.today == rhs.today && lhs.host === rhs.host
    }

    final class View: UIView {
        private let widgets = SkygramSearchWidgetsView()
        private let tags = ComponentView<Empty>()

        override init(frame: CGRect) {
            super.init(frame: frame)
            self.addSubview(self.widgets)
        }

        required init?(coder: NSCoder) {
            preconditionFailure()
        }

        func update(component: SkygramSearchAccessoryComponent, availableSize: CGSize, transition: ComponentTransition) -> CGSize {
            var y: CGFloat = 0.0
            if let topicTags = component.topicTags {
                let size = self.tags.update(transition: transition, component: topicTags, environment: {}, containerSize: availableSize)
                if let view = self.tags.view {
                    if view.superview == nil {
                        self.addSubview(view)
                    }
                    view.isHidden = false
                    view.frame = CGRect(origin: .zero, size: size)
                }
                y += size.height
            } else {
                self.tags.view?.isHidden = true
            }
            self.widgets.account = component.account
            self.widgets.host = component.host
            self.widgets.showWeather = component.showWeather
            self.widgets.update(theme: component.theme, currency: component.currency, weather: component.weather, russian: component.russian)
            let verticalInset = SkygramSearchWidgetsView.verticalInset
            let rowY = floorToScreenPixels(y) + verticalInset
            self.widgets.frame = CGRect(x: 16.0, y: rowY, width: max(0.0, availableSize.width - 32.0), height: SkygramSearchWidgetsView.preferredHeight)
            return CGSize(width: availableSize.width, height: self.widgets.frame.maxY + verticalInset)
        }
    }

    func makeView() -> View {
        return View(frame: .zero)
    }

    func update(view: View, availableSize: CGSize, state: EmptyComponentState, environment: Environment<Empty>, transition: ComponentTransition) -> CGSize {
        return view.update(component: self, availableSize: availableSize, transition: transition)
    }
}

final class NortGramForecastRequest {
    private var task: URLSessionDataTask?

    func start(_ endpoint: URL, fallback: URL?, completion: @escaping (SkygramForecast?) -> Void) {
        let request = URLRequest(url: endpoint, timeoutInterval: 8)
        task = URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            let result = (response as? HTTPURLResponse)?.statusCode == 200 ? data.flatMap { try? JSONDecoder().decode(SkygramForecast.self, from: $0) } : nil
            DispatchQueue.main.async { [weak self] in
                guard let self, self.task != nil else { return }
                if result == nil, let fallback {
                    self.start(fallback, fallback: nil, completion: completion)
                    return
                }
                self.task = nil
                completion(result)
            }
        }
        task?.resume()
    }

    func cancel() {
        task?.cancel()
        task = nil
    }
    deinit { task?.cancel() }
}

struct SkygramForecast: Decodable {
    let provider: String?
    struct Current: Decodable {
        let temperature_2m: Double
        let weather_code: Int
        let wind_speed_10m: Double
        let relative_humidity_2m: Int
    }
    struct Hourly: Decodable {
        let time: [Double]
        let temperature_2m: [Double?]
        let weather_code: [Int?]
        let precipitation_probability: [Int?]
        let wind_speed_10m: [Double?]?
        let uv_index: [Double?]?
        let is_day: [Int?]?
        let apparent_temperature: [Double?]?
    }
    let timezone: String
    let current: Current
    let hourly: Hourly

    var count: Int {
        min(24, hourly.time.count, hourly.temperature_2m.count, hourly.weather_code.count, hourly.precipitation_probability.count)
    }

    func values(metric: Int) -> [Double?] {
        let series: [Double?]
        switch metric {
        case 1: series = hourly.apparent_temperature ?? []
        case 2: series = hourly.precipitation_probability.map { $0.map(Double.init) }
        case 3: series = (hourly.wind_speed_10m ?? []).map { $0.map { $0 / 3.6 } }
        case 4: series = hourly.uv_index ?? []
        default: series = hourly.temperature_2m
        }
        return (0..<count).map { series.indices.contains($0) ? series[$0] : nil }
    }

    static func symbol(_ code: Int) -> String {
        switch code {
        case 0: return "☀️"
        case 1, 2: return "⛅️"
        case 3: return "☁️"
        case 45, 48: return "🌫️"
        case 51...67, 80...82: return "🌧️"
        case 71...77, 85, 86: return "❄️"
        case 95...99: return "⛈️"
        default: return "·"
        }
    }

    var range: (low: Double, high: Double)? {
        let samples = hourly.temperature_2m.prefix(count).compactMap { $0 }
        guard let low = samples.min(), let high = samples.max() else { return nil }
        return (low, high)
    }

    func condition(russian: Bool) -> String {
        switch current.weather_code {
        case 0: return russian ? "Ясно" : "Clear"
        case 1, 2: return russian ? "Переменная облачность" : "Partly cloudy"
        case 3: return russian ? "Пасмурно" : "Overcast"
        case 45, 48: return russian ? "Туман" : "Fog"
        case 51...57: return russian ? "Морось" : "Drizzle"
        case 61...67, 80...82: return russian ? "Дождь" : "Rain"
        case 71...77, 85, 86: return russian ? "Снег" : "Snow"
        case 95...99: return russian ? "Гроза" : "Thunderstorm"
        default: return russian ? "Сейчас" : "Now"
        }
    }

    func hourlySymbol(_ index: Int) -> String {
        guard (0..<count).contains(index), let code = hourly.weather_code[index] else { return "—" }
        if let day = hourly.is_day, day.indices.contains(index), day[index] == 0 {
            if code == 0 { return "🌙" }
            if code == 1 || code == 2 { return "☁️" }
        }
        return Self.symbol(code)
    }

    var temperature: String { Self.symbol(current.weather_code) + String(format: " %.0f°", current.temperature_2m) }

    // A single location in memory, shared between the search pills and the forecast.
    private static var last: (city: SkygramWidgetsSettings.City, date: Date, value: SkygramForecast)?
    static func cached(_ city: SkygramWidgetsSettings.City) -> (date: Date, value: SkygramForecast)? {
        guard let last, last.city == city, (last.value.provider == "yandex") == UserDefaults.standard.bool(forKey: "nortgram.yandex.weather"), (0..<900).contains(Date().timeIntervalSince(last.date)) else { return nil }
        return (last.date, last.value)
    }

    static func request(_ city: SkygramWidgetsSettings.City, completion: @escaping (SkygramForecast?) -> Void) -> NortGramForecastRequest {
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(city.latitude)&longitude=\(city.longitude)&current=temperature_2m,weather_code,wind_speed_10m,relative_humidity_2m&hourly=temperature_2m,precipitation_probability,weather_code,wind_speed_10m,uv_index,is_day,apparent_temperature&forecast_hours=24&timeformat=unixtime&timezone=auto")!
        let request = NortGramForecastRequest()
        let finish: (SkygramForecast?) -> Void = { result in
            if let result, city == SkygramWidgetsSettings.city { last = (city, Date(), result) }
            completion(result)
        }
        if UserDefaults.standard.bool(forKey: "nortgram.yandex.weather"),
           let endpoint = URL(string: "https://vmusic.space:8444/weather?lat=\(city.latitude)&lon=\(city.longitude)") {
            request.start(endpoint, fallback: url, completion: finish)
        } else {
            request.start(url, fallback: nil, completion: finish)
        }
        return request
    }
}

final class SkygramForecastController: ViewController {
    private let data: PresentationData
    private let city: SkygramWidgetsSettings.City
    private var forecast: SkygramForecast?
    private var task: NortGramForecastRequest?
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var refreshFailed = false
    private var metric = 0
    private var ru: Bool { data.strings.baseLanguageCode.hasPrefix("ru") }

    init(context: AccountContext, city: SkygramWidgetsSettings.City, forecast: SkygramForecast?) {
        self.city = city
        self.forecast = SkygramForecast.cached(city)?.value ?? forecast
        let data = context.sharedContext.currentPresentationData.with { $0 }
        self.data = data
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: data))
        self.title = city.name
        self.statusBar.statusBarStyle = data.theme.rootController.statusBarStyle.style
    }
    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { task?.cancel() }

    override func loadDisplayNode() {
        displayNode = ASDisplayNode()
        displayNode.backgroundColor = data.theme.list.blocksBackgroundColor
        displayNode.view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -16),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32)
        ])
        displayNodeDidLoad()
        if SkygramForecast.cached(city) == nil { reloadForecast() } else { render() }
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = navigationLayout(layout: layout).navigationFrame.maxY
        scroll.frame = CGRect(x: layout.safeInsets.left, y: top, width: layout.size.width - layout.safeInsets.left - layout.safeInsets.right, height: max(0, layout.size.height - top - layout.intrinsicInsets.bottom))
    }

    @objc private func reloadForecast() {
        guard task == nil else { return }
        refreshFailed = false
        task = SkygramForecast.request(city) { [weak self] value in
            guard let self else { return }
            self.task = nil
            self.refreshFailed = value == nil
            if let value { self.forecast = value }
            self.render()
            if SkygramChartMotion.animated(self.data) {
                self.stack.layer.animateAlpha(from: 0.35, to: 1, duration: 0.2)
            }
        }
        render()
    }

    private func render() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let theme = data.theme.list
        func row(_ fields: [String], hero: Bool = false) {
            let group = UIStackView()
            group.axis = hero ? .vertical : .horizontal
            group.alignment = .center
            group.distribution = hero ? .fill : .equalSpacing
            group.isLayoutMarginsRelativeArrangement = true
            group.layoutMargins = UIEdgeInsets(top: hero ? 22 : 12, left: 16, bottom: hero ? 22 : 12, right: 16)
            group.spacing = 6
            let backing = UIView()
            backing.backgroundColor = hero ? theme.itemAccentColor.withAlphaComponent(0.13) : theme.itemBlocksBackgroundColor
            backing.layer.cornerRadius = hero ? 26 : 16
            backing.layer.cornerCurve = .continuous
            backing.frame = group.bounds
            backing.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            group.insertSubview(backing, at: 0)
            for (index, text) in fields.enumerated() {
                let label = UILabel()
                label.text = text
                label.textColor = hero && index == 0 ? theme.itemAccentColor : theme.itemPrimaryTextColor
                label.font = hero && index == 0 ? UIFont.monospacedDigitSystemFont(ofSize: 50, weight: .medium) : .preferredFont(forTextStyle: hero && index == 1 ? .headline : .subheadline)
                label.adjustsFontForContentSizeCategory = true
                label.numberOfLines = 0
                label.textAlignment = .center
                label.adjustsFontSizeToFitWidth = !hero
                group.addArrangedSubview(label)
            }
            stack.addArrangedSubview(group)
        }
        if let forecast {
            if refreshFailed { row([ru ? "Нет связи. Показан предыдущий прогноз." : "Refresh failed. Showing the previous forecast."]) }
            else if task != nil { row([ru ? "Обновление…" : "Updating…"]) }
            let wind = String(format: "%.1f", forecast.current.wind_speed_10m / 3.6)
            let humidity = forecast.current.relative_humidity_2m
            var overview = [forecast.temperature, forecast.condition(russian: ru)]
            if let range = forecast.range {
                let interval = ru ? "Ближайшие часы" : "Coming hours"
                overview.append(interval + String(format: "   ↓ %.0f°   ↑ %.0f°", range.low, range.high))
            }
            row(overview, hero: true)
            row([ru ? "Ветер \(wind) м/с" : "Wind \(wind) m/s", ru ? "Влажность \(humidity)%" : "Humidity \(humidity)%"])
            let format = DateFormatter()
            format.timeZone = TimeZone(identifier: forecast.timezone) ?? .current
            format.dateFormat = "HH:mm"
            var localCalendar = Calendar(identifier: .gregorian)
            localCalendar.timeZone = format.timeZone
            if forecast.count > 0 {
                let selector = SkygramSegments(theme: data.theme, titles: ru ? ["°C", "Ощущ.", "Дождь", "Ветер", "УФ"] : ["°C", "Feels", "Rain", "Wind", "UV"], selected: metric)
                let chart = SkygramActivityChart(data: data)
                let times = forecast.hourly.time.prefix(forecast.count).map { format.string(from: Date(timeIntervalSince1970: $0)) }
                let daylight = (forecast.hourly.is_day ?? []).map { $0 == 1 }
                let titles = ru ? ["Температура", "Ощущается как", "Вероятность осадков", "Скорость ветра", "УФ-индекс"] : ["Temperature", "Feels like", "Precipitation chance", "Wind speed", "UV index"]
                let formats = ["%.0f°", "%.0f°", "%.0f%%", ru ? "%.1f м/с" : "%.1f m/s", "%.1f"]
                let colors: [UIColor] = [theme.itemAccentColor, .systemOrange, .systemBlue, .systemTeal, .systemPurple]
                selector.changed = { [weak self, weak chart] index in
                    guard let self, titles.indices.contains(index) else { return }
                    self.metric = index
                    let values = forecast.values(metric: index)
                    let labels = values.map { value in value.map { String(format: formats[index], $0) } ?? "—" }
                    chart?.update(samples: values, times: times, labels: labels, title: titles[index], tint: colors[index], daylight: daylight, fromZero: index >= 2)
                }
                stack.addArrangedSubview(selector)
                stack.addArrangedSubview(chart)
                selector.changed?(metric)
            }
            if forecast.count > 0 {
                let title = UILabel()
                title.text = ru ? "Прогноз по часам" : "Hourly forecast"
                title.font = .preferredFont(forTextStyle: .headline)
                title.textColor = theme.itemPrimaryTextColor
                title.adjustsFontForContentSizeCategory = true
                stack.addArrangedSubview(title)
                let strip = UIScrollView()
                strip.showsHorizontalScrollIndicator = false
                strip.backgroundColor = theme.itemBlocksBackgroundColor
                strip.layer.cornerRadius = 18
                strip.layer.cornerCurve = .continuous
                let hours = UIStackView()
                hours.spacing = 6
                hours.translatesAutoresizingMaskIntoConstraints = false
                strip.addSubview(hours)
                NSLayoutConstraint.activate([
                    hours.topAnchor.constraint(equalTo: strip.contentLayoutGuide.topAnchor, constant: 12),
                    hours.bottomAnchor.constraint(equalTo: strip.contentLayoutGuide.bottomAnchor, constant: -12),
                    hours.leadingAnchor.constraint(equalTo: strip.contentLayoutGuide.leadingAnchor, constant: 12),
                    hours.trailingAnchor.constraint(equalTo: strip.contentLayoutGuide.trailingAnchor, constant: -12),
                    hours.heightAnchor.constraint(equalTo: strip.frameLayoutGuide.heightAnchor, constant: -24)
                ])
                let start = Date(timeIntervalSince1970: forecast.hourly.time[0])
                for index in 0..<forecast.count {
                    let date = Date(timeIntervalSince1970: forecast.hourly.time[index])
                    let nextDay = !localCalendar.isDate(start, inSameDayAs: date)
                    let time = format.string(from: date) + (nextDay ? " +1" : "")
                    let rain = forecast.hourly.precipitation_probability[index].map { "\($0)%" } ?? "—"
                    let temp = forecast.hourly.temperature_2m[index].map { String(format: "%.0f°", $0) } ?? "—"
                    let column = UIStackView()
                    column.axis = .vertical
                    column.spacing = 7
                    column.alignment = .center
                    column.isAccessibilityElement = true
                    column.accessibilityLabel = [time, forecast.hourlySymbol(index), temp, (ru ? "Осадки " : "Rain ") + rain].joined(separator: ", ")
                    column.widthAnchor.constraint(greaterThanOrEqualToConstant: 62).isActive = true
                    for (i, text) in [time, forecast.hourlySymbol(index), temp, rain].enumerated() {
                        let label = UILabel()
                        label.text = text
                        label.font = .preferredFont(forTextStyle: i == 1 ? .title2 : (i == 2 ? .headline : .caption1))
                        label.adjustsFontForContentSizeCategory = true
                        label.textColor = i == 3 ? theme.itemAccentColor : (i == 0 ? theme.itemSecondaryTextColor : theme.itemPrimaryTextColor)
                        column.addArrangedSubview(label)
                    }
                    hours.addArrangedSubview(column)
                }
                stack.addArrangedSubview(strip)
            }
            row([(forecast.provider == "yandex" ? (ru ? "Яндекс Погода" : "Yandex Weather") : "Open-Meteo") + " · " + forecast.timezone])
        } else {
            row([task != nil ? (ru ? "Загрузка прогноза…" : "Loading forecast…") : (ru ? "Не удалось получить прогноз" : "Forecast unavailable")])
        }
        if task == nil {
            let button = HighlightTrackingButton(frame: .zero)
            button.setTitleColor(theme.itemAccentColor, for: .normal)
            button.setTitle(ru ? "Обновить прогноз" : "Refresh forecast", for: .normal)
            button.tintColor = theme.itemAccentColor
            button.addTarget(self, action: #selector(reloadForecast), for: .touchUpInside)
            button.heightAnchor.constraint(equalToConstant: 48).isActive = true
            stack.addArrangedSubview(button)
        }
    }
}
