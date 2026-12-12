import Foundation
import UIKit
import SGSimpleSettings

final class SkygramMusicMiniPlayer: UIView {
    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
    private let artwork = UIImageView()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let previousButton = UIButton(type: .system)
    private let playButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let openButton = UIButton(type: .custom)

    private weak var service: SkygramVMusicService?
    private var observer: NSObjectProtocol?
    private var artworkTask: URLSessionDataTask?
    private var artworkURL: String?

    private static let artworkCache = NSCache<NSString, UIImage>()

    var onOpen: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.clipsToBounds = true
        self.layer.cornerRadius = 14.0
        self.layer.cornerCurve = .continuous

        self.addSubview(self.blur)
        self.artwork.contentMode = .scaleAspectFill
        self.artwork.clipsToBounds = true
        self.artwork.layer.cornerRadius = 8.0
        self.artwork.backgroundColor = UIColor.secondarySystemFill
        self.addSubview(self.artwork)

        self.titleLabel.font = .systemFont(ofSize: 14.0, weight: .semibold)
        self.titleLabel.textColor = .label
        self.titleLabel.lineBreakMode = .byTruncatingTail
        self.addSubview(self.titleLabel)

        self.artistLabel.font = .systemFont(ofSize: 12.0, weight: .regular)
        self.artistLabel.textColor = .secondaryLabel
        self.artistLabel.lineBreakMode = .byTruncatingTail
        self.addSubview(self.artistLabel)

        for button in [self.previousButton, self.playButton, self.nextButton] {
            button.tintColor = .label
            self.addSubview(button)
        }
        self.previousButton.setImage(UIImage(systemName: "backward.fill"), for: .normal)
        self.playButton.setImage(UIImage(systemName: "play.fill"), for: .normal)
        self.nextButton.setImage(UIImage(systemName: "forward.fill"), for: .normal)
        self.previousButton.addTarget(self, action: #selector(self.previousPressed), for: .touchUpInside)
        self.playButton.addTarget(self, action: #selector(self.playPressed), for: .touchUpInside)
        self.nextButton.addTarget(self, action: #selector(self.nextPressed), for: .touchUpInside)

        self.openButton.addTarget(self, action: #selector(self.openPressed), for: .touchUpInside)
        self.addSubview(self.openButton)
        self.bringSubviewToFront(self.previousButton)
        self.bringSubviewToFront(self.playButton)
        self.bringSubviewToFront(self.nextButton)
        self.isHidden = true
    }

    var onServiceChange: (() -> Void)?

    func bind(to service: SkygramVMusicService) {
        if let observer = self.observer {
            NotificationCenter.default.removeObserver(observer)
        }
        self.service = service
        self.observer = NotificationCenter.default.addObserver(forName: SkygramVMusicService.didChange, object: service, queue: .main, using: { [weak self] _ in
            guard let self else { return }
            // The host decides where the bar may show (not over the Music tab or a pushed chat).
            if let onServiceChange = self.onServiceChange {
                onServiceChange()
            } else {
                self.updateVisibility()
            }
        })
        self.updateVisibility()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let observer = self.observer {
            NotificationCenter.default.removeObserver(observer)
        }
        self.artworkTask?.cancel()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.blur.frame = self.bounds
        let inset: CGFloat = 8.0
        let size = max(0.0, self.bounds.height - inset * 2.0)
        self.artwork.frame = CGRect(x: inset, y: inset, width: size, height: size)
        let controlsWidth: CGFloat = 3.0 * 40.0 + 4.0
        let textX = self.artwork.frame.maxX + 10.0
        let textWidth = max(0.0, self.bounds.width - textX - controlsWidth - 12.0)
        self.titleLabel.frame = CGRect(x: textX, y: inset + 2.0, width: textWidth, height: 18.0)
        self.artistLabel.frame = CGRect(x: textX, y: inset + 21.0, width: textWidth, height: 16.0)
        let controlsX = max(textX, self.bounds.width - controlsWidth - 4.0)
        self.previousButton.frame = CGRect(x: controlsX, y: 0.0, width: 40.0, height: self.bounds.height)
        self.playButton.frame = CGRect(x: controlsX + 42.0, y: 0.0, width: 40.0, height: self.bounds.height)
        self.nextButton.frame = CGRect(x: controlsX + 84.0, y: 0.0, width: 40.0, height: self.bounds.height)
        self.openButton.frame = CGRect(x: 0.0, y: 0.0, width: max(0.0, controlsX), height: self.bounds.height)
    }

    func updateVisibility() {
        guard let service = self.service, let track = service.current, !track.title.isEmpty else {
            self.isHidden = true
            return
        }
        self.isHidden = false
        self.titleLabel.text = track.title
        self.artistLabel.text = track.artist
        self.playButton.setImage(UIImage(systemName: service.isPlaying ? "pause.fill" : "play.fill"), for: .normal)
        self.loadArtwork(track.image)
    }

    private func loadArtwork(_ url: String?) {
        guard self.artworkURL != url else { return }
        self.artworkURL = url
        self.artworkTask?.cancel()
        self.artwork.image = nil
        guard let url, let parsed = URL(string: url) else { return }
        if let cached = Self.artworkCache.object(forKey: url as NSString) {
            self.artwork.image = cached
            return
        }
        let task = URLSession.shared.dataTask(with: parsed, completionHandler: { [weak self] data, _, _ in
            guard let data, let image = UIImage(data: data) else { return }
            Self.artworkCache.setObject(image, forKey: url as NSString)
            DispatchQueue.main.async {
                guard let self, self.artworkURL == url else { return }
                self.artwork.image = image
            }
        })
        self.artworkTask = task
        task.resume()
    }

    @objc private func previousPressed() {
        self.service?.previous()
    }

    @objc private func playPressed() {
        self.service?.toggle()
    }

    @objc private func nextPressed() {
        self.service?.next()
    }

    @objc private func openPressed() {
        self.onOpen?()
    }
}
