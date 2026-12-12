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
    private var weatherLoading = false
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
        self.weatherTitle.text = russian ? "Москва" : "Moscow"
        let searchTheme = theme.rootController.navigationSearchBar
        for pill in [self.currencyPill, self.weatherPill] {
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
        if weather && !self.weatherLoading && Date().timeIntervalSince(self.weatherLastLoad) > 900.0 {
            self.weatherLoading = true
            self.weatherLastLoad = Date()
            self.loadWeather()
        }
    }

    private func updateAccessibility() {
        for pill in [self.currencyPill, self.weatherPill] {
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
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=55.7558&longitude=37.6173&current=temperature_2m,weather_code&timezone=Europe%2FMoscow") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            var text: String?
            if let data, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let current = object["current"] as? [String: Any], let temperature = current["temperature_2m"] as? Double {
                let code = current["weather_code"] as? Int ?? -1
                let symbol: String
                switch code {
                case 0: symbol = "☀︎"
                case 1, 2: symbol = "⛅︎"
                case 3: symbol = "☁︎"
                case 45, 48: symbol = "≋"
                case 51...67, 80...82: symbol = "☂︎"
                case 71...77, 85, 86: symbol = "❄︎"
                case 95...99: symbol = "ϟ"
                default: symbol = ""
                }
                text = String(format: "%@ %.0f°", symbol, temperature)

            }
            DispatchQueue.main.async {
                if let text { self?.weatherValue.text = text }
                self?.weatherLoading = false
                self?.updateAccessibility()
                self?.setNeedsLayout()
            }
        }.resume()
    }
}

/// Keeps widgets and forum topic tags in the header's existing search attachment.
final class SkygramSearchAccessoryComponent: Component {
    let theme: PresentationTheme
    let topicTags: AnyComponent<Empty>?
    let currency: Bool
    let weather: Bool
    let russian: Bool

    init(theme: PresentationTheme, topicTags: AnyComponent<Empty>?, currency: Bool, weather: Bool, russian: Bool) {
        self.theme = theme
        self.topicTags = topicTags
        self.currency = currency
        self.weather = weather
        self.russian = russian
    }

    static func ==(lhs: SkygramSearchAccessoryComponent, rhs: SkygramSearchAccessoryComponent) -> Bool {
        return lhs.theme === rhs.theme && lhs.topicTags == rhs.topicTags && lhs.currency == rhs.currency && lhs.weather == rhs.weather && lhs.russian == rhs.russian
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
