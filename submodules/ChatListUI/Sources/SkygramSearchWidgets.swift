import Display
import AsyncDisplayKit
import AccountContext
import PresentationDataUtils
import Foundation
import UIKit
import SGSimpleSettings
import TelegramPresentationData
import ComponentFlow

/// Compact, horizontally scrolling pills hosted by the search accessory.
final class SkygramSearchWidgetsView: UIView {
    static let preferredHeight: CGFloat = 40.0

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
    private var weatherTask: URLSessionDataTask?
    private var forecast: SkygramForecast?
    var showWeather: ((SkygramWidgetsSettings.City, SkygramForecast?) -> Void)?
    private let clockPill = SkygramSearchWidgetsView.makePill()
    private let datePill = SkygramSearchWidgetsView.makePill()
    private let windPill = SkygramSearchWidgetsView.makePill()
    private let rainPill = SkygramSearchWidgetsView.makePill()
    private var currencyLastLoad = Date.distantPast
    private var weatherLastLoad = Date.distantPast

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
        self.stackView.addArrangedSubview(self.currencyPill.2)
        self.stackView.addArrangedSubview(self.weatherPill.2)
        for pill in [windPill, rainPill, clockPill, datePill] { stackView.addArrangedSubview(pill.2) }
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

    private static func makePill() -> (UILabel, UILabel, UIView) {
        let container = UIView()
        container.layer.cornerRadius = 15.0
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
            title.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10.0),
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
    }

    func update(theme: PresentationTheme, currency: Bool, weather: Bool, russian: Bool) {
        self.currencyPill.2.isHidden = !currency
        self.weatherPill.2.isHidden = !weather
        self.currencyTitle.text = russian ? "Курсы ЦБ" : "CBR"
        configured = true
        ru = russian
        let location = SkygramWidgetsSettings.city
        let wantsForecast = weather || SkygramWidgetsSettings.wind || SkygramWidgetsSettings.rain
        if location != city || !wantsForecast {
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
        let searchTheme = theme.rootController.navigationSearchBar
        for pill in [self.currencyPill, self.weatherPill, windPill, rainPill, clockPill, datePill] {
            pill.2.backgroundColor = searchTheme.inputFillColor
            pill.0.textColor = searchTheme.inputIconColor
            pill.1.textColor = searchTheme.inputTextColor
        }
        self.updateAccessibility()
        self.setNeedsLayout()
        // Each source has its own refresh clock so enabling one never waits for the other.
        if currency && !self.currencyLoading && Date().timeIntervalSince(self.currencyLastLoad) > 900.0 {
            self.currencyLoading = true
            self.currencyLastLoad = Date()
            self.loadCurrency()
        }
        tick()
    }

    private func updateAccessibility() {
        for pill in [self.currencyPill, self.weatherPill, windPill, rainPill, clockPill, datePill] {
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
                if let text { self?.currencyValue.text = text }
                self?.currencyLoading = false
                self?.updateAccessibility()
                self?.setNeedsLayout()
            }
        }.resume()
    }

    private func loadWeather() {
        guard weatherTask == nil, Date().timeIntervalSince(weatherLastLoad) > 900 else { return }
        let location = city
        requestNumber += 1
        let request = requestNumber
        weatherTask = SkygramForecast.request(location) { [weak self] result in
            guard let self, self.requestNumber == request, self.city == location else { return }
            self.weatherTask = nil
            self.weatherLastLoad = result == nil ? Date().addingTimeInterval(-840) : Date()
            self.forecast = result
            self.weatherValue.text = result?.temperature ?? "—"
            self.windPill.1.text = result.map { String(format: "%.1f", $0.current.wind_speed_10m / 3.6) + (self.ru ? " м/с" : " m/s") } ?? "—"
            self.rainPill.1.text = (result?.hourly.precipitation_probability.first ?? nil).map { "\($0)%" } ?? "—"
            self.updateAccessibility()
            self.setNeedsLayout()
        }
    }

    @objc private func openWeather() { showWeather?(city, forecast) }

    @objc private func tick() {
        let now = Date()
        if !clockPill.2.isHidden {
            let values = Calendar.current.dateComponents([.hour, .minute], from: now)
            clockPill.1.text = String(format: "%02d:%02d", values.hour ?? 0, values.minute ?? 0)
        }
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
        timer?.invalidate()
        guard window != nil else { return }
        if configured { tick() }
        timer = Foundation.Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.tick() }
    }

    deinit { timer?.invalidate(); weatherTask?.cancel() }
}

/// Keeps widgets and forum topic tags in the header's existing search attachment.
final class SkygramSearchAccessoryComponent: Component {
    let theme: PresentationTheme
    let topicTags: AnyComponent<Empty>?
    let currency: Bool
    let weather: Bool
    let russian: Bool
    let city = SkygramWidgetsSettings.city
    let extras = [SkygramWidgetsSettings.clock, SkygramWidgetsSettings.calendar, SkygramWidgetsSettings.wind, SkygramWidgetsSettings.rain]
    let showWeather: (SkygramWidgetsSettings.City, SkygramForecast?) -> Void

    init(theme: PresentationTheme, topicTags: AnyComponent<Empty>?, currency: Bool, weather: Bool, russian: Bool, showWeather: @escaping (SkygramWidgetsSettings.City, SkygramForecast?) -> Void) {
        self.showWeather = showWeather
        self.theme = theme
        self.topicTags = topicTags
        self.currency = currency
        self.weather = weather
        self.russian = russian
    }

    static func ==(lhs: SkygramSearchAccessoryComponent, rhs: SkygramSearchAccessoryComponent) -> Bool {
        return lhs.theme === rhs.theme && lhs.topicTags == rhs.topicTags && lhs.currency == rhs.currency && lhs.weather == rhs.weather && lhs.russian == rhs.russian && lhs.city == rhs.city && lhs.extras == rhs.extras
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
            self.widgets.showWeather = component.showWeather
            self.widgets.update(theme: component.theme, currency: component.currency, weather: component.weather, russian: component.russian)
            self.widgets.frame = CGRect(x: 16.0, y: y, width: max(0.0, availableSize.width - 32.0), height: SkygramSearchWidgetsView.preferredHeight)
            return CGSize(width: availableSize.width, height: y + SkygramSearchWidgetsView.preferredHeight)
        }
    }

    func makeView() -> View {
        return View(frame: .zero)
    }

    func update(view: View, availableSize: CGSize, state: EmptyComponentState, environment: Environment<Empty>, transition: ComponentTransition) -> CGSize {
        return view.update(component: self, availableSize: availableSize, transition: transition)
    }
}

struct SkygramForecast: Decodable {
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

    var temperature: String { Self.symbol(current.weather_code) + String(format: " %.0f°", current.temperature_2m) }

    static func request(_ city: SkygramWidgetsSettings.City, completion: @escaping (SkygramForecast?) -> Void) -> URLSessionDataTask {
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(city.latitude)&longitude=\(city.longitude)&current=temperature_2m,weather_code,wind_speed_10m,relative_humidity_2m&hourly=temperature_2m,precipitation_probability,weather_code,wind_speed_10m,uv_index,is_day,apparent_temperature&forecast_hours=24&timeformat=unixtime&timezone=auto")!
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            let result = data.flatMap { try? JSONDecoder().decode(SkygramForecast.self, from: $0) }
            DispatchQueue.main.async { completion(result) }
        }
        task.resume()
        return task
    }
}

final class SkygramForecastController: ViewController {
    private let data: PresentationData
    private let city: SkygramWidgetsSettings.City
    private var forecast: SkygramForecast?
    private var task: URLSessionDataTask?
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var metric = 0
    private var ru: Bool { data.strings.baseLanguageCode.hasPrefix("ru") }

    init(context: AccountContext, city: SkygramWidgetsSettings.City, forecast: SkygramForecast?) {
        self.city = city
        self.forecast = forecast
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
        if forecast == nil { reloadForecast() } else { render() }
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = navigationLayout(layout: layout).navigationFrame.maxY
        scroll.frame = CGRect(x: layout.safeInsets.left, y: top, width: layout.size.width - layout.safeInsets.left - layout.safeInsets.right, height: max(0, layout.size.height - top - layout.intrinsicInsets.bottom))
    }

    @objc private func reloadForecast() {
        guard task == nil else { return }
        task = SkygramForecast.request(city) { [weak self] value in
            guard let self else { return }
            self.task = nil
            self.forecast = value
            self.render()
            if SkygramChartMotion.animated(self.data) {
                self.stack.layer.animateAlpha(from: 0.35, to: 1, duration: 0.2)
            }
        }
        render()
    }

    private func render() {
        scroll.setContentOffset(.zero, animated: false)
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
            backing.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            group.insertSubview(backing, at: 0)
            for (index, text) in fields.enumerated() {
                let label = UILabel()
                label.text = text
                label.textColor = hero && index == 0 ? theme.itemAccentColor : theme.itemPrimaryTextColor
                label.font = hero && index == 0 ? Font.semibold(42) : Font.regular(16)
                label.numberOfLines = hero ? 0 : 1
                label.textAlignment = .center
                label.adjustsFontSizeToFitWidth = !hero
                group.addArrangedSubview(label)
            }
            stack.addArrangedSubview(group)
        }
        if let forecast {
            let wind = String(format: "%.1f", forecast.current.wind_speed_10m / 3.6)
            let humidity = forecast.current.relative_humidity_2m
            row([forecast.temperature, ru ? "Ветер \(wind) м/с · Влажность \(humidity)%" : "Wind \(wind) m/s · Humidity \(humidity)%"], hero: true)
            let format = DateFormatter()
            format.timeZone = TimeZone(identifier: forecast.timezone)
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
            row([ru ? "Местное время" : "Local time", ru ? "Осадки" : "Rain"])
            let hours = forecast.hourly
            for index in 0..<forecast.count {
                let date = Date(timeIntervalSince1970: hours.time[index])
                if index > 0 && !localCalendar.isDate(date, inSameDayAs: Date(timeIntervalSince1970: hours.time[index - 1])) {
                    row([ru ? "Следующий день" : "Next day"])
                }
                let time = format.string(from: date)
                let rain = hours.precipitation_probability[index].map { "\($0)%" } ?? "—"
                let temp = hours.temperature_2m[index].map { String(format: "%.0f°", $0) } ?? "—"
                row([time, SkygramForecast.symbol(hours.weather_code[index] ?? -1), temp, rain])
            }
            row(["Open-Meteo · " + forecast.timezone])
        } else {
            row([task != nil ? (ru ? "Загрузка прогноза…" : "Loading forecast…") : (ru ? "Не удалось получить прогноз" : "Forecast unavailable")])
        }
        if task == nil {
            let button = UIButton(type: .system)
            button.setTitle(ru ? "Обновить прогноз" : "Refresh forecast", for: .normal)
            button.tintColor = theme.itemAccentColor
            button.addTarget(self, action: #selector(reloadForecast), for: .touchUpInside)
            button.heightAnchor.constraint(equalToConstant: 48).isActive = true
            stack.addArrangedSubview(button)
        }
    }
}
