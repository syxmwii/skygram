import Foundation
import UIKit
import SGSimpleSettings

/// A small stack of cards above the chat list: currency rates and the weather.
final class SkygramSearchWidgetsView: UIView {
    static let preferredHeight: CGFloat = 76.0

    private let scrollView = UIScrollView()
    private let stackView = UIStackView()
    private let currencyCard = SkygramSearchWidgetsView.makeCard()
    private let weatherCard = SkygramSearchWidgetsView.makeCard()
    private var currencyTitle: UILabel { return self.currencyCard.0 }
    private var currencyValue: UILabel { return self.currencyCard.1 }
    private var weatherTitle: UILabel { return self.weatherCard.0 }
    private var weatherValue: UILabel { return self.weatherCard.1 }
    private var loading = false
    private var pendingRequests = 0
    private var lastLoad = Date.distantPast

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.scrollView.showsHorizontalScrollIndicator = false
        self.scrollView.alwaysBounceHorizontal = true
        self.scrollView.contentInset = UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 4.0)
        self.addSubview(self.scrollView)
        self.stackView.axis = .horizontal
        self.stackView.spacing = 8.0
        self.stackView.alignment = .fill
        self.stackView.distribution = .fill
        self.scrollView.addSubview(self.stackView)
        self.stackView.addArrangedSubview(self.currencyCard.2)
        self.stackView.addArrangedSubview(self.weatherCard.2)
        self.currencyTitle.text = "Курсы ЦБ"
        self.currencyValue.text = "—"
        self.weatherTitle.text = "Погода"
        self.weatherValue.text = "—"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func makeCard() -> (UILabel, UILabel, UIView) {
        let container = UIView()
        container.backgroundColor = .secondarySystemBackground
        container.layer.cornerRadius = 14.0
        container.layer.masksToBounds = true
        let title = UILabel()
        title.font = .systemFont(ofSize: 12.0, weight: .medium)
        title.textColor = .secondaryLabel
        let value = UILabel()
        value.font = .systemFont(ofSize: 17.0, weight: .semibold)
        value.textColor = .label
        value.numberOfLines = 2
        container.addSubview(title)
        container.addSubview(value)
        title.translatesAutoresizingMaskIntoConstraints = false
        value.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12.0),
            title.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -12.0),
            title.topAnchor.constraint(equalTo: container.topAnchor, constant: 10.0),
            value.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12.0),
            value.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12.0),
            value.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 4.0),
            value.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -10.0),
            container.widthAnchor.constraint(greaterThanOrEqualToConstant: 150.0)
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

    var isConfiguredHidden: Bool {
        return !SkygramWidgetsSettings.currency && !SkygramWidgetsSettings.weather
    }

    func update() {
        self.currencyCard.2.isHidden = !SkygramWidgetsSettings.currency
        self.weatherCard.2.isHidden = !SkygramWidgetsSettings.weather
        if Date().timeIntervalSince(self.lastLoad) > 900.0 {
            self.load()
        }
    }

    private func load() {
        guard !self.loading else { return }
        let wantsCurrency = SkygramWidgetsSettings.currency
        let wantsWeather = SkygramWidgetsSettings.weather
        guard wantsCurrency || wantsWeather else { return }
        self.loading = true
        self.pendingRequests = (wantsCurrency ? 1 : 0) + (wantsWeather ? 1 : 0)
        self.lastLoad = Date()
        if wantsCurrency { self.loadCurrency() }
        if wantsWeather { self.loadWeather() }
    }

    private func finishLoading() {
        self.pendingRequests = max(0, self.pendingRequests - 1)
        if self.pendingRequests == 0 {
            self.loading = false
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
                self?.finishLoading()
            }
        }.resume()
    }

    private func loadWeather() {
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=55.7558&longitude=37.6173&current=temperature_2m,weather_code&timezone=Europe%2FMoscow") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            var text: String?
            if let data, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let current = object["current"] as? [String: Any], let temperature = current["temperature_2m"] as? Double {
                let code = current["weather_code"] as? Int ?? -1
                let condition: String
                switch code {
                case 0: condition = "ясно"
                case 1, 2: condition = "малооблачно"
                case 3: condition = "облачно"
                case 45, 48: condition = "туман"
                case 51, 53, 55, 56, 57: condition = "морось"
                case 61, 63, 65, 66, 67: condition = "дождь"
                case 71, 73, 75, 77: condition = "снег"
                case 80, 81, 82: condition = "ливень"
                case 85, 86: condition = "снегопад"
                case 95, 96, 99: condition = "гроза"
                default: condition = "—"
                }
                text = String(format: "Москва, %@ · %.0f°", condition, temperature)
            }
            DispatchQueue.main.async {
                if let text { self?.weatherValue.text = text }
                self?.finishLoading()
            }
        }.resume()
    }
}
