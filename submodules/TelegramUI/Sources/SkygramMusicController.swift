import ComponentFlow
import MediaPlaybackHeaderPanelComponent
import Foundation
import UIKit
import AVFoundation
import AsyncDisplayKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import SGSimpleSettings

private func skygramMusicContrast(on color: UIColor) -> UIColor {
    var red: CGFloat = 0.0
    var green: CGFloat = 0.0
    var blue: CGFloat = 0.0
    var alpha: CGFloat = 1.0
    guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
        return .white
    }
    let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
    return luminance > 0.62 ? UIColor(white: 0.08, alpha: 1.0) : .white
}

private struct SkygramMusicIcons {
    let artwork: String
    let favorite: String
    let favoriteFilled: String
    let play: String
    let pause: String
    let wave: String
    let account: String
    let back: String
    let chevron: String
    let download: String
    let playlist: String
    let allPlaylists: String
    let empty: String
    let failure: String
    let shuffle: String
    let repeatMode: String
    let history: String
}

private let skygramMusicMaterialIcons = SkygramMusicIcons(
    artwork: "music.note",
    favorite: "heart",
    favoriteFilled: "heart.fill",
    play: "play.fill",
    pause: "pause.fill",
    wave: "waveform",
    account: "person.crop.circle",
    back: "arrow.left",
    chevron: "chevron.right",
    download: "arrow.down.circle",
    playlist: "music.note.list",
    allPlaylists: "square.grid.2x2",
    empty: "music.note",
    failure: "exclamationmark.triangle",
    shuffle: "shuffle",
    repeatMode: "repeat",
    history: "clock.arrow.circlepath"
)

private let skygramMusicNothingIcons = SkygramMusicIcons(
    artwork: "waveform.path",
    favorite: "heart",
    favoriteFilled: "heart.fill",
    play: "play.fill",
    pause: "pause.fill",
    wave: "waveform.path",
    account: "person.crop.circle",
    back: "arrow.left",
    chevron: "chevron.right",
    download: "arrow.down.circle",
    playlist: "music.note.list",
    allPlaylists: "square.grid.2x2",
    empty: "music.note",
    failure: "exclamationmark.triangle",
    shuffle: "shuffle",
    repeatMode: "repeat",
    history: "clock.arrow.circlepath"
)

private let skygramMusicRoundedIcons = SkygramMusicIcons(
    artwork: "music.note",
    favorite: "heart",
    favoriteFilled: "heart.fill",
    play: "play.fill",
    pause: "pause.fill",
    wave: "waveform",
    account: "person.crop.circle",
    back: "chevron.left",
    chevron: "chevron.right",
    download: "arrow.down.circle.fill",
    playlist: "music.note.list",
    allPlaylists: "square.grid.2x2",
    empty: "music.note",
    failure: "exclamationmark.triangle",
    shuffle: "shuffle",
    repeatMode: "repeat",
    history: "clock.arrow.circlepath"
)

private enum SkygramMusicChrome: Equatable {
    case material
    case nothing
    case rounded
}

private struct SkygramMusicDesign {
    let chrome: SkygramMusicChrome
    let background: UIColor
    let surface: UIColor
    let surfaceLow: UIColor
    let surfaceHigh: UIColor
    let surfaceHighest: UIColor
    let outline: UIColor
    let outlineVariant: UIColor
    let onSurface: UIColor
    let onSurfaceVariant: UIColor
    let primary: UIColor
    let onPrimary: UIColor
    let primaryContainer: UIColor
    let onPrimaryContainer: UIColor
    let secondaryContainer: UIColor
    let onSecondaryContainer: UIColor
    let accent: UIColor
    let cardRadius: CGFloat
    let controlRadius: CGFloat
    let sheetRadius: CGFloat
    let searchRadius: CGFloat
    let artworkRadius: CGFloat
    let borderWidth: CGFloat
    let drawsBorders: Bool
    let usesGradient: Bool
    let usesDots: Bool
    let monospaced: Bool
    let uppercaseSections: Bool
    let uppercaseHeading: Bool
    let titleWeight: UIFont.Weight
    let accountShowsLabel: Bool
    let horizontalInset: CGFloat
    let homeRowHeight: CGFloat
    let trackRowHeight: CGFloat
    let waveRowHeight: CGFloat
    let trackArtworkSize: CGFloat
    let iconButtonSize: CGFloat
    let icons: SkygramMusicIcons

    func font(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        return self.monospaced ? .monospacedSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
    }

    static func make(theme: PresentationTheme) -> SkygramMusicDesign {
        let spec = SkygramStyleSpecs.current(dark: theme.overallDarkAppearance, part: .music)
        switch SkygramDesignPart.music.style.legacyStyle {
        case .material:
            let tokens = SkygramMaterialTokens(spec: spec, dark: theme.overallDarkAppearance)
            return SkygramMusicDesign(
                chrome: .material,
                background: tokens.surface,
                surface: tokens.surface,
                surfaceLow: tokens.surfaceContainerLow,
                surfaceHigh: tokens.surfaceContainerHigh,
                surfaceHighest: tokens.surfaceContainerHighest,
                outline: tokens.outline,
                outlineVariant: tokens.outlineVariant,
                onSurface: tokens.onSurface,
                onSurfaceVariant: tokens.onSurfaceVariant,
                primary: tokens.primary,
                onPrimary: tokens.onPrimary,
                primaryContainer: tokens.primaryContainer,
                onPrimaryContainer: tokens.onPrimaryContainer,
                secondaryContainer: tokens.secondaryContainer,
                onSecondaryContainer: tokens.onSecondaryContainer,
                accent: tokens.primary,
                cardRadius: 12.0,
                controlRadius: 20.0,
                sheetRadius: 28.0,
                searchRadius: 26.0,
                artworkRadius: 8.0,
                borderWidth: 1.0 / UIScreen.main.scale,
                drawsBorders: false,
                usesGradient: false,
                usesDots: false,
                monospaced: false,
                uppercaseSections: false,
                uppercaseHeading: false,
                titleWeight: .medium,
                accountShowsLabel: false,
                horizontalInset: 16.0,
                homeRowHeight: 64.0,
                trackRowHeight: 72.0,
                waveRowHeight: 120.0,
                trackArtworkSize: 52.0,
                iconButtonSize: 40.0,
                icons: skygramMusicMaterialIcons
            )
        case .nothing:
            let accent = SkygramVisualStyle.accent(for: .nothing) == 0 ? UIColor(red: 0.843, green: 0.063, blue: 0.125, alpha: 1.0) : spec.accent
            return SkygramMusicDesign(
                chrome: .nothing,
                background: spec.background,
                surface: spec.surface,
                surfaceLow: spec.surface,
                surfaceHigh: spec.raised,
                surfaceHighest: spec.raised,
                outline: spec.border,
                outlineVariant: spec.border,
                onSurface: spec.foreground,
                onSurfaceVariant: spec.secondary,
                primary: accent,
                onPrimary: skygramMusicContrast(on: accent),
                primaryContainer: spec.raised,
                onPrimaryContainer: spec.foreground,
                secondaryContainer: spec.raised,
                onSecondaryContainer: spec.foreground,
                accent: accent,
                cardRadius: 6.0,
                controlRadius: 6.0,
                sheetRadius: 6.0,
                searchRadius: 6.0,
                artworkRadius: 6.0,
                borderWidth: 1.0 / UIScreen.main.scale,
                drawsBorders: true,
                usesGradient: false,
                usesDots: true,
                monospaced: true,
                uppercaseSections: true,
                uppercaseHeading: true,
                titleWeight: .medium,
                accountShowsLabel: false,
                horizontalInset: 12.0,
                homeRowHeight: 62.0,
                trackRowHeight: 68.0,
                waveRowHeight: 112.0,
                trackArtworkSize: 44.0,
                iconButtonSize: 36.0,
                icons: skygramMusicNothingIcons
            )
        case .iMessage:
            return rounded(theme: theme, spec: spec, cardRadius: 20.0, searchRadius: 16.0, artworkRadius: 12.0, sheetRadius: 20.0, titleWeight: .semibold)
        case .skygram, .classic:
            return rounded(theme: theme, spec: spec, cardRadius: 16.0, searchRadius: 12.0, artworkRadius: 11.0, sheetRadius: 18.0, titleWeight: .semibold)
        }
    }

    private static func rounded(theme: PresentationTheme, spec: SkygramStyleSpec, cardRadius: CGFloat, searchRadius: CGFloat, artworkRadius: CGFloat, sheetRadius: CGFloat, titleWeight: UIFont.Weight) -> SkygramMusicDesign {
        let surface = theme.list.itemBlocksBackgroundColor
        let primary = theme.list.itemAccentColor
        return SkygramMusicDesign(
            chrome: .rounded,
            background: theme.list.plainBackgroundColor,
            surface: surface,
            surfaceLow: surface,
            surfaceHigh: theme.list.itemHighlightedBackgroundColor,
            surfaceHighest: theme.list.itemHighlightedBackgroundColor,
            outline: theme.list.itemBlocksSeparatorColor,
            outlineVariant: theme.list.itemBlocksSeparatorColor,
            onSurface: theme.list.itemPrimaryTextColor,
            onSurfaceVariant: theme.list.itemSecondaryTextColor,
            primary: primary,
            onPrimary: skygramMusicContrast(on: primary),
            primaryContainer: primary.withAlphaComponent(0.16),
            onPrimaryContainer: primary,
            secondaryContainer: primary.withAlphaComponent(0.10),
            onSecondaryContainer: primary,
            accent: primary,
            cardRadius: cardRadius,
            controlRadius: 16.0,
            sheetRadius: sheetRadius,
            searchRadius: searchRadius,
            artworkRadius: artworkRadius,
            borderWidth: 1.0 / UIScreen.main.scale,
            drawsBorders: true,
            usesGradient: true,
            usesDots: false,
            monospaced: spec.monospacedTitles,
            uppercaseSections: true,
            uppercaseHeading: false,
            titleWeight: titleWeight,
            accountShowsLabel: true,
            horizontalInset: 16.0,
            homeRowHeight: 64.0,
            trackRowHeight: 72.0,
            waveRowHeight: 116.0,
            trackArtworkSize: 48.0,
            iconButtonSize: 44.0,
            icons: skygramMusicRoundedIcons
        )
    }
}

private final class SkygramMusicArtworkView: UIView {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 120
        return cache
    }()
    private let imageView = UIImageView()
    private var task: URLSessionDataTask?
    private var artworkKey: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.clipsToBounds = true
        self.imageView.frame = self.bounds
        self.imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.imageView.contentMode = .center
        self.addSubview(self.imageView)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(track: SkygramVMusicTrack, tint: UIColor, background: UIColor, placeholder: String) {
        self.task?.cancel()
        self.task = nil
        self.artworkKey = track.key
        self.backgroundColor = background
        self.imageView.tintColor = tint
        self.imageView.contentMode = .center
        self.imageView.image = UIImage(systemName: placeholder)
        let candidate = track.image ?? ((track.provider ?? "yt") == "yt" && track.streamId != nil ? "https://i.ytimg.com/vi/\(track.videoId)/mqdefault.jpg" : nil)
        guard let candidate, let url = URL(string: candidate), url.scheme == "https", let host = url.host?.lowercased(), host == "i.ytimg.com" || host.hasSuffix(".sndcdn.com") || host.hasSuffix(".scdn.co") else { return }
        if let image = Self.cache.object(forKey: candidate as NSString) {
            self.imageView.contentMode = .scaleAspectFill
            self.imageView.image = image
            return
        }
        let key = track.key
        self.task = URLSession.shared.dataTask(with: url) { [weak self] data, response, _ in
            guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode), let data, data.count <= 2 * 1024 * 1024, let image = UIImage(data: data) else { return }
            Self.cache.setObject(image, forKey: candidate as NSString)
            DispatchQueue.main.async {
                guard let self, self.artworkKey == key else { return }
                self.imageView.contentMode = .scaleAspectFill
                self.imageView.image = image
            }
        }
        self.task?.resume()
    }
}

private final class SkygramMusicTrackCell: UITableViewCell {
    private let card = UIView()
    private let accentBar = UIView()
    private let artwork = SkygramMusicArtworkView()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let downloadIcon = UIImageView()
    private let heart = UIButton(type: .system)
    private var design: SkygramMusicDesign?
    var toggle: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        self.backgroundColor = .clear
        self.selectionStyle = .default
        let selected = UIView()
        selected.backgroundColor = .clear
        self.selectedBackgroundView = selected
        self.card.clipsToBounds = true
        self.contentView.addSubview(self.card)
        self.accentBar.layer.cornerRadius = 1.5
        self.accentBar.isHidden = true
        self.titleLabel.lineBreakMode = .byTruncatingTail
        self.artistLabel.lineBreakMode = .byTruncatingTail
        self.downloadIcon.contentMode = .scaleAspectFit
        self.downloadIcon.isHidden = true
        self.heart.imageView?.contentMode = .scaleAspectFit
        self.heart.addTarget(self, action: #selector(self.heartTapped), for: .touchUpInside)
        for view: UIView in [self.accentBar, self.artwork, self.titleLabel, self.artistLabel, self.downloadIcon, self.heart] {
            self.card.addSubview(view)
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        self.card.alpha = 1.0
        self.toggle = nil
    }
    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        let updates = {
            self.card.alpha = highlighted ? 0.78 : 1.0
        }
        if animated {
            UIView.animate(withDuration: 0.14, animations: updates)
        } else {
            updates()
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let design = self.design
        let inset = design?.horizontalInset ?? 16.0
        let iconSize = design?.iconButtonSize ?? 44.0
        self.card.frame = self.contentView.bounds.insetBy(dx: inset, dy: 4.0)
        let size = self.card.bounds.size
        let artworkSize = min(design?.trackArtworkSize ?? 48.0, max(0.0, size.height - 10.0))
        self.artwork.frame = CGRect(x: 12.0, y: floor((size.height - artworkSize) / 2.0), width: artworkSize, height: artworkSize)
        self.artwork.layer.cornerRadius = design?.artworkRadius ?? 11.0
        self.accentBar.frame = CGRect(x: 5.0, y: floor((size.height - 20.0) / 2.0), width: 3.0, height: 20.0)
        self.heart.frame = CGRect(x: max(0.0, size.width - iconSize - 6.0), y: floor((size.height - iconSize) / 2.0), width: iconSize, height: iconSize)
        self.heart.layer.cornerRadius = design?.chrome == .nothing ? 6.0 : iconSize / 2.0
        self.downloadIcon.frame = CGRect(x: max(0.0, self.heart.frame.minX - 18.0), y: floor((size.height - 14.0) / 2.0), width: 14.0, height: 14.0)
        let left = 12.0 + artworkSize + 12.0
        let right = self.downloadIcon.isHidden ? self.heart.frame.minX - 8.0 : self.downloadIcon.frame.minX - 6.0
        let width = max(0.0, right - left)
        let titleY: CGFloat = size.height > 60.0 ? 11.0 : 10.0
        self.titleLabel.frame = CGRect(x: left, y: titleY, width: width, height: 20.0)
        self.artistLabel.frame = CGRect(x: left, y: titleY + 21.0, width: width, height: 17.0)
    }
    func configure(track: SkygramVMusicTrack, design: SkygramMusicDesign, liked: Bool, canLike: Bool, busy: Bool, cached: Bool, playing: Bool, russian: Bool) {
        self.design = design
        self.card.backgroundColor = design.chrome == .material ? design.surfaceLow : design.surface
        self.card.layer.cornerRadius = design.cardRadius
        self.card.layer.borderWidth = design.drawsBorders ? design.borderWidth : 0.0
        self.card.layer.borderColor = design.outline.withAlphaComponent(0.7).cgColor
        self.titleLabel.font = design.font(size: 16.0, weight: design.titleWeight)
        self.titleLabel.text = track.title
        self.titleLabel.textColor = playing ? design.primary : design.onSurface
        self.artistLabel.font = design.font(size: design.chrome == .material ? 14.0 : 13.0, weight: .regular)
        self.artistLabel.text = track.artist
        self.artistLabel.textColor = design.onSurfaceVariant
        self.artwork.update(track: track, tint: design.primary, background: design.chrome == .material ? design.surfaceHigh : design.surfaceHighest, placeholder: design.icons.artwork)
        self.accentBar.backgroundColor = design.accent
        self.accentBar.isHidden = !playing
        self.downloadIcon.image = UIImage(systemName: design.icons.download)
        self.downloadIcon.tintColor = design.onSurfaceVariant.withAlphaComponent(0.6)
        self.downloadIcon.isHidden = !cached
        let enabled = canLike && !busy
        self.heart.isEnabled = enabled
        self.heart.alpha = enabled ? 1.0 : 0.4
        self.heart.tintColor = liked ? design.primary : design.onSurfaceVariant
        self.heart.backgroundColor = liked ? design.primary.withAlphaComponent(0.12) : .clear
        self.heart.setImage(UIImage(systemName: liked ? design.icons.favoriteFilled : design.icons.favorite), for: .normal)
        self.heart.accessibilityLabel = liked ? (russian ? "Убрать из избранного" : "Remove from favorites") : (russian ? "В избранное" : "Add to favorites")
        self.setNeedsLayout()
    }
    @objc private func heartTapped() {
        self.toggle?()
    }
}

private final class SkygramMusicWaveCell: UITableViewCell {
    private let card = UIView()
    private let gradient = CAGradientLayer()
    private let dots = CAShapeLayer()
    private let plate = UIView()
    private let symbol = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let playChip = UIView()
    private let playIcon = UIImageView()
    private var design: SkygramMusicDesign?
    private var dotColor: UIColor = .clear

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        self.backgroundColor = .clear
        self.selectionStyle = .default
        let selected = UIView()
        selected.backgroundColor = .clear
        self.selectedBackgroundView = selected
        self.card.clipsToBounds = true
        self.gradient.startPoint = CGPoint(x: 0.0, y: 0.0)
        self.gradient.endPoint = CGPoint(x: 1.0, y: 1.0)
        self.card.layer.addSublayer(self.gradient)
        self.card.layer.addSublayer(self.dots)
        self.contentView.addSubview(self.card)
        self.symbol.contentMode = .scaleAspectFit
        self.subtitleLabel.numberOfLines = 2
        self.playIcon.contentMode = .scaleAspectFit
        for view: UIView in [self.plate, self.titleLabel, self.subtitleLabel, self.playChip] {
            self.card.addSubview(view)
        }
        self.plate.addSubview(self.symbol)
        self.playChip.addSubview(self.playIcon)
        self.plate.isUserInteractionEnabled = false
        self.playChip.isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        self.card.transform = .identity
    }
    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        let updates = {
            self.card.transform = highlighted ? CGAffineTransform(scaleX: 0.985, y: 0.985) : .identity
        }
        if animated {
            UIView.animate(withDuration: 0.16, delay: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: updates)
        } else {
            updates()
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let design = self.design
        let inset = design?.horizontalInset ?? 16.0
        self.card.frame = self.contentView.bounds.insetBy(dx: inset, dy: 6.0)
        let size = self.card.bounds.size
        self.gradient.frame = self.card.bounds
        self.dots.frame = self.card.bounds
        let plateSize: CGFloat = design?.chrome == .material ? 48.0 : (design?.chrome == .nothing ? 40.0 : 46.0)
        self.plate.frame = CGRect(x: 14.0, y: floor((size.height - plateSize) / 2.0), width: plateSize, height: plateSize)
        self.plate.layer.cornerRadius = design?.chrome == .nothing ? 6.0 : plateSize / 2.0
        self.symbol.frame = self.plate.bounds.insetBy(dx: 12.0, dy: 12.0)
        let chipSize: CGFloat = design?.chrome == .material ? 48.0 : 40.0
        self.playChip.frame = CGRect(x: max(0.0, size.width - chipSize - 14.0), y: floor((size.height - chipSize) / 2.0), width: chipSize, height: chipSize)
        self.playChip.layer.cornerRadius = design?.chrome == .material ? 16.0 : (design?.chrome == .nothing ? 6.0 : chipSize / 2.0)
        self.playIcon.frame = self.playChip.bounds.insetBy(dx: 12.0, dy: 12.0)
        let left = 14.0 + plateSize + 14.0
        let width = max(0.0, self.playChip.frame.minX - 12.0 - left)
        self.titleLabel.frame = CGRect(x: left, y: 20.0, width: width, height: 24.0)
        self.subtitleLabel.frame = CGRect(x: left, y: 45.0, width: width, height: 36.0)
        if let design, design.usesDots {
            let path = UIBezierPath()
            let step: CGFloat = 9.0
            var y: CGFloat = 8.0
            while y < self.card.bounds.height {
                var x: CGFloat = 8.0
                while x < self.card.bounds.width {
                    path.append(UIBezierPath(ovalIn: CGRect(x: x, y: y, width: 1.6, height: 1.6)))
                    x += step
                }
                y += step
            }
            self.dots.path = path.cgPath
            self.dots.fillColor = self.dotColor.cgColor
        } else {
            self.dots.path = nil
        }
    }
    func configure(design: SkygramMusicDesign, russian: Bool, loading: Bool) {
        self.design = design
        let accent = design.accent
        let contrast = design.onPrimary
        self.card.layer.cornerRadius = design.cardRadius
        self.card.layer.borderWidth = design.drawsBorders ? design.borderWidth : 0.0
        self.card.layer.borderColor = design.outline.withAlphaComponent(0.8).cgColor
        self.gradient.colors = [accent.withAlphaComponent(0.18).cgColor, accent.withAlphaComponent(0.05).cgColor]
        self.gradient.isHidden = !design.usesGradient
        self.dotColor = design.onSurface.withAlphaComponent(0.16)
        if design.usesDots {
            self.card.backgroundColor = design.surface
        } else if design.chrome == .material {
            self.card.backgroundColor = design.primaryContainer
        } else {
            self.card.backgroundColor = design.surface
        }
        if design.chrome == .material {
            self.plate.backgroundColor = design.onPrimaryContainer.withAlphaComponent(0.10)
            self.symbol.tintColor = design.onPrimaryContainer
            self.playChip.backgroundColor = design.primary
            self.playIcon.tintColor = design.onPrimary
        } else if design.chrome == .nothing {
            self.plate.backgroundColor = .clear
            self.plate.layer.borderWidth = design.borderWidth
            self.plate.layer.borderColor = accent.cgColor
            self.symbol.tintColor = accent
            self.playChip.backgroundColor = accent
            self.playIcon.tintColor = contrast
        } else {
            self.plate.backgroundColor = accent
            self.symbol.tintColor = contrast
            self.playChip.backgroundColor = accent
            self.playIcon.tintColor = contrast
        }
        self.symbol.image = UIImage(systemName: design.icons.wave)
        self.playIcon.image = UIImage(systemName: design.icons.play)
        self.titleLabel.font = design.font(size: design.chrome == .material ? 22.0 : 20.0, weight: design.chrome == .material ? .medium : .bold)
        self.titleLabel.textColor = design.chrome == .material ? design.onPrimaryContainer : design.onSurface
        self.titleLabel.text = design.uppercaseSections ? (russian ? "Моя волна" : "My Wave").uppercased() : (russian ? "Моя волна" : "My Wave")
        self.subtitleLabel.font = design.font(size: design.chrome == .material ? 14.0 : 13.0, weight: .regular)
        self.subtitleLabel.textColor = design.chrome == .material ? design.onPrimaryContainer.withAlphaComponent(0.75) : design.onSurfaceVariant
        self.subtitleLabel.text = loading ? (russian ? "Подбираем музыку…" : "Finding music…") : (russian ? "По лайкам и истории" : "Based on likes and history")
        self.accessibilityLabel = "\(self.titleLabel.text ?? ""), \(self.subtitleLabel.text ?? "")"
        self.accessibilityTraits = .button
        self.setNeedsLayout()
    }
}

private final class SkygramMusicRowCell: UITableViewCell {
    private let card = UIView()
    private let plate = UIView()
    private let icon = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let chevron = UIImageView()
    private var design: SkygramMusicDesign?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        self.backgroundColor = .clear
        self.selectionStyle = .default
        let selected = UIView()
        selected.backgroundColor = .clear
        self.selectedBackgroundView = selected
        self.card.clipsToBounds = true
        self.contentView.addSubview(self.card)
        self.icon.contentMode = .scaleAspectFit
        self.titleLabel.lineBreakMode = .byTruncatingTail
        self.subtitleLabel.lineBreakMode = .byTruncatingTail
        self.chevron.contentMode = .scaleAspectFit
        for view: UIView in [self.plate, self.titleLabel, self.subtitleLabel, self.chevron] {
            self.card.addSubview(view)
        }
        self.plate.addSubview(self.icon)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        self.card.alpha = 1.0
    }
    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        let updates = {
            self.card.alpha = highlighted ? 0.78 : 1.0
        }
        if animated {
            UIView.animate(withDuration: 0.14, animations: updates)
        } else {
            updates()
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let design = self.design
        let inset = design?.horizontalInset ?? 16.0
        self.card.frame = self.contentView.bounds.insetBy(dx: inset, dy: 4.0)
        let size = self.card.bounds.size
        let plateSize: CGFloat = 40.0
        self.plate.frame = CGRect(x: 10.0, y: floor((size.height - plateSize) / 2.0), width: plateSize, height: plateSize)
        self.plate.layer.cornerRadius = design?.chrome == .nothing ? 6.0 : 12.0
        self.icon.frame = self.plate.bounds.insetBy(dx: 10.0, dy: 10.0)
        self.chevron.frame = CGRect(x: max(0.0, size.width - 26.0), y: floor((size.height - 12.0) / 2.0), width: 12.0, height: 12.0)
        let left = 10.0 + plateSize + 12.0
        let right = self.chevron.isHidden ? size.width - 14.0 : self.chevron.frame.minX - 10.0
        let width = max(0.0, right - left)
        let hasSubtitle = !self.subtitleLabel.isHidden
        self.titleLabel.frame = CGRect(x: left, y: hasSubtitle ? 10.0 : floor((size.height - 20.0) / 2.0), width: width, height: 20.0)
        self.subtitleLabel.frame = CGRect(x: left, y: 30.0, width: width, height: 16.0)
    }
    func configure(symbol: String, title: String, subtitle: String?, tint: UIColor, titleColor: UIColor, showsChevron: Bool, design: SkygramMusicDesign) {
        self.design = design
        self.card.backgroundColor = design.chrome == .material ? design.surfaceLow : design.surface
        self.card.layer.cornerRadius = design.cardRadius
        self.card.layer.borderWidth = design.drawsBorders ? design.borderWidth : 0.0
        self.card.layer.borderColor = design.outline.withAlphaComponent(0.7).cgColor
        self.plate.layer.borderWidth = 0.0
        if design.chrome == .material {
            self.plate.backgroundColor = design.secondaryContainer
            self.icon.tintColor = design.onSecondaryContainer
        } else if design.chrome == .nothing {
            self.plate.backgroundColor = .clear
            self.plate.layer.borderWidth = design.borderWidth
            self.plate.layer.borderColor = tint.cgColor
            self.icon.tintColor = tint
        } else {
            self.plate.backgroundColor = tint.withAlphaComponent(0.14)
            self.icon.tintColor = tint
        }
        self.icon.image = UIImage(systemName: symbol)
        self.titleLabel.font = design.font(size: 16.0, weight: design.titleWeight)
        self.titleLabel.text = title
        self.titleLabel.textColor = titleColor
        self.subtitleLabel.font = design.font(size: design.chrome == .material ? 14.0 : 12.5, weight: .regular)
        self.subtitleLabel.text = subtitle
        self.subtitleLabel.textColor = design.onSurfaceVariant
        self.subtitleLabel.isHidden = subtitle == nil
        self.chevron.image = UIImage(systemName: design.icons.chevron)
        self.chevron.tintColor = design.onSurfaceVariant.withAlphaComponent(0.45)
        self.chevron.isHidden = !showsChevron
        self.setNeedsLayout()
    }
}

private final class SkygramMusicSectionHeader: UIView {
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.addSubview(self.label)
        self.isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.label.frame = CGRect(x: 20.0, y: 7.0, width: max(0.0, self.bounds.width - 40.0), height: 18.0)
    }
    func update(title: String, design: SkygramMusicDesign) {
        let font = design.font(size: design.chrome == .material ? 12.0 : 11.0, weight: design.chrome == .material ? .medium : .semibold)
        self.backgroundColor = design.background
        self.label.attributedText = NSAttributedString(string: design.uppercaseSections ? title.uppercased() : title, attributes: [
            .font: font,
            .foregroundColor: design.onSurfaceVariant,
            .kern: design.chrome == .material ? 0.3 : 1.0
        ])
    }
}

private final class SkygramMusicEmptyView: UIView {
    private let icon = UIImageView()
    private let messageLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.icon.contentMode = .scaleAspectFit
        self.messageLabel.numberOfLines = 0
        self.messageLabel.textAlignment = .center
        self.spinner.hidesWhenStopped = true
        self.addSubview(self.icon)
        self.addSubview(self.messageLabel)
        self.addSubview(self.spinner)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = self.bounds.width
        let maxWidth = max(0.0, width - 64.0)
        self.messageLabel.frame = CGRect(x: floor((width - maxWidth) / 2.0), y: 0.0, width: maxWidth, height: 0.0)
        let textSize = self.messageLabel.sizeThatFits(CGSize(width: maxWidth, height: 400.0))
        self.messageLabel.frame = CGRect(x: floor((width - maxWidth) / 2.0), y: 0.0, width: maxWidth, height: textSize.height)
        let showsIcon = !self.icon.isHidden
        let iconSize: CGFloat = 44.0
        let headSize: CGFloat = showsIcon ? iconSize : 24.0
        let gap: CGFloat = 12.0
        let total = headSize + gap + textSize.height
        let originY = max(8.0, floor((self.bounds.height - total) / 2.0))
        if showsIcon {
            self.icon.frame = CGRect(x: floor((width - iconSize) / 2.0), y: originY, width: iconSize, height: iconSize)
        } else {
            self.spinner.frame = CGRect(x: floor((width - 20.0) / 2.0), y: originY, width: 20.0, height: 20.0)
        }
        self.messageLabel.frame.origin.y = originY + headSize + gap
    }
    func update(message: String, symbol: String, loading: Bool, design: SkygramMusicDesign) {
        self.messageLabel.font = design.font(size: 15.0, weight: .medium)
        self.messageLabel.textColor = design.onSurfaceVariant
        self.messageLabel.text = message
        self.icon.image = UIImage(systemName: symbol)
        self.icon.tintColor = design.onSurfaceVariant.withAlphaComponent(0.45)
        self.icon.isHidden = loading
        self.spinner.color = design.onSurfaceVariant
        if loading {
            self.spinner.startAnimating()
        } else {
            self.spinner.stopAnimating()
        }
        self.setNeedsLayout()
    }
}

private final class SkygramMusicSegmentedControl: UIView {
    private let titles: [String]
    private let buttons: [UIButton]
    private let dividerViews: [UIView]
    private let selectionView = UIView()
    private var design: SkygramMusicDesign?
    private var selected = 0

    var selectedIndex: Int {
        get { return self.selected }
        set { self.select(newValue, animated: false) }
    }
    var onChange: ((Int) -> Void)?

    init(titles: [String]) {
        self.titles = titles
        self.buttons = titles.map { _ in UIButton(type: .system) }
        self.dividerViews = (0 ..< max(0, titles.count - 1)).map { _ in UIView() }
        super.init(frame: .zero)
        self.selectionView.isUserInteractionEnabled = false
        self.addSubview(self.selectionView)
        for divider in self.dividerViews {
            divider.isUserInteractionEnabled = false
            self.addSubview(divider)
        }
        for (index, button) in self.buttons.enumerated() {
            button.tag = index
            button.addTarget(self, action: #selector(self.tapped(_:)), for: .touchUpInside)
            self.addSubview(button)
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(design: SkygramMusicDesign) {
        self.design = design
        self.backgroundColor = design.chrome == .rounded ? design.surfaceHigh : .clear
        self.layer.borderWidth = design.chrome == .rounded ? 0.0 : design.borderWidth
        self.layer.borderColor = design.outline.withAlphaComponent(0.9).cgColor
        for (index, button) in self.buttons.enumerated() {
            let title = index < self.titles.count ? self.titles[index] : ""
            button.setTitle(design.uppercaseSections ? title.uppercased() : title, for: .normal)
        }
        for divider in self.dividerViews {
            divider.backgroundColor = design.outlineVariant
            divider.isHidden = design.chrome == .rounded
        }
        self.applySelection(animated: false)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let design, !self.buttons.isEmpty else { return }
        let count = CGFloat(self.buttons.count)
        let width = self.bounds.width / count
        for (index, button) in self.buttons.enumerated() {
            button.frame = CGRect(x: width * CGFloat(index), y: 0.0, width: width, height: self.bounds.height)
        }
        for (index, divider) in self.dividerViews.enumerated() {
            divider.frame = CGRect(x: width * CGFloat(index + 1) - 0.5 / UIScreen.main.scale, y: floor((self.bounds.height - 16.0) / 2.0), width: 1.0 / UIScreen.main.scale, height: 16.0)
        }
        self.layer.cornerRadius = design.chrome == .material ? self.bounds.height / 2.0 : design.controlRadius
        self.applySelection(animated: false)
    }

    private func select(_ index: Int, animated: Bool) {
        guard !self.buttons.isEmpty else {
            self.selected = 0
            return
        }
        self.selected = max(0, min(self.buttons.count - 1, index))
        self.applySelection(animated: animated)
    }

    private func applySelection(animated: Bool) {
        guard let design, self.buttons.indices.contains(self.selected) else { return }
        let buttonFrame = self.buttons[self.selected].frame
        let frame: CGRect
        let radius: CGFloat
        switch design.chrome {
        case .material:
            frame = buttonFrame.insetBy(dx: 3.0, dy: 3.0)
            radius = max(0.0, (self.bounds.height - 6.0) / 2.0)
            self.selectionView.backgroundColor = design.secondaryContainer
        case .nothing:
            frame = CGRect(x: buttonFrame.minX + 12.0, y: max(0.0, self.bounds.height - 5.0), width: max(0.0, buttonFrame.width - 24.0), height: 3.0)
            radius = 1.5
            self.selectionView.backgroundColor = design.accent
        case .rounded:
            frame = buttonFrame.insetBy(dx: 3.0, dy: 3.0)
            radius = max(0.0, (self.bounds.height - 6.0) / 2.0)
            self.selectionView.backgroundColor = design.primary.withAlphaComponent(0.16)
        }
        self.selectionView.layer.cornerRadius = radius
        for (index, button) in self.buttons.enumerated() {
            let isSelected = index == self.selected
            let color: UIColor
            switch design.chrome {
            case .material:
                color = isSelected ? design.onSecondaryContainer : design.onSurfaceVariant
            case .nothing:
                color = isSelected ? design.onSurface : design.onSurfaceVariant
            case .rounded:
                color = isSelected ? design.primary : design.onSurfaceVariant
            }
            button.setTitleColor(color, for: .normal)
            let titleSize = design.chrome == .material ? (self.buttons.count > 3 ? 13.0 : 14.0) : 12.0
            button.titleLabel?.font = design.font(size: titleSize, weight: isSelected ? .semibold : .medium)
        }
        if animated {
            UIView.animate(withDuration: 0.2, delay: 0.0, options: [.beginFromCurrentState, .curveEaseOut], animations: {
                self.selectionView.frame = frame
            })
        } else {
            self.selectionView.frame = frame
        }
    }

    @objc private func tapped(_ sender: UIButton) {
        let index = sender.tag
        guard index != self.selected else { return }
        self.select(index, animated: true)
        self.onChange?(index)
    }
}

/// Native V.Music browser; playback opens Skygram's existing full-screen music player.
final class SkygramMusicController: ViewController, UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate {
    private let context: AccountContext
    private let service: SkygramVMusicService
    private let russian: Bool
    private let searchBar = UISearchBar()
    private let heading = UILabel()
    private let accountPill = UIView()
    private let accountIcon = UIImageView()
    private let accountLabel = UILabel()
    private let accountButton = UIButton(type: .system)
    private let sections: SkygramMusicSegmentedControl
    private let searchSources = UISegmentedControl(items: ["YouTube", "SoundCloud"])
    private let table = UITableView(frame: .zero, style: .plain)
    private let emptyView = SkygramMusicEmptyView()
    private var playbackHeader = ComponentView<Empty>()
    private var tracks: [SkygramVMusicTrack] = []
    private var task: URLSessionDataTask?
    private var delayedSearch: DispatchWorkItem?
    private var searchGeneration = 0
    private var styleObserver: NSObjectProtocol?
    private var observer: NSObjectProtocol?
    private var isSearching = false
    private var searchError = false
    private var lastAccountError = false
    private var lastDownloadError = false
    private var selectedPlaylistId: String?
    private var showingAllPlaylists = false
    private var waveLoading = false
    private var layout: ContainerViewLayout?
    private var cachedDesign: SkygramMusicDesign?

    init(context: AccountContext) {
        self.context = context
        self.service = SkygramVMusicService.shared(context: context)
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        self.russian = russian
        self.sections = SkygramMusicSegmentedControl(titles: [russian ? "Главная" : "Home", russian ? "Поиск" : "Search", russian ? "Избранное" : "Favorites", russian ? "История" : "History"])
        super.init(navigationBarPresentationData: nil)
        self.title = russian ? "Музыка" : "Music"
        self.tabBarItem.title = self.title
        let tabSymbol = SkygramDesignPart.tabBar.style == .nothing ? "waveform.path" : "music.note"
        self.tabBarItem.image = UIImage(systemName: tabSymbol)?.withRenderingMode(.alwaysTemplate)
        self.tabBarItem.selectedImage = UIImage(systemName: tabSymbol)?.withRenderingMode(.alwaysTemplate)
        self.statusBar.statusBarStyle = data.theme.rootController.statusBarStyle.style
    }
    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit {
        self.task?.cancel()
        self.delayedSearch?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        if let styleObserver { NotificationCenter.default.removeObserver(styleObserver) }
    }

    private func currentDesign() -> SkygramMusicDesign {
        if let cachedDesign = self.cachedDesign {
            return cachedDesign
        }
        let design = SkygramMusicDesign.make(theme: self.context.sharedContext.currentPresentationData.with { $0 }.theme)
        self.cachedDesign = design
        return design
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        let design = self.currentDesign()
        self.displayNode.backgroundColor = design.background
        self.heading.text = design.uppercaseHeading ? (self.title ?? "").uppercased() : (self.title ?? "")
        self.heading.font = design.font(size: design.chrome == .material ? 28.0 : (design.monospaced ? 26.0 : 32.0), weight: design.chrome == .material ? .medium : .bold)
        self.heading.textColor = design.onSurface
        self.displayNode.view.addSubview(self.heading)
        self.searchBar.placeholder = self.russian ? "Поиск в V.Music" : "Search V.Music"
        self.searchBar.searchBarStyle = .minimal
        self.searchBar.backgroundImage = UIImage()
        self.searchBar.delegate = self
        self.searchBar.searchTextField.attributedPlaceholder = NSAttributedString(string: self.searchBar.placeholder ?? "", attributes: [.foregroundColor: design.onSurfaceVariant])
        self.displayNode.view.addSubview(self.searchBar)
        self.accountPill.backgroundColor = design.chrome == .material ? design.surfaceHigh : design.surface
        self.accountPill.layer.cornerRadius = design.chrome == .material ? 20.0 : design.cardRadius
        self.accountPill.layer.borderWidth = design.drawsBorders ? design.borderWidth : 0.0
        self.accountPill.layer.borderColor = design.outline.withAlphaComponent(0.7).cgColor
        self.accountIcon.contentMode = .scaleAspectFit
        self.accountIcon.tintColor = design.primary
        self.accountLabel.font = design.font(size: 13.0, weight: .semibold)
        self.accountLabel.textColor = design.primary
        self.accountLabel.lineBreakMode = .byTruncatingTail
        self.accountPill.addSubview(self.accountIcon)
        self.accountPill.addSubview(self.accountLabel)
        self.accountButton.addTarget(self, action: #selector(self.accountPressed), for: .touchUpInside)
        self.accountPill.addSubview(self.accountButton)
        self.displayNode.view.addSubview(self.accountPill)
        self.sections.configure(design: design)
        self.sections.onChange = { [weak self] _ in self?.changeSection() }
        self.displayNode.view.addSubview(self.sections)
        self.searchSources.selectedSegmentIndex = 0
        self.searchSources.addTarget(self, action: #selector(self.changeSearchSource), for: .valueChanged)
        self.displayNode.view.addSubview(self.searchSources)
        self.table.backgroundColor = .clear
        self.table.separatorStyle = .none
        self.table.dataSource = self
        self.table.delegate = self
        self.table.keyboardDismissMode = .onDrag
        self.table.delaysContentTouches = false
        self.table.sectionHeaderTopPadding = 0.0
        self.table.contentInset = UIEdgeInsets(top: 0.0, left: 0.0, bottom: 8.0, right: 0.0)
        self.table.register(SkygramMusicTrackCell.self, forCellReuseIdentifier: "track")
        self.table.register(SkygramMusicWaveCell.self, forCellReuseIdentifier: "wave")
        self.table.register(SkygramMusicRowCell.self, forCellReuseIdentifier: "row")
        self.table.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(self.trackLongPressed(_:))))
        self.displayNode.view.addSubview(self.table)
        self.emptyView.isUserInteractionEnabled = false
        self.displayNode.view.addSubview(self.emptyView)
        styleObserver = NotificationCenter.default.addObserver(forName: DesignStyle.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
        self.observer = NotificationCenter.default.addObserver(forName: SkygramVMusicService.didChange, object: self.service, queue: .main, using: { [weak self] _ in self?.refresh() })
        self.displayNodeDidLoad()
        self.refresh()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.layout = layout
        let design = self.currentDesign()
        let width = layout.size.width
        let top = layout.safeInsets.top
        let bottom = max(layout.intrinsicInsets.bottom, layout.inputHeight ?? 0)
        self.heading.frame = CGRect(x: 18.0, y: top + 6.0, width: max(0.0, width - (design.accountShowsLabel ? 184.0 : 84.0)), height: 38.0)
        if design.accountShowsLabel {
            self.accountPill.frame = CGRect(x: max(0.0, width - 146.0), y: top + 12.0, width: 130.0, height: 32.0)
            self.accountPill.layer.cornerRadius = min(design.cardRadius, 16.0)
            self.accountIcon.frame = CGRect(x: 10.0, y: 8.0, width: 16.0, height: 16.0)
            self.accountLabel.isHidden = false
            self.accountLabel.frame = CGRect(x: 30.0, y: 0.0, width: max(0.0, 130.0 - 38.0), height: 32.0)
            self.accountButton.frame = self.accountPill.bounds
        } else {
            let size: CGFloat = design.chrome == .material ? 40.0 : 36.0
            self.accountPill.frame = CGRect(x: max(0.0, width - 16.0 - size), y: top + 8.0, width: size, height: size)
            self.accountPill.layer.cornerRadius = design.chrome == .material ? size / 2.0 : design.cardRadius
            self.accountIcon.frame = CGRect(x: floor((size - 20.0) / 2.0), y: floor((size - 20.0) / 2.0), width: 20.0, height: 20.0)
            self.accountLabel.isHidden = true
            self.accountButton.frame = self.accountPill.bounds
        }
        self.searchBar.frame = CGRect(x: 10.0, y: top + 50.0, width: max(0.0, width - 20.0), height: 52.0)
        let segmentedHeight: CGFloat = design.chrome == .material ? 40.0 : 32.0
        let segmentedY = top + 106.0
        self.sections.frame = CGRect(x: 16.0, y: segmentedY, width: max(0.0, width - 32.0), height: segmentedHeight)
        let showSources = self.sections.selectedIndex == 1 && self.selectedPlaylist == nil
        self.searchSources.isHidden = !showSources
        let sourcesY = segmentedY + segmentedHeight + 6.0
        self.searchSources.frame = CGRect(x: 16.0, y: sourcesY, width: max(0.0, width - 32.0), height: 28.0)
        var contentTop = showSources ? sourcesY + 28.0 + 8.0 : segmentedY + segmentedHeight + 8.0
        if let playback = self.service.panelSource.playback {
            let data = self.context.sharedContext.currentPresentationData.with { $0 }
            let size = self.playbackHeader.update(
                transition: .immediate,
                component: AnyComponent(MediaPlaybackHeaderPanelComponent(
                    context: self.context, theme: data.theme, strings: data.strings,
                    data: playback, controller: { [weak self] in self }
                )),
                environment: {},
                containerSize: CGSize(width: max(0, width - layout.safeInsets.left - layout.safeInsets.right), height: 40)
            )
            if let view = self.playbackHeader.view {
                if view.superview == nil { self.displayNode.view.addSubview(view) }
                view.frame = CGRect(origin: CGPoint(x: layout.safeInsets.left, y: contentTop), size: size)
                contentTop += size.height
            }
        } else if let view = self.playbackHeader.view {
            view.removeFromSuperview()
            self.playbackHeader = ComponentView<Empty>()
        }
        let contentBottom = max(contentTop, layout.size.height - bottom)
        self.table.frame = CGRect(x: 0.0, y: contentTop, width: width, height: max(0.0, contentBottom - contentTop))
        self.emptyView.frame = self.table.frame.insetBy(dx: 16.0, dy: 20.0)
    }

    private let downloadsID = "skygram:downloads"
    private var selectedPlaylist: SkygramVMusicPlaylist? {
        guard let id = self.selectedPlaylistId else { return nil }
        if id == downloadsID {
            return SkygramVMusicPlaylist(id: id, name: russian ? "Скачанные" : "Downloads", tracks: service.downloads)
        }
        return self.service.playlists.first { $0.id == id }
    }

    private var displayed: [SkygramVMusicTrack] = []
    private var searchesLibrary: Bool { selectedPlaylist != nil || sections.selectedIndex >= 2 }

    private func refreshSearchResults(design: SkygramMusicDesign) {
        let hint: String
        let library: [SkygramVMusicTrack]
        if let selectedPlaylist {
            library = selectedPlaylist.tracks
            hint = selectedPlaylist.name
        } else if sections.selectedIndex == 2 {
            library = service.favorites
            hint = russian ? "Избранное" : "Favorites"
        } else if sections.selectedIndex == 3 {
            library = service.history
            hint = russian ? "История" : "History"
        } else {
            library = tracks
            hint = "V.Music"
        }
        let placeholder = (russian ? "Поиск · " : "Search · ") + hint
        searchBar.searchTextField.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: design.onSurfaceVariant])
        displayed = searchesLibrary ? SkygramVMusicTrack.filtered(library, by: searchBar.text ?? "") : library
    }
    private var isHome: Bool { self.sections.selectedIndex == 0 && self.selectedPlaylist == nil }

    private func tracksCountText(_ count: Int) -> String {
        if self.russian {
            let mod10 = count % 10
            let mod100 = count % 100
            let word: String
            if mod10 == 1 && mod100 != 11 {
                word = "трек"
            } else if (2 ... 4).contains(mod10) && !(12 ... 14).contains(mod100) {
                word = "трека"
            } else {
                word = "треков"
            }
            return "\(count) \(word)"
        }
        return count == 1 ? "1 track" : "\(count) tracks"
    }

    private func refresh() {
        guard self.isNodeLoaded else { return }
        if self.selectedPlaylistId != nil && self.selectedPlaylist == nil {
            self.selectedPlaylistId = nil
            self.searchBar.text = nil
        }
        self.cachedDesign = nil
        let design = self.currentDesign()
        self.displayNode.backgroundColor = design.background
        self.accountLabel.font = design.font(size: 13.0, weight: .semibold)
        self.searchBar.tintColor = design.primary
        self.searchBar.searchTextField.backgroundColor = design.chrome == .material ? design.surfaceHigh : design.surface
        self.searchBar.searchTextField.textColor = design.onSurface
        self.searchBar.searchTextField.font = design.font(size: 15.0, weight: .regular)
        self.searchBar.searchTextField.layer.cornerRadius = min(design.searchRadius, 18.0)
        self.searchBar.searchTextField.layer.masksToBounds = true
        self.searchBar.searchTextField.layer.borderWidth = design.drawsBorders ? design.borderWidth : 0.0
        self.searchBar.searchTextField.layer.borderColor = design.outline.withAlphaComponent(0.8).cgColor
        self.searchSources.selectedSegmentTintColor = design.secondaryContainer
        self.searchSources.setTitleTextAttributes([.foregroundColor: design.onSurfaceVariant, .font: design.font(size: 12.0, weight: .medium)], for: .normal)
        self.searchSources.setTitleTextAttributes([.foregroundColor: design.onSecondaryContainer, .font: design.font(size: 12.0, weight: .semibold)], for: .selected)
        refreshSearchResults(design: design)
        self.table.reloadData()
        self.updateEmptyState(design: design)
        self.heading.text = design.uppercaseHeading ? (self.title ?? "").uppercased() : (self.title ?? "")
        self.heading.font = design.font(size: design.chrome == .material ? 28.0 : (design.monospaced ? 26.0 : 32.0), weight: design.chrome == .material ? .medium : .bold)
        self.heading.textColor = design.onSurface
        self.sections.configure(design: design)
        self.accountPill.backgroundColor = design.chrome == .material ? design.surfaceHigh : design.surface
        self.accountPill.layer.borderWidth = design.drawsBorders ? design.borderWidth : 0.0
        self.accountPill.layer.borderColor = design.outline.withAlphaComponent(0.7).cgColor
        self.accountIcon.image = UIImage(systemName: self.service.accountName == nil ? design.icons.account : design.icons.account + ".fill")
        self.accountIcon.tintColor = design.primary
        self.accountLabel.text = self.service.accountName.map { "@\($0)" } ?? (self.russian ? "Войти" : "Sign in")
        self.accountLabel.textColor = design.primary
        self.accountLabel.isHidden = !design.accountShowsLabel
        self.accountPill.alpha = self.service.accountLoading ? 0.5 : 1.0
        self.accountButton.isEnabled = !self.service.accountLoading
        self.accountButton.accessibilityLabel = self.russian ? "Аккаунт V.Music" : "V.Music account"
        if self.service.accountError && !self.lastAccountError && self.service.accountName != nil {
            self.showError(self.russian ? "Не удалось синхронизировать избранное. Попробуйте ещё раз." : "Could not sync favorites. Please try again.")
        }
        self.lastAccountError = self.service.accountError
        if self.service.downloadError && !self.lastDownloadError {
            self.showError(self.russian ? "Не удалось скачать трек или добавить его в сохранённую музыку Telegram." : "Could not download the track or add it to Telegram saved music.")
        }
        self.lastDownloadError = self.service.downloadError
        if let layout = self.layout {
            self.containerLayoutUpdated(layout, transition: .immediate)
        }
    }

    private func updateEmptyState(design: SkygramMusicDesign) {
        let query = self.searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var message: String
        var symbol = design.icons.empty
        var loading = false
        if searchesLibrary && !query.isEmpty {
            message = russian ? "В этом разделе ничего не найдено" : "No results in this section"
            symbol = "magnifyingglass"
        } else if self.selectedPlaylist != nil {
            message = self.russian ? "В этом плейлисте пока нет треков." : "This playlist is empty."
        } else if self.sections.selectedIndex == 2 {
            if self.service.accountLoading {
                message = self.russian ? "Загрузка избранного…" : "Loading favorites…"
                loading = true
                symbol = design.icons.favorite
            } else if self.service.hasSession && self.service.accountName == nil {
                message = self.russian ? "Не удалось загрузить аккаунт V.Music. Нажмите на профиль, чтобы повторить." : "Could not load V.Music account. Tap the profile icon to retry."
                symbol = "person.crop.circle.badge.exclamationmark"
            } else if self.service.accountName != nil {
                message = self.russian ? "Здесь появятся треки из избранного V.Music." : "Your V.Music favorites appear here."
                symbol = design.icons.favorite
            } else {
                message = self.russian ? "Здесь будут понравившиеся треки. Список хранится на этом устройстве." : "Liked tracks appear here and are stored on this device."
                symbol = design.icons.favorite
            }
        } else if self.sections.selectedIndex == 3 {
            message = self.russian ? "Здесь появятся прослушанные треки." : "Tracks you play appear here."
            if service.historyPaused { message = russian ? "Запись истории приостановлена" : "History is paused" }
            symbol = design.icons.history
        } else if self.isSearching {
            message = self.russian ? "Поиск…" : "Searching…"
            loading = true
        } else if self.searchError {
            message = self.russian ? "Не удалось выполнить поиск. Попробуйте ещё раз." : "Search failed. Please try again."
            symbol = design.icons.failure
        } else if query.isEmpty {
            message = self.russian ? "Найдите музыку в V.Music" : "Search for music in V.Music"
            symbol = "magnifyingglass"
        } else {
            message = self.russian ? "Ничего не найдено" : "No results"
            symbol = "magnifyingglass"
        }
        self.emptyView.update(message: message, symbol: symbol, loading: loading, design: design)
        self.emptyView.isHidden = self.isHome || self.selectedPlaylist != nil || !self.displayed.isEmpty
    }

    private func changeSection() {
        delayedSearch?.cancel()
        task?.cancel()
        searchGeneration += 1
        isSearching = false
        searchError = false
        searchBar.text = nil
        tracks = []
        self.selectedPlaylistId = nil
        self.showingAllPlaylists = false
        if self.sections.selectedIndex == 1 {
            self.searchBar.becomeFirstResponder()
        } else {
            self.searchBar.resignFirstResponder()
        }
        self.refresh()
    }
    @objc private func changeSearchSource() {
        let query = self.searchBar.text ?? ""
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.refresh()
            self.searchBar.becomeFirstResponder()
        } else {
            self.searchBar(self.searchBar, textDidChange: query)
        }
    }
    private var sleepTimerTitle: String {
        let title = russian ? "Таймер сна" : "Sleep timer"
        switch service.sleepMode {
        case .off: return title
        case .endOfTrack: return title + (russian ? " · до конца трека" : " · end of track")
        case let .deadline(date):
            let minutes = max(0, Int(ceil(date.timeIntervalSinceNow / 60)))
            return title + " · \(minutes)" + (russian ? " мин" : " min")
        }
    }

    private func showSleepTimer() {
        let alert = UIAlertController(title: sleepTimerTitle, message: russian ? "Остановить V.Music" : "Pause V.Music", preferredStyle: .actionSheet)
        for minutes in SkygramVMusicService.sleepMinutes {
            let title = "\(minutes)" + (russian ? " мин" : " min")
            alert.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                self?.service.setSleepMode(.deadline(Date().addingTimeInterval(Double(minutes * 60))))
            })
        }
        if let track = service.current, track.live != true {
            alert.addAction(UIAlertAction(title: russian ? "После текущего трека" : "After current track", style: .default) { [weak self] _ in
                guard let self, self.service.current?.key == track.key else { return }
                self.service.setSleepMode(.endOfTrack)
            })
        }
        if service.sleepMode != .off {
            alert.addAction(UIAlertAction(title: russian ? "Выключить таймер" : "Turn off timer", style: .destructive) { [weak self] _ in
                self?.service.setSleepMode(.off)
            })
        }
        presentList(alert)
    }

    private func showMusicCache() {
        service.measureCache { [weak self] bytes in
            guard let self, self.isNodeLoaded, self.displayNode.view.window != nil else { return }
            let ru = self.russian
            let used = String(format: "%.1f", Double(bytes) / 1048576.0)
            let title = ru ? "Кэш музыки · \(used) МБ" : "Music cache · \(used) MB"
            let message = ru ? "При превышении лимита удаляются самые старые загрузки, в том числе скачанные вручную. Текущий трек останется." : "Over the limit, the oldest downloads are removed first, including manual downloads. The current track is kept."
            let alert = UIAlertController(title: title, message: message, preferredStyle: .actionSheet)
            for limit in SkygramMusicCachePolicy.limitsMB {
                let name = limit == 0 ? (ru ? "Без лимита" : "Unlimited") : String(limit) + (ru ? " МБ" : " MB")
                alert.addAction(UIAlertAction(title: (self.service.cacheLimitMB == limit ? "✓ " : "") + name, style: .default) { [weak self] _ in
                    self?.service.cacheLimitMB = limit
                })
            }
            if !self.service.downloads.isEmpty {
                alert.addAction(UIAlertAction(title: ru ? "Очистить кэш…" : "Clear cache…", style: .destructive) { [weak self] _ in
                    guard let self else { return }
                    let confirm = UIAlertController(title: ru ? "Удалить все скачанные треки?" : "Remove all downloads?", message: nil, preferredStyle: .actionSheet)
                    confirm.addAction(UIAlertAction(title: ru ? "Удалить" : "Remove", style: .destructive) { [weak self] _ in
                        self?.service.clearCache()
                    })
                    self.presentList(confirm)
                })
            }
            self.presentList(alert)
        }
    }

    @objc private func accountPressed() {
        let title = self.service.accountName.map { "V.Music · @\($0)" } ?? "V.Music"
        let message = self.service.accountError ? (self.russian ? "Не удалось связаться с аккаунтом." : "Could not reach the account.") : nil
        let alert = UIAlertController(title: title, message: message, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: sleepTimerTitle, style: .default) { [weak self] _ in
            self?.showSleepTimer()
        })
        alert.addAction(UIAlertAction(title: russian ? "Статистика прослушивания" : "Listening statistics", style: .default, handler: { [weak self] _ in
            self?.showListeningStatistics()
        }))
        let lyricsTitle = service.lyricsEnabled
            ? (russian ? "Выключить тексты песен" : "Turn off lyrics")
            : (russian ? "Включить тексты песен" : "Turn on lyrics")
        alert.addAction(UIAlertAction(title: lyricsTitle, style: .default, handler: { [weak self] _ in
            guard let self else { return }
            self.service.lyricsEnabled = !self.service.lyricsEnabled
        }))
        let automaticUpload = self.service.automaticTelegramUpload
        let uploadTitle = self.russian
            ? "Автозагрузка лайков в Telegram: \(automaticUpload ? "вкл." : "выкл.")"
            : "Auto-upload likes to Telegram: \(automaticUpload ? "On" : "Off")"
        alert.addAction(UIAlertAction(title: uploadTitle, style: .default, handler: { [weak self] _ in
            guard let self else { return }
            self.service.automaticTelegramUpload = !self.service.automaticTelegramUpload
        }))
        if self.service.hasSession {
            alert.addAction(UIAlertAction(title: self.russian ? "Обновить избранное" : "Refresh favorites", style: .default, handler: { [weak self] _ in self?.service.refreshAccount() }))
            alert.addAction(UIAlertAction(title: self.russian ? "Выйти" : "Sign out", style: .destructive, handler: { [weak self] _ in self?.service.logout() }))
        } else {
            alert.addAction(UIAlertAction(title: self.russian ? "Войти" : "Sign in", style: .default, handler: { [weak self] _ in self?.showLogin() }))
        }
        let historyTitle = service.historyPaused ? (russian ? "Возобновить историю" : "Resume history") : (russian ? "Приостановить историю" : "Pause history")
        alert.addAction(UIAlertAction(title: historyTitle, style: .default) { [weak self] _ in
            self?.service.historyPaused.toggle()
        })
        if !self.service.history.isEmpty {
            alert.addAction(UIAlertAction(title: self.russian ? "Очистить историю" : "Clear history", style: .destructive, handler: { [weak self] _ in self?.service.clearHistory() }))
        }
        alert.addAction(UIAlertAction(title: russian ? "Кэш музыки" : "Music cache", style: .default) { [weak self] _ in
            self?.showMusicCache()
        })
        alert.addAction(UIAlertAction(title: self.russian ? "Отмена" : "Cancel", style: .cancel))
        alert.popoverPresentationController?.sourceView = self.accountPill
        alert.popoverPresentationController?.sourceRect = self.accountPill.bounds
        self.context.sharedContext.mainWindow?.presentNative(alert)
    }
    private func showListeningStatistics() {
        let stats = self.service.listeningStats
        let enabled = self.service.statisticsEnabled
        func duration(_ seconds: Double) -> String {
            let time = Int(seconds)
            if time < 60 { return "\(time) " + (russian ? "с" : "s") }
            let minutes = "\(time / 60 % 60) " + (russian ? "мин" : "min")
            return time < 3600 ? minutes : "\(time / 3600) " + (russian ? "ч " : "h ") + minutes
        }
        var lines = [russian ? "Только на этом устройстве, для текущего аккаунта Telegram." : "On this device only, for the current Telegram account."]
        if stats.total > 0 {
            lines.append((russian ? "\nПрослушано · " : "\nListened · ") + duration(stats.total))
            if !stats.artists.isEmpty {
                lines.append(russian ? "\nИсполнители" : "\nArtists")
                for artist in stats.artists.sorted(by: { $0.value > $1.value }).prefix(5) {
                    lines.append("\(artist.key) · \(duration(artist.value))")
                }
            }
            lines.append(russian ? "\nТреки" : "\nTracks")
            for track in stats.tracks.values.sorted(by: { $0.seconds > $1.seconds }).prefix(5) {
                lines.append("\(track.title) · \(duration(track.seconds))")
            }
        } else {
            lines.append(russian ? "\nЗдесь появятся время прослушивания, топ треков и исполнителей." : "\nListening time, top tracks and artists will appear here.")
        }
        let alert = UIAlertController(title: russian ? "Статистика V.Music" : "V.Music statistics", message: lines.joined(separator: "\n"), preferredStyle: .alert)
        let toggle = enabled ? (russian ? "Приостановить сбор" : "Pause tracking") : (russian ? "Включить сбор" : "Start tracking")
        alert.addAction(UIAlertAction(title: toggle, style: .default, handler: { [weak self] _ in
            self?.service.statisticsEnabled = !enabled
        }))
        if stats.total > 0 {
            alert.addAction(UIAlertAction(title: russian ? "Сбросить…" : "Reset…", style: .destructive, handler: { [weak self] _ in
                guard let self else { return }
                let confirm = UIAlertController(title: self.russian ? "Удалить статистику прослушивания?" : "Delete listening statistics?", message: nil, preferredStyle: .alert)
                confirm.addAction(UIAlertAction(title: self.russian ? "Удалить" : "Delete", style: .destructive, handler: { [weak self] _ in
                    self?.service.clearStatistics()
                }))
                self.presentList(confirm)
            }))
        }
        self.presentList(alert)
    }

    private func showLogin() {
        let alert = UIAlertController(title: self.russian ? "Войти в V.Music" : "Sign in to V.Music", message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = self.russian ? "Имя пользователя или почта" : "Username or email"
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.textContentType = .username
        }
        alert.addTextField { field in
            field.placeholder = self.russian ? "Пароль" : "Password"
            field.isSecureTextEntry = true
            field.textContentType = .password
        }
        alert.addAction(UIAlertAction(title: self.russian ? "Отмена" : "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: self.russian ? "Войти" : "Sign in", style: .default, handler: { [weak self, weak alert] _ in
            guard let self, let fields = alert?.textFields, fields.count == 2 else { return }
            let login = (fields[0].text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !login.isEmpty, let password = fields[1].text, !password.isEmpty else {
                self.showError(self.russian ? "Введите логин и пароль." : "Enter your username and password.")
                return
            }
            self.service.login(username: login, password: password) { [weak self] success in
                guard let self, !success else { return }
                self.showError(self.russian ? "Не удалось войти. Проверьте данные и соединение." : "Sign-in failed. Check your credentials and connection.")
            }
        }))
        self.context.sharedContext.mainWindow?.presentNative(alert)
    }
    private func showError(_ message: String) {
        let alert = UIAlertController(title: "V.Music", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        self.context.sharedContext.mainWindow?.presentNative(alert)
    }
    @objc private func openPlayer() {
        guard self.service.current != nil else { return }
        let controller = AyuMusicPlayerController.vmusic(context: self.context, service: self.service, parentNavigationController: self.navigationController as? NavigationController)
        controller.navigationPresentation = .flatModal
        self.push(controller)
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        self.delayedSearch?.cancel()
        self.task?.cancel()
        self.searchGeneration += 1
        if searchesLibrary {
            refresh()
            return
        }
        let generation = self.searchGeneration
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        self.tracks = []
        self.searchError = false
        self.isSearching = !query.isEmpty
        self.sections.selectedIndex = query.isEmpty ? 0 : 1
        self.selectedPlaylistId = nil
        self.showingAllPlaylists = false
        self.refresh()
        guard !query.isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, generation == self.searchGeneration else { return }
            let source: SkygramMusicSearchSource = self.searchSources.selectedSegmentIndex == 1 ? .soundCloud : .youtube
            self.task = self.service.search(query, source: source) { [weak self] result in
                guard let self, generation == self.searchGeneration else { return }
                self.isSearching = false
                switch result {
                case let .success(items):
                    self.tracks = items
                case .failure:
                    self.searchError = true
                }
                self.refresh()
            }
        }
        self.delayedSearch = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }
    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) { searchBar.resignFirstResponder() }

    func numberOfSections(in tableView: UITableView) -> Int {
        return self.isHome && !self.showingAllPlaylists ? 2 : 1
    }
    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        let design = self.currentDesign()
        if self.selectedPlaylist != nil { return 32.0 }
        if !self.isHome && self.sections.selectedIndex == 3 { return 32.0 }
        return self.isHome && !self.showingAllPlaylists ? (design.chrome == .material ? 36.0 : 32.0) : 0.0
    }
    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let title: String
        if let selectedPlaylist {
            title = selectedPlaylist.name
        } else if self.isHome && !self.showingAllPlaylists {
            title = section == 0 ? (self.russian ? "Для вас" : "For you") : (self.russian ? "Плейлисты" : "Playlists")
        } else if self.sections.selectedIndex == 3 {
            title = self.russian ? "История" : "History"
        } else {
            return nil
        }
        let header = SkygramMusicSectionHeader(frame: CGRect())
        header.update(title: title, design: self.currentDesign())
        return header
    }
    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        let design = self.currentDesign()
        if self.isHome {
            if !self.showingAllPlaylists {
                return indexPath.section == 0 && indexPath.row == 0 ? design.waveRowHeight : design.homeRowHeight
            }
            return indexPath.row == 0 ? 56.0 : design.homeRowHeight
        }
        if self.selectedPlaylist != nil {
            return indexPath.row == 0 ? 56.0 : design.trackRowHeight
        }
        return design.trackRowHeight
    }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if self.isHome {
            if self.showingAllPlaylists { return 1 + self.service.playlists.count }
            return section == 0 ? 3 : max(1, min(4, self.service.playlists.count)) + (self.service.playlists.count > 4 ? 1 : 0)
        }
        return self.selectedPlaylist != nil ? 2 + max(1, self.displayed.count) : self.displayed.count
    }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let design = self.currentDesign()
        if self.isHome && !self.showingAllPlaylists && indexPath.section == 0 {
            if indexPath.row != 0 {
                let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath) as! SkygramMusicRowCell
                let offline = indexPath.row == 1
                let title = offline ? (russian ? "Скачанные" : "Downloads") : (russian ? "Новый плейлист" : "New playlist")
                let detail = service.hasSession ? "V.Music" : (russian ? "На устройстве" : "On device")
                cell.configure(symbol: offline ? "arrow.down.circle.fill" : "plus.circle.fill", title: title, subtitle: offline ? tracksCountText(service.downloads.count) : detail, tint: design.primary, titleColor: design.onSurface, showsChevron: true, design: design)
                return cell
            }
            let cell = tableView.dequeueReusableCell(withIdentifier: "wave", for: indexPath) as! SkygramMusicWaveCell
            cell.configure(design: design, russian: self.russian, loading: self.waveLoading)
            return cell
        }
        if (self.selectedPlaylist != nil || self.showingAllPlaylists) && indexPath.row == 0 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath) as! SkygramMusicRowCell
            cell.configure(symbol: design.icons.back, title: self.russian ? "Назад" : "Back", subtitle: nil, tint: design.primary, titleColor: design.primary, showsChevron: false, design: design)
            return cell
        }
        if let selectedPlaylist, indexPath.row == 1 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath) as! SkygramMusicRowCell
            let offline = selectedPlaylist.id == downloadsID
            let label = offline ? (russian ? "Перемешать" : "Shuffle") : (russian ? "Управление плейлистом" : "Playlist actions")
            cell.configure(symbol: offline ? "shuffle" : "ellipsis.circle", title: label, subtitle: tracksCountText(selectedPlaylist.tracks.count), tint: design.primary, titleColor: design.primary, showsChevron: false, design: design)
            return cell
        }
        if self.selectedPlaylist != nil && self.displayed.isEmpty {
            let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath) as! SkygramMusicRowCell
            if !(searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                cell.configure(symbol: "magnifyingglass", title: russian ? "Ничего не найдено" : "No results", subtitle: nil, tint: design.onSurfaceVariant, titleColor: design.onSurface, showsChevron: false, design: design)
                return cell
            }
            cell.configure(symbol: design.icons.empty, title: self.russian ? "Пока пусто" : "Nothing here yet", subtitle: self.russian ? "В этом плейлисте нет треков" : "This playlist has no tracks", tint: design.onSurfaceVariant, titleColor: design.onSurface, showsChevron: false, design: design)
            return cell
        }
        if self.isHome {
            let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath) as! SkygramMusicRowCell
            if self.service.playlists.isEmpty {
                cell.configure(symbol: design.icons.playlist, title: self.service.hasSession ? (self.russian ? "Плейлистов пока нет" : "No playlists yet") : (self.russian ? "Войдите в V.Music" : "Sign in to V.Music"), subtitle: self.russian ? "Плейлисты из вашего аккаунта" : "Playlists from your account", tint: design.primary, titleColor: design.onSurface, showsChevron: !self.service.hasSession, design: design)
            } else if !self.showingAllPlaylists && indexPath.row == 4 {
                cell.configure(symbol: design.icons.allPlaylists, title: self.russian ? "Все плейлисты" : "All playlists", subtitle: nil, tint: design.primary, titleColor: design.onSurface, showsChevron: true, design: design)
            } else {
                let playlist = self.service.playlists[indexPath.row - (self.showingAllPlaylists ? 1 : 0)]
                cell.configure(symbol: design.icons.playlist, title: playlist.name, subtitle: self.tracksCountText(playlist.tracks.count), tint: design.primary, titleColor: design.onSurface, showsChevron: true, design: design)
            }
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "track", for: indexPath) as! SkygramMusicTrackCell
        let track = self.displayed[indexPath.row - (self.selectedPlaylist != nil ? 2 : 0)]
        let liked = self.service.isFavorite(track)
        let canLike = !self.service.hasSession || self.service.accountName != nil
        cell.configure(track: track, design: design, liked: liked, canLike: canLike, busy: self.service.favoriteBusy, cached: self.service.cachedURL(for: track) != nil, playing: self.service.current?.key == track.key, russian: self.russian)
        cell.accessibilityHint = russian ? "Удерживайте для действий с треком" : "Long press for track actions"
        cell.toggle = { [weak self] in self?.service.toggleFavorite(track) }
        return cell
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if (self.selectedPlaylist != nil || self.showingAllPlaylists) && indexPath.row == 0 {
            searchBar.text = nil
            searchBar.resignFirstResponder()
            if self.selectedPlaylist != nil { self.selectedPlaylistId = nil } else { self.showingAllPlaylists = false }
            self.refresh()
            return
        }
        if self.isHome {
            if !self.showingAllPlaylists && indexPath.section == 0 {
                switch indexPath.row {
                case 0: playWave()
                case 1: selectedPlaylistId = downloadsID; refresh()
                default: namePlaylist(nil, adding: nil)
                }
                return
            }
            if self.service.playlists.isEmpty { if !self.service.hasSession { self.showLogin() }; return }
            if !self.showingAllPlaylists && indexPath.row == 4 { self.showingAllPlaylists = true; self.refresh(); return }
            let index = indexPath.row - (self.showingAllPlaylists ? 1 : 0)
            guard self.service.playlists.indices.contains(index) else { return }
            self.selectedPlaylistId = self.service.playlists[index].id
            self.refresh()
            return
        }
        if let selectedPlaylist, indexPath.row == 1 {
            if selectedPlaylist.id == downloadsID { service.playShuffled(displayed) }
            else { playlistActions(selectedPlaylist) }
            return
        }
        let queue = self.displayed
        let index = indexPath.row - (self.selectedPlaylist != nil ? 2 : 0)
        guard queue.indices.contains(index) else { return }
        self.playTrack(queue[index], queue: queue, index: index)
    }

    private func playTrack(_ track: SkygramVMusicTrack, queue: [SkygramVMusicTrack], index: Int) {
        guard queue.indices.contains(index) else { return }
        guard track.streamId != nil else {
            self.showError(self.russian ? "Для этого трека Spotify воспроизведение пока недоступно." : "Playback for this Spotify track is not available yet.")
            return
        }
        self.searchBar.resignFirstResponder()
        self.service.play(queue, at: index)
        self.openPlayer()
    }

    private func showArtist(_ artist: String) {
        let name = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        self.selectedPlaylistId = nil
        self.showingAllPlaylists = false
        self.sections.selectedIndex = 1
        self.searchBar.text = name
        self.searchBar(self.searchBar, textDidChange: name)
        self.searchBar.resignFirstResponder()
        self.refresh()
    }

    private func presentTrackActions(track: SkygramVMusicTrack, queue: [SkygramVMusicTrack], index: Int, sourceView: UIView, sourceRect: CGRect) {
        let alert = UIAlertController(title: track.title, message: track.artist, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: self.russian ? "Слушать" : "Play", style: .default, handler: { [weak self] _ in
            self?.playTrack(track, queue: queue, index: index)
        }))
        if service.current != nil && track.streamId != nil {
            alert.addAction(UIAlertAction(title: russian ? "Слушать следующим" : "Play next", style: .default) { [weak self] _ in
                self?.service.enqueueNext(track)
            })
            alert.addAction(UIAlertAction(title: russian ? "В конец очереди" : "Add to end of queue", style: .default) { [weak self] _ in
                self?.service.appendToQueue(track)
            })
        }
        if sections.selectedIndex == 3 {
            alert.addAction(UIAlertAction(title: russian ? "Убрать из истории" : "Remove from history", style: .destructive) { [weak self] _ in
                self?.service.removeFromHistory(track)
            })
        }
        alert.addAction(UIAlertAction(title: russian ? "В плейлист…" : "Add to playlist…", style: .default) { [weak self] _ in
            self?.choosePlaylist(track)
        })
        if let selectedPlaylist, selectedPlaylist.id != downloadsID {
            alert.addAction(UIAlertAction(title: russian ? "Убрать из плейлиста" : "Remove from playlist", style: .destructive) { [weak self] _ in
                self?.edit(selectedPlaylist, removing: track)
            })
        }
        let liked = self.service.isFavorite(track)
        alert.addAction(UIAlertAction(title: liked ? (self.russian ? "Убрать из избранного" : "Remove from favorites") : (self.russian ? "В избранное" : "Add to favorites"), style: .default, handler: { [weak self] _ in
            self?.service.toggleFavorite(track)
        }))
        if !track.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            alert.addAction(UIAlertAction(title: self.russian ? "Перейти к исполнителю" : "Go to artist", style: .default, handler: { [weak self] _ in
                self?.showArtist(track.artist)
            }))
        }
        let cached = service.cachedURL(for: track)
        if cached != nil {
            alert.addAction(UIAlertAction(title: russian ? "Удалить загрузку" : "Remove download", style: .destructive) { [weak self] _ in
                self?.service.removeDownload(track)
            })
        } else if track.live != true, track.streamId != nil {
            alert.addAction(UIAlertAction(title: self.russian ? "Скачать в кэш" : "Download to cache", style: .default, handler: { [weak self] _ in
                guard let self else { return }
                self.service.download(track) { [weak self] url in
                    guard let self else { return }
                    if url == nil {
                        self.showError(self.russian ? "Не удалось скачать трек." : "Could not download the track.")
                    } else {
                        self.refresh()
                    }
                }
            }))
        }
        if liked && cached?.pathExtension != "movpkg" {
            alert.addAction(UIAlertAction(title: self.russian ? "Добавить в музыку Telegram" : "Add to Telegram music", style: .default, handler: { [weak self] _ in
                self?.service.downloadAndSaveToTelegram(track)
            }))
        }
        alert.addAction(UIAlertAction(title: self.russian ? "Отмена" : "Cancel", style: .cancel))
        alert.popoverPresentationController?.sourceView = sourceView
        alert.popoverPresentationController?.sourceRect = sourceRect
        self.context.sharedContext.mainWindow?.presentNative(alert)
    }

    @objc private func trackLongPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, !self.isHome, let indexPath = self.table.indexPathForRow(at: gesture.location(in: self.table)) else { return }
        let index = indexPath.row - (self.selectedPlaylist != nil ? 2 : 0)
        guard self.displayed.indices.contains(index) else { return }
        self.presentTrackActions(track: self.displayed[index], queue: self.displayed, index: index, sourceView: self.table, sourceRect: self.table.rectForRow(at: indexPath))
    }

    private func presentList(_ alert: UIAlertController) {
        alert.addAction(UIAlertAction(title: russian ? "Отмена" : "Cancel", style: .cancel))
        alert.popoverPresentationController?.sourceView = table
        alert.popoverPresentationController?.sourceRect = CGRect(x: table.bounds.midX, y: table.bounds.midY, width: 1, height: 1)
        context.sharedContext.mainWindow?.presentNative(alert)
    }

    private func edit(_ playlist: SkygramVMusicPlaylist?, name: String? = nil, adding: SkygramVMusicTrack? = nil,
                      removing: SkygramVMusicTrack? = nil, delete: Bool = false) {
        service.editPlaylist(playlist, name: name, adding: adding, removing: removing, delete: delete) { [weak self] saved in
            guard let self, !saved else { return }
            self.showError(self.russian ? "Не удалось сохранить плейлист. Проверьте название и обновите библиотеку." : "Could not save this playlist. Check its name and refresh your library.")
        }
    }

    private func namePlaylist(_ playlist: SkygramVMusicPlaylist?, adding: SkygramVMusicTrack?) {
        let title = playlist == nil ? (russian ? "Новый плейлист" : "New playlist") : (russian ? "Переименовать" : "Rename")
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addTextField { $0.text = playlist?.name }
        alert.addAction(UIAlertAction(title: russian ? "Сохранить" : "Save", style: .default) { [weak self, weak alert] _ in
            self?.edit(playlist, name: alert?.textFields?.first?.text ?? "", adding: adding)
        })
        presentList(alert)
    }

    private func choosePlaylist(_ track: SkygramVMusicTrack) {
        let alert = UIAlertController(title: track.title, message: nil, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: russian ? "Новый плейлист" : "New playlist", style: .default) { [weak self] _ in
            self?.namePlaylist(nil, adding: track)
        })
        for playlist in service.playlists {
            let action = UIAlertAction(title: playlist.name, style: .default) { [weak self] _ in
                self?.edit(playlist, adding: track)
            }
            action.isEnabled = !playlist.tracks.contains { $0.key == track.key }
            alert.addAction(action)
        }
        presentList(alert)
    }

    private func playlistActions(_ playlist: SkygramVMusicPlaylist) {
        let alert = UIAlertController(title: playlist.name, message: nil, preferredStyle: .actionSheet)
        if !playlist.tracks.isEmpty {
            alert.addAction(UIAlertAction(title: russian ? "Перемешать" : "Shuffle", style: .default) { [weak self] _ in
                self?.service.playShuffled(playlist.tracks)
            })
            alert.addAction(UIAlertAction(title: russian ? "Скачать все" : "Download all", style: .default) { [weak self] _ in
                self?.service.downloadAll(playlist.tracks) { [weak self] saved in
                    guard let self, self.viewIfLoaded?.window != nil else { return }
                    self.showError((self.russian ? "Доступно офлайн " : "Available offline ") + String(saved) + " / " + String(playlist.tracks.count))
                }
            })
        }
        alert.addAction(UIAlertAction(title: russian ? "Переименовать" : "Rename", style: .default) { [weak self] _ in self?.namePlaylist(playlist, adding: nil) })
        alert.addAction(UIAlertAction(title: russian ? "Удалить" : "Delete", style: .destructive) { [weak self] _ in
            guard let self else { return }
            let confirm = UIAlertController(title: self.russian ? "Удалить плейлист?" : "Delete playlist?", message: playlist.name, preferredStyle: .alert)
            confirm.addAction(UIAlertAction(title: self.russian ? "Удалить" : "Delete", style: .destructive) { [weak self] _ in self?.edit(playlist, delete: true) })
            self.presentList(confirm)
        })
        presentList(alert)
    }

    private func playWave() {
        guard !self.waveLoading else { return }
        self.waveLoading = true
        self.refresh()
        let seeds = (Array(service.favorites.prefix(30)) + Array(service.history.prefix(15))).shuffled()
        var artists = Set<String>()
        let unique = seeds.filter { !$0.artist.isEmpty && artists.insert($0.artist.lowercased()).inserted }
        let queries = unique.prefix(3).map { ($0.artist, $0.provider == "sc" ? SkygramMusicSearchSource.soundCloud : .youtube) }
        let requests = queries.isEmpty ? [(russian ? "популярная музыка" : "popular music", SkygramMusicSearchSource.youtube)] : queries
        let recent = Set(service.history.prefix(12).map { $0.key })
        let generation = service.playbackGeneration
        var batches = Array(repeating: [SkygramVMusicTrack](), count: requests.count)
        var pending = requests.count
        for (i, request) in requests.enumerated() {
            service.search(request.0, source: request.1) { [weak self] result in
                guard let self else { return }
                if case let .success(items) = result { batches[i] = items.prefix(15).shuffled() }
                pending -= 1
                guard pending == 0 else { return }
                self.waveLoading = false
                self.refresh()
                guard generation == self.service.playbackGeneration, self.isHome, self.viewIfLoaded?.window != nil else { return }
                var seen = Set<String>()
                var tracks: [SkygramVMusicTrack] = []
                for row in 0 ..< 15 {
                    for batch in batches where batch.indices.contains(row) {
                        let track = batch[row]
                        if track.live != true && !recent.contains(track.key) && seen.insert(track.key).inserted { tracks.append(track) }
                    }
                }
                if tracks.isEmpty { tracks = self.service.downloads.shuffled() }
                guard !tracks.isEmpty else {
                    self.showError(self.russian ? "Не удалось составить подборку." : "Could not load your mix.")
                    return
                }
                self.service.play(tracks, at: 0)
                self.openPlayer()
            }
        }
    }
}
