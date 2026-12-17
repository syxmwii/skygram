import CounterControllerTitleView
import EmptyStateIndicatorComponent
import ListActionItemComponent
import MultilineTextComponent
import PlainButtonComponent
import ItemListUI
import SearchBarNode
import ChatListUI
import PresentationDataUtils
import ContextUI
import UndoUI
import PromptUI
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

private struct SkygramMusicIcons {
    let artwork: String
    let favorite: String
    let favoriteFilled: String
    let wave: String
    let account: String
    let download: String
    let playlist: String
    let allPlaylists: String
}

private let skygramMusicMaterialIcons = SkygramMusicIcons(
    artwork: "music.note",
    favorite: "heart",
    favoriteFilled: "heart.fill",
    wave: "waveform",
    account: "person.crop.circle",
    download: "arrow.down.circle",
    playlist: "music.note.list",
    allPlaylists: "square.grid.2x2"
)

private let skygramMusicNothingIcons = SkygramMusicIcons(
    artwork: "waveform.path",
    favorite: "heart",
    favoriteFilled: "heart.fill",
    wave: "waveform.path",
    account: "person.crop.circle",
    download: "arrow.down.circle",
    playlist: "music.note.list",
    allPlaylists: "square.grid.2x2"
)

private let skygramMusicRoundedIcons = SkygramMusicIcons(
    artwork: "music.note",
    favorite: "heart",
    favoriteFilled: "heart.fill",
    wave: "waveform",
    account: "person.crop.circle",
    download: "arrow.down.circle.fill",
    playlist: "music.note.list",
    allPlaylists: "square.grid.2x2"
)

private func skygramChosenMusicIcons(_ fallback: SkygramMusicIcons) -> SkygramMusicIcons {
    switch SkygramDetail.iconPack {
    case 1: return skygramMusicMaterialIcons
    case 2: return skygramMusicRoundedIcons
    case 3: return skygramMusicNothingIcons
    case 4:
        guard let pack = SkygramIconPack.installed else { return fallback }
        func map(_ name: String) -> String {
            guard let replacement = pack.symbols[name], UIImage(systemName: replacement) != nil else { return name }
            return replacement
        }
        let base = skygramMusicMaterialIcons
        return SkygramMusicIcons(artwork: map(base.artwork), favorite: map(base.favorite), favoriteFilled: map(base.favoriteFilled), wave: map(base.wave), account: map(base.account), download: map(base.download), playlist: map(base.playlist), allPlaylists: map(base.allPlaylists))
    default: return fallback
    }
}

private enum SkygramMusicChrome: Equatable {
    case material
    case nothing
    case rounded
}

var skygramMusicGlass: Bool {
    return !AyuLegacyUILaunch.isEnabled
}

extension PresentationData {
    var skygramMusicPresentation: PresentationData {
        guard let palette = theme.skygramMusicTheme else { return self }
        return withUpdated(theme: palette)
    }
}

private struct SkygramMusicDesign {
    let chrome: SkygramMusicChrome
    let background: UIColor
    let surface: UIColor
    let surfaceLow: UIColor
    let surfaceHigh: UIColor
    let surfaceHighest: UIColor
    let outline: UIColor
    let onSurface: UIColor
    let onSurfaceVariant: UIColor
    let primary: UIColor
    let cardRadius: CGFloat
    let artworkRadius: CGFloat
    let borderWidth: CGFloat
    let drawsBorders: Bool
    let monospaced: Bool
    let titleWeight: UIFont.Weight
    let horizontalInset: CGFloat
    let trackRowHeight: CGFloat
    let trackArtworkSize: CGFloat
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
                onSurface: tokens.onSurface,
                onSurfaceVariant: tokens.onSurfaceVariant,
                primary: tokens.primary,
                cardRadius: 22.0,
                artworkRadius: 15.0,
                borderWidth: 1.0 / UIScreen.main.scale,
                drawsBorders: false,
                monospaced: false,
                titleWeight: .medium,
                horizontalInset: 16.0,
                trackRowHeight: 72.0,
                trackArtworkSize: 52.0,
                icons: skygramChosenMusicIcons(skygramMusicMaterialIcons)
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
                onSurface: spec.foreground,
                onSurfaceVariant: spec.secondary,
                primary: accent,
                cardRadius: 6.0,
                artworkRadius: 6.0,
                borderWidth: 1.0 / UIScreen.main.scale,
                drawsBorders: true,
                monospaced: true,
                titleWeight: .medium,
                horizontalInset: 12.0,
                trackRowHeight: 68.0,
                trackArtworkSize: 44.0,
                icons: skygramChosenMusicIcons(skygramMusicNothingIcons)
            )
        case .iMessage:
            return rounded(theme: theme, spec: spec, cardRadius: 20.0, artworkRadius: 12.0, titleWeight: .semibold)
        case .skygram, .classic:
            return rounded(theme: theme, spec: spec, cardRadius: 16.0, artworkRadius: 11.0, titleWeight: .semibold)
        }
    }

    private static func rounded(theme: PresentationTheme, spec: SkygramStyleSpec, cardRadius: CGFloat, artworkRadius: CGFloat, titleWeight: UIFont.Weight) -> SkygramMusicDesign {
        let surface = theme.list.itemBlocksBackgroundColor
        let primary = theme.list.itemAccentColor
        return SkygramMusicDesign(
            chrome: .rounded,
            background: theme.list.blocksBackgroundColor,
            surface: surface,
            surfaceLow: surface,
            surfaceHigh: theme.list.itemHighlightedBackgroundColor,
            surfaceHighest: theme.list.itemHighlightedBackgroundColor,
            outline: theme.list.itemBlocksSeparatorColor,
            onSurface: theme.list.itemPrimaryTextColor,
            onSurfaceVariant: theme.list.itemSecondaryTextColor,
            primary: primary,
            cardRadius: cardRadius,
            artworkRadius: artworkRadius,
            borderWidth: 1.0 / UIScreen.main.scale,
            drawsBorders: false,
            monospaced: spec.monospacedTitles,
            titleWeight: titleWeight,
            horizontalInset: 16.0,
            trackRowHeight: 72.0,
            trackArtworkSize: 48.0,
            icons: skygramChosenMusicIcons(skygramMusicRoundedIcons)
        )
    }
}

extension SkygramVMusicTrack {
    var skygramCoverURL: URL? {
        let candidate = self.image ?? ((self.provider ?? "yt") == "yt" && self.streamId != nil ? "https://i.ytimg.com/vi/\(self.videoId)/mqdefault.jpg" : nil)
        guard let candidate, let url = URL(string: candidate), url.scheme == "https", let host = url.host?.lowercased(), host == "i.ytimg.com" || host.hasSuffix(".sndcdn.com") || host.hasSuffix(".scdn.co") else { return nil }
        return url
    }
}

private enum MusicDownloadBadge: Equatable {
    case hidden, saving, saved

    init(enabled: Bool, downloading: Bool, cached: Bool) {
        if !enabled { self = .hidden }
        else if cached { self = .saved }
        else { self = downloading ? .saving : .hidden }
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
    private var badgeTrack: String?
    private var badgeState = MusicDownloadBadge.hidden
    private var badge: UIView?
    private var spinner: UIActivityIndicatorView?
    private var check: UIImageView?

    func updateBadge(_ state: MusicDownloadBadge, key: String, side: CGFloat, reduced: Bool) {
        let animate = badgeTrack == key && badgeState == .saving && state == .saved && !reduced
        if badgeTrack != key || badgeState != state { check?.layer.removeAllAnimations() }
        badgeTrack = key
        badgeState = state
        guard state != .hidden else {
            spinner?.stopAnimating()
            badge?.isHidden = true
            return
        }
        if badge == nil {
            let surface = UIView()
            surface.backgroundColor = UIColor.black.withAlphaComponent(0.76)
            surface.layer.cornerRadius = 11
            surface.isUserInteractionEnabled = false
            let progress = UIActivityIndicatorView(style: .medium)
            progress.color = .white
            progress.center = CGPoint(x: 11, y: 11)
            surface.addSubview(progress)
            let mark = UIImageView(image: UIImage(systemName: "checkmark"))
            mark.tintColor = .white
            mark.contentMode = .scaleAspectFit
            mark.frame = CGRect(x: 4, y: 4, width: 14, height: 14)
            surface.addSubview(mark)
            addSubview(surface)
            badge = surface
            spinner = progress
            check = mark
        }
        badge?.frame = CGRect(x: side - 23, y: side - 23, width: 22, height: 22)
        badge?.isHidden = false
        check?.isHidden = state != .saved
        if state == .saving {
            spinner?.startAnimating()
        } else {
            spinner?.stopAnimating()
            if animate {
                check?.layer.animateScale(from: 0.45, to: 1.0, duration: 0.22, timingFunction: kCAMediaTimingFunctionSpring)
            }
        }
    }

    deinit { task?.cancel() }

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
        self.backgroundColor = background
        self.imageView.tintColor = tint
        let candidate = track.skygramCoverURL?.absoluteString
        if let candidate, artworkKey == candidate, task != nil || imageView.contentMode == .scaleAspectFill { return }
        task?.cancel()
        task = nil
        artworkKey = candidate
        self.imageView.contentMode = .center
        self.imageView.image = skygramMenuSymbol(placeholder)
        guard let candidate, let url = URL(string: candidate) else { return }
        if let image = Self.cache.object(forKey: candidate as NSString) {
            self.imageView.contentMode = .scaleAspectFill
            self.imageView.image = image
            return
        }
        self.task = URLSession.shared.dataTask(with: url) { [weak self] data, response, _ in
            guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode), let data, data.count <= 2 * 1024 * 1024, let image = UIImage(data: data) else {
                DispatchQueue.main.async {
                    if self?.artworkKey == candidate { self?.task = nil }
                }
                return
            }
            Self.cache.setObject(image, forKey: candidate as NSString)
            DispatchQueue.main.async {
                guard let self, self.artworkKey == candidate else { return }
                self.task = nil
                self.imageView.contentMode = .scaleAspectFill
                self.imageView.image = image
            }
        }
        self.task?.resume()
    }
}

private struct MusicArtworkComponent: Component {
    let track: SkygramVMusicTrack
    let tint: UIColor
    let background: UIColor
    let placeholder: String
    let radius: CGFloat
    let side: CGFloat
    let badge: MusicDownloadBadge
    let reduced: Bool

    func makeView() -> SkygramMusicArtworkView {
        SkygramMusicArtworkView(frame: .zero)
    }

    func update(view: SkygramMusicArtworkView, availableSize: CGSize, state: EmptyComponentState, environment: Environment<Empty>, transition: ComponentTransition) -> CGSize {
        view.layer.cornerRadius = radius
        view.updateBadge(badge, key: track.key, side: side, reduced: reduced)
        view.update(track: track, tint: tint, background: background, placeholder: placeholder)
        return CGSize(width: side, height: side)
    }
}

private final class SkygramMusicTrackView: UIView {
    private let content = ComponentView<Empty>()
    private let moreTag = NSObject()
    private weak var moreView: UIView?
    var more: ((UIView) -> Void)?
    private lazy var moreAction: () -> Void = { [weak self] in
        guard let self, let anchor = self.moreView else { return }
        self.more?(anchor)
    }
    private let favoriteTag = NSObject()
    private let playbackArea = AccessibilityAreaNode()
    private weak var favoriteView: UIView?
    private var design: SkygramMusicDesign?
    private var restingColor: UIColor = .clear
    var toggle: (() -> Void)?
    var play: (() -> Void)?

    private lazy var favoriteAction: () -> Void = { [weak self] in self?.toggle?() }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        playbackArea.accessibilityTraits = .button
        playbackArea.activate = { [weak self] in
            guard let play = self?.play else { return false }
            play()
            return true
        }
        addSubview(playbackArea.view)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // ListView owns taps and long presses. Accessory buttons handle their own touches.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard bounds.contains(point) else { return nil }
        if let moreView, hitsMore(point) {
            return moreView.hitTest(moreView.convert(point, from: self), with: event)
        }
        guard let favoriteView, hitsFavorite(point) else { return nil }
        return favoriteView.hitTest(favoriteView.convert(point, from: self), with: event)
    }

    func hitsMore(_ point: CGPoint) -> Bool {
        guard let moreView else { return false }
        return moreView.bounds.contains(moreView.convert(point, from: self))
    }

    func hitsFavorite(_ point: CGPoint) -> Bool {
        guard let favoriteView else { return false }
        return favoriteView.bounds.contains(favoriteView.convert(point, from: self))
    }

    func setHighlighted(_ highlighted: Bool, animated: Bool) {
        guard let design else { return }
        let color = highlighted ? design.surfaceHigh : restingColor
        let transition: ContainedViewLayoutTransition = animated ? .animated(duration: 0.2, curve: .easeInOut) : .immediate
        transition.updateBackgroundColor(layer: layer, color: color)
    }

    func configure(track: SkygramVMusicTrack, theme: PresentationTheme, design: SkygramMusicDesign, liked: Bool, canLike: Bool, busy: Bool, cached: Bool, downloading: Bool, reduced: Bool, playing: Bool, russian: Bool, size: String?) {
        self.design = design
        restingColor = playing ? design.primary.withAlphaComponent(0.13) : design.surfaceLow
        backgroundColor = restingColor
        layer.cornerRadius = design.cardRadius
        layer.cornerCurve = .continuous
        layer.borderWidth = design.drawsBorders ? design.borderWidth : 0
        layer.borderColor = design.outline.cgColor

        let artist = size.map { $0 + " · " + track.artist } ?? track.artist
        func line(_ id: String, _ value: String, _ font: UIFont, _ color: UIColor) -> AnyComponentWithIdentity<Empty> {
            let text = NSAttributedString(string: value, font: font, textColor: color)
            return AnyComponentWithIdentity(id: id, component: AnyComponent(MultilineTextComponent(text: .plain(text), maximumNumberOfLines: 1)))
        }
        let title = VStack<Empty>([
            line("title", track.title, design.font(size: 16, weight: design.titleWeight), playing ? design.primary : design.onSurface),
            line("artist", artist, design.font(size: design.chrome == .material ? 14 : 13, weight: .regular), design.onSurfaceVariant)
        ], alignment: .left, spacing: 2)
        let badge = MusicDownloadBadge(enabled: true, downloading: downloading, cached: cached)
        let artwork = MusicArtworkComponent(track: track, tint: design.primary, background: design.chrome == .material ? design.surfaceHigh : design.surfaceHighest, placeholder: design.icons.artwork, radius: design.artworkRadius, side: min(46, design.trackArtworkSize), badge: badge, reduced: reduced)
        let enabled = canLike && !busy
        let label = liked ? (russian ? "Убрать из избранного" : "Remove from favorites") : (russian ? "В избранное" : "Add to favorites")
        let heartColor = (liked ? design.primary : design.onSurfaceVariant).withAlphaComponent(enabled ? 1 : 0.4)
        let heart = Image(image: skygramMenuSymbol(liked ? design.icons.favoriteFilled : design.icons.favorite), tintColor: heartColor, size: CGSize(width: 22, height: 22), contentMode: .scaleAspectFit)
        // The list can reuse this view for a different track even when the icon is identical.
        let favorite = PlainButtonComponent(
            content: AnyComponent(heart), minSize: CGSize(width: 44, height: 44),
            action: favoriteAction, isEnabled: enabled,
            tag: favoriteTag, accessibility: ComponentAccessibility(label: label)
        )
        var trailing: [AnyComponentWithIdentity<Empty>] = []
        trailing.append(AnyComponentWithIdentity(id: "favorite", component: AnyComponent(favorite)))
        do {
            let dots = Image(image: UIImage(systemName: "ellipsis"), tintColor: design.onSurfaceVariant, size: CGSize(width: 20, height: 20), contentMode: .scaleAspectFit)
            let button = PlainButtonComponent(
                content: AnyComponent(dots), minSize: CGSize(width: 44, height: 44),
                action: moreAction, isEnabled: true, animateScale: !reduced, animateContents: !reduced, tag: moreTag,
                accessibility: ComponentAccessibility(label: russian ? "Действия с треком" : "Track actions")
            )
            trailing.append(AnyComponentWithIdentity(id: "more", component: AnyComponent(button)))
        }
        let accessory = ListActionItemComponent.CustomAccessory(
            component: AnyComponentWithIdentity(id: "actions", component: AnyComponent(HStack<Empty>(trailing, spacing: 2))),
            insets: UIEdgeInsets(top: 0, left: 6, bottom: 0, right: 6), isInteractive: true
        )
        let item = ListActionItemComponent(
            theme: theme, style: skygramMusicGlass ? .glass : .legacy, title: AnyComponent(title), verticalAlignment: .middle,
            contentInsets: UIEdgeInsets(top: 10, left: 0, bottom: 10, right: 0),
            leftIcon: .custom(AnyComponentWithIdentity(id: "artwork", component: AnyComponent(artwork)), false),
            accessory: .custom(accessory), action: { [weak self] _ in self?.play?() }, highlighting: .disabled
        )
        let measured = content.update(transition: .immediate, component: AnyComponent(item), environment: {}, containerSize: CGSize(width: max(144, bounds.width), height: bounds.height))
        if let componentView = content.view {
            if componentView.superview == nil { insertSubview(componentView, belowSubview: playbackArea.view) }
            componentView.frame = CGRect(x: 0, y: floor((bounds.height - measured.height) / 2), width: measured.width, height: measured.height)
        }
        favoriteView = content.findTaggedView(tag: favoriteTag)
        playbackArea.accessibilityLabel = track.title + ", " + artist
        playbackArea.accessibilityTraits = playing ? [.button, .selected] : .button
        moreView = content.findTaggedView(tag: moreTag)
        switch badge {
        case .hidden: playbackArea.accessibilityValue = nil
        case .saving: playbackArea.accessibilityValue = russian ? "Скачивается" : "Downloading"
        case .saved: playbackArea.accessibilityValue = russian ? "Скачано" : "Downloaded"
        }
        playbackArea.frame = CGRect(x: 0, y: 0, width: max(0, bounds.width - 96), height: bounds.height)
        var controls: [UIView] = [playbackArea.view]
        if let favoriteView { controls.append(favoriteView) }
        if let moreView { controls.append(moreView) }
        accessibilityElements = controls
    }
}

private func musicReusablePrefix(previous: [ObjectIdentifier], next: [ObjectIdentifier], reset: Bool) -> Int {
    if reset { return 0 }
    for i in 0 ..< min(previous.count, next.count) where previous[i] != next[i] { return i }
    return min(previous.count, next.count)
}

private final class MusicTrackItem: ListViewItem {
    var neighborDescriptor: AnyEquatable { AnyEquatable.noNeighborInfluence }
    let selectable = true
    let approximateHeight: CGFloat
    let configure: (SkygramMusicTrackView) -> Void
    let inset: CGFloat
    let play: () -> Void
    let more: (UIView) -> Void

    init(height: CGFloat, inset: CGFloat, configure: @escaping (SkygramMusicTrackView) -> Void, play: @escaping () -> Void, more: @escaping (UIView) -> Void) {
        self.approximateHeight = height
        self.inset = inset
        self.configure = configure
        self.play = play
        self.more = more
    }

    func selected(listView: ListView) {
        listView.clearHighlightAnimated(true)
        play()
    }

    private func layout(_ params: ListViewItemLayoutParams) -> ListViewItemNodeLayout {
        ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: approximateHeight), insets: .zero)
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        let node = MusicTrackNode(layerBacked: false)
        node.contentSize = layout(params).contentSize
        node.insets = .zero
        Queue.mainQueue().async {
            completion(node, { (nil, { _ in node.apply(self, params: params) }) })
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        let layout = self.layout(params)
        Queue.mainQueue().async {
            let trackNode = node() as! MusicTrackNode
            completion(layout, { _ in trackNode.apply(self, params: params) })
        }
    }
}

private final class MusicTrackNode: ListViewItemNode {
    private lazy var row = SkygramMusicTrackView(frame: .zero)
    private var more: ((UIView) -> Void)?

    func apply(_ item: MusicTrackItem, params: ListViewItemLayoutParams) {
        if row.superview == nil { view.addSubview(row) }
        let vertical: CGFloat = item.inset == 0 ? 0 : 4
        row.frame = CGRect(x: params.leftInset + item.inset, y: vertical, width: max(0, params.width - params.leftInset - params.rightInset - 2 * item.inset), height: item.approximateHeight - 2 * vertical)
        row.play = item.play
        row.more = item.more
        item.configure(row)
        more = item.more
    }

    override func visibleForSelection(at point: CGPoint) -> Bool {
        !row.hitsFavorite(row.convert(point, from: view)) && !row.hitsMore(row.convert(point, from: view))
    }

    override var canBeLongTapped: Bool { true }
    override func longTapped() { more?(row) }
    override func setHighlighted(_ highlighted: Bool, at point: CGPoint, animated: Bool) {
        row.setHighlighted(highlighted, animated: animated)
    }
}

private final class MusicMenu {
    struct Choice {
        let title: String
        let color: ActionSheetButtonColor
        let symbol: String?
        let action: () -> Void
    }
    let heading: String
    var choices: [Choice] = []

    init(title: String, message: String?) {
        heading = [title, message].compactMap { $0 }.joined(separator: "\n")
    }

    func add(_ title: String, color: ActionSheetButtonColor = .accent, symbol: String? = nil, action: @escaping () -> Void) {
        choices.append(Choice(title: title, color: color, symbol: symbol, action: action))
    }
}

private final class MusicTrackSource: ContextReferenceContentSource {
    private let view: UIView
    init(_ view: UIView) { self.view = view }

    func transitionInfo() -> ContextControllerReferenceViewInfo? {
        guard view.window != nil else { return nil }
        return ContextControllerReferenceViewInfo(referenceView: view, contentAreaInScreenSpace: mainWindowScreenBounds)
    }
}

final class SkygramMusicController: ViewController {
    private let context: AccountContext
    private let service: SkygramVMusicService
    private let russian: Bool
    private let searchBar: SearchBarNode
    private var settingQuery = false
    private var lastOnlineQuery = ""

    private func setQuery(_ value: String) {
        settingQuery = true
        searchBar.text = value
        settingQuery = false
    }
    private let musicTitleView: CounterControllerTitleView?
    private weak var musicSettingsScreen: ViewController?
    private let sections: SkygramSectionTabs
    private let searchSources: SkygramSectionTabs
    private let list = ListViewImpl()
    private var listTypes: [ObjectIdentifier] = []
    private var listLocation: String?
    private var listInsets: UIEdgeInsets?
    private let detail: Bool
    private let emptyState = ComponentView<Empty>()
    private var playbackHeader = ComponentView<Empty>()
    private var tracks: [SkygramVMusicTrack] = []
    private var task: URLSessionDataTask?
    private var delayedSearch: DispatchWorkItem?
    private var searchGeneration = 0
    private var presentationUpdates: Disposable?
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

    init(context: AccountContext, detailTitle: String? = nil) {
        self.detail = detailTitle != nil
        self.context = context
        self.service = SkygramVMusicService.shared(context: context)
        let data = context.sharedContext.currentPresentationData.with { $0.skygramMusicPresentation }
        let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        self.russian = russian
        let titles = [russian ? "Главная" : "Home", russian ? "Поиск" : "Search", russian ? "Избранное" : "Favorites", russian ? "История" : "History"]
        self.sections = SkygramSectionTabs(titles: titles, symbols: ["house", "magnifyingglass", "heart", "clock.arrow.circlepath"], theme: data.theme, glass: skygramMusicGlass)
        self.searchSources = SkygramSectionTabs(titles: ["YouTube", "SoundCloud"], symbols: ["play.rectangle", "waveform"], theme: data.theme, glass: skygramMusicGlass)
        self.searchBar = SearchBarNode(theme: SearchBarNodeTheme(theme: data.theme, hasBackground: false, hasSeparator: false), presentationTheme: data.theme, strings: data.strings, fieldStyle: skygramMusicGlass ? .glass : .modern)
        self.musicTitleView = detailTitle == nil ? CounterControllerTitleView(theme: data.theme) : nil
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: data))
        self.title = detailTitle ?? (russian ? "Музыка" : "Music")
        if let musicTitleView {
            navigationItem.titleView = musicTitleView
            let settings = UIBarButtonItem(image: skygramMenuSymbol("gearshape"), style: .plain, target: self, action: #selector(openSettings))
            settings.accessibilityLabel = russian ? "Настройки музыки" : "Music settings"
            navigationItem.rightBarButtonItem = settings
            updateMusicTitle(theme: data.theme)
        }
        self.tabBarItem.title = self.title
        let tabSymbol = SkygramDesignPart.tabBar.style == .nothing ? "waveform.path" : "music.note"
        self.tabBarItem.image = skygramMenuSymbol(tabSymbol)?.withRenderingMode(.alwaysTemplate)
        self.tabBarItem.selectedImage = skygramMenuSymbol(tabSymbol)?.withRenderingMode(.alwaysTemplate)
        self.statusBar.statusBarStyle = data.theme.rootController.statusBarStyle.style
    }
    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit {
        self.task?.cancel()
        self.collectionTask?.cancel()
        self.delayedSearch?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        presentationUpdates?.dispose()
        if let styleObserver { NotificationCenter.default.removeObserver(styleObserver) }
    }

    private func currentDesign() -> SkygramMusicDesign {
        if let cachedDesign = self.cachedDesign {
            return cachedDesign
        }
        let design = SkygramMusicDesign.make(theme: self.context.sharedContext.currentPresentationData.with { $0.skygramMusicPresentation.theme })
        self.cachedDesign = design
        return design
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        let design = self.currentDesign()
        self.displayNode.backgroundColor = design.background
        searchBar.hasCancelButton = false
        searchBar.textUpdated = { [weak self] text, _ in
            guard let self, !self.settingQuery else { return }
            self.updateQuery(text)
        }
        searchBar.cancel = { [weak self] in
            guard let self else { return }
            self.searchBar.deactivate(clear: false)
            self.setQuery("")
            if self.searchesLibrary {
                self.refresh()
            } else {
                self.lastOnlineQuery = ""
                self.sections.selectedIndex = 0
                self.changeSection()
            }
        }
        displayNode.addSubnode(searchBar)
        sections.selectedIndexChanged = { [weak self] _ in self?.changeSection() }
        displayNode.view.addSubview(sections)
        searchSources.selectedIndexChanged = { [weak self] _ in self?.changeSearchSource() }
        displayNode.view.addSubview(searchSources)
        sections.isHidden = detail
        searchBar.isHidden = showingAllPlaylists
        list.beganInteractiveDragging = { [weak self] _ in self?.searchBar.deactivate(clear: false) }
        displayNode.addSubnode(list)
        presentationUpdates = (context.sharedContext.presentationData |> deliverOnMainQueue).start(next: { [weak self] _ in
            self?.refresh()
        })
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
        let width = layout.size.width
        let top = self.navigationLayout(layout: layout).navigationFrame.maxY
        let bottom = max(layout.intrinsicInsets.bottom, layout.inputHeight ?? 0)
        let left = layout.safeInsets.left
        let right = layout.safeInsets.right
        let controlWidth = max(1.0, width - left - right - 32.0)
        searchBar.frame = CGRect(x: 0.0, y: top, width: width, height: 52.0)
        searchBar.updateLayout(boundingSize: searchBar.frame.size, leftInset: left, rightInset: right, transition: transition)
        sections.frame = CGRect(x: left + 16, y: searchBar.frame.maxY + 4, width: controlWidth, height: 44)
        let showSources = sections.selectedIndex == 1 && !detail
        searchSources.isHidden = !showSources
        searchSources.frame = CGRect(x: left + 16, y: sections.frame.maxY + 6, width: controlWidth, height: 40)
        var contentTop = (showSources ? searchSources.frame.maxY : sections.frame.maxY) + 8.0
        if detail { contentTop = showingAllPlaylists ? searchBar.frame.minY : searchBar.frame.maxY }
        if let playback = self.service.panelSource.playback {
            let data = self.context.sharedContext.currentPresentationData.with { $0.skygramMusicPresentation }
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
        let frame = CGRect(x: 0, y: contentTop, width: width, height: max(0, contentBottom - contentTop))
        let insets = UIEdgeInsets(top: 0, left: left, bottom: 8, right: right)
        if list.frame.size != frame.size || listInsets != insets {
            listInsets = insets
            list.frame = frame
            let size = ListViewUpdateSizeAndInsets(size: frame.size, insets: insets, duration: 0, curve: .Default(duration: nil))
            list.transaction(deleteIndices: [], insertIndicesAndItems: [], updateIndicesAndItems: [], options: [.Synchronous, .LowLatency], updateSizeAndInsets: size, updateOpaqueState: nil)
        } else {
            list.frame = frame
        }
        updateEmptyState(frame: frame.inset(by: UIEdgeInsets(top: 0, left: left, bottom: 0, right: right)))
    }

    private var collection: SkygramVMusicPlaylist?
    private var collectionTask: URLSessionDataTask?
    private let downloadsID = "skygram:downloads"
    private var selectedPlaylist: SkygramVMusicPlaylist? {
        if let collection { return collection }
        guard let id = self.selectedPlaylistId else { return nil }
        if id == downloadsID {
            return SkygramVMusicPlaylist(id: id, name: russian ? "Скачанные" : "Downloads", tracks: service.downloads)
        }
        return self.service.playlists.first { $0.id == id }
    }

    private var displayed: [SkygramVMusicTrack] = []
    private var measuredRevision: Int?
    private var measuringDownloads = false

    private func refreshDownloadSizes() {
        guard !measuringDownloads, measuredRevision != service.downloadRevision else { return }
        measuringDownloads = true
        service.measureCache { [weak self] _ in
            guard let self else { return }
            self.measuringDownloads = false
            self.measuredRevision = self.service.downloadRevision
            if self.selectedPlaylist?.id == self.downloadsID { self.refresh() }
        }
    }

    private func downloadOrderName(_ order: SkygramVMusicTrack.DownloadOrder) -> String {
        switch order {
        case .newest: return russian ? "Сначала новые" : "Newest first"
        case .largest: return russian ? "Сначала крупные" : "Largest first"
        case .artist: return russian ? "По исполнителю" : "By artist"
        case .title: return russian ? "По названию" : "By title"
        }
    }

    private func chooseDownloadOrder() {
        let sheet = MusicMenu(title: russian ? "Сортировка загрузок" : "Sort downloads", message: nil)
        for option in SkygramVMusicTrack.DownloadOrder.allCases {
            let label = (service.downloadOrder == option ? "✓ " : "") + downloadOrderName(option)
            sheet.add(label) { [weak self] in
                self?.service.downloadOrder = option
            }
        }
        presentList(sheet)
    }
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
            hint = sections.selectedIndex == 1 ? (searchSources.selectedIndex == 0 ? "YouTube" : "SoundCloud") : "V.Music"
        }
        let placeholder = (russian ? "Поиск · " : "Search · ") + hint
        searchBar.placeholderString = NSAttributedString(string: placeholder, font: Font.regular(17.0), textColor: design.onSurfaceVariant)
        displayed = searchesLibrary ? SkygramVMusicTrack.filtered(library, by: searchBar.text) : library
        if selectedPlaylist?.id == downloadsID {
            displayed = service.orderedDownloads(displayed)
            refreshDownloadSizes()
        }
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

    private func updateMusicTitle(theme: PresentationTheme) {
        guard let musicTitleView else { return }
        if musicTitleView.theme !== theme { musicTitleView.theme = theme }
        musicTitleView.title = CounterControllerTitle(title: title ?? "", counter: service.accountName.map { "@" + $0 })
        if service.hasSession {
            if navigationItem.leftBarButtonItem != nil { navigationItem.leftBarButtonItem = nil }
        } else {
            if navigationItem.leftBarButtonItem == nil {
                navigationItem.leftBarButtonItem = UIBarButtonItem(title: russian ? "Войти" : "Sign in", style: .plain, target: self, action: #selector(accountPressed))
            }
            navigationItem.leftBarButtonItem?.isEnabled = !service.accountLoading
        }
    }

    private func refresh() {
        guard self.isNodeLoaded else { return }
        if let previewID, service.importPreview?.id != previewID {
            guard service.playlists.contains(where: { $0.id == previewID }) else { self.dismiss(); return }
            self.previewID = nil
            self.collection = nil
            self.selectedPlaylistId = previewID
        }
        if selectedPlaylistId != nil && selectedPlaylist == nil {
            self.dismiss()
            return
        }
        self.cachedDesign = nil
        let design = self.currentDesign()
        self.displayNode.backgroundColor = design.background
        let presentation = context.sharedContext.currentPresentationData.with { $0.skygramMusicPresentation }
        navigationBar?.updatePresentationData(NavigationBarPresentationData(presentationData: presentation), transition: .immediate)
        searchBar.updateThemeAndStrings(theme: SearchBarNodeTheme(theme: presentation.theme, hasBackground: false, hasSeparator: false), presentationTheme: presentation.theme, strings: presentation.strings)
        for tabs in [sections, searchSources] {
            tabs.update(theme: presentation.theme, glass: skygramMusicGlass, font: design.font(size: 14, weight: .semibold), accent: design.primary, surface: design.surfaceHigh)
        }
        searchBar.activity = (isSearching && !searchesLibrary) || (sections.selectedIndex == 2 && service.accountLoading)
        refreshSearchResults(design: design)
        if let selectedPlaylist, title != selectedPlaylist.name { title = selectedPlaylist.name }
        updateMusicList(presentation: ItemListPresentationData(presentation), design: design)
        updateMusicTitle(theme: presentation.theme)
        if self.service.accountError && !self.lastAccountError && self.service.accountName != nil {
            self.notifyMusic(self.russian ? "Не удалось синхронизировать избранное. Попробуйте ещё раз." : "Could not sync favorites. Please try again.")
        }
        self.lastAccountError = self.service.accountError
        if self.service.downloadError && !self.lastDownloadError {
            self.notifyMusic(self.russian ? "Не удалось скачать трек или добавить его в сохранённую музыку Telegram." : "Could not download the track or add it to Telegram saved music.")
        }
        self.lastDownloadError = self.service.downloadError
        if let layout = self.layout {
            self.containerLayoutUpdated(layout, transition: .immediate)
        }
    }

    private func updateEmptyState(frame: CGRect) {
        guard !isHome, selectedPlaylist == nil, displayed.isEmpty, frame.width > 64, frame.height > 32 else {
            emptyState.view?.isHidden = true
            return
        }
        let query = searchBar.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let data = context.sharedContext.currentPresentationData.with { $0.skygramMusicPresentation }
        let message: String
        var button: String?
        var action: () -> Void = {}
        if searchesLibrary && !query.isEmpty {
            message = russian ? "В этом разделе ничего не найдено" : "No results in this section"
            button = russian ? "Сбросить поиск" : "Clear search"
            action = { [weak self] in
                self?.setQuery("")
                self?.refresh()
            }
        } else if sections.selectedIndex == 2 {
            if service.accountLoading {
                message = russian ? "Загрузка избранного…" : "Loading favorites…"
            } else if service.hasSession && service.accountName == nil {
                message = russian ? "Не удалось загрузить избранное V.Music." : "Could not load V.Music favorites."
                button = russian ? "Повторить" : "Retry"
                action = { [weak self] in self?.service.refreshAccount() }
            } else if service.hasSession {
                message = russian ? "Здесь появятся треки из избранного V.Music." : "Your V.Music favorites appear here."
            } else {
                message = russian ? "Лайки сохраняются на устройстве. Войдите, чтобы открыть избранное V.Music." : "Likes are saved on this device. Sign in to see your V.Music favorites."
                button = russian ? "Войти в V.Music" : "Sign in to V.Music"
                action = { [weak self] in self?.showLogin() }
            }
        } else if sections.selectedIndex == 3 {
            if service.historyPaused {
                message = russian ? "Запись истории приостановлена" : "History is paused"
                button = russian ? "Настройки музыки" : "Music settings"
                action = { [weak self] in self?.openSettings() }
            } else {
                message = russian ? "Здесь появятся прослушанные треки." : "Tracks you play appear here."
            }
        } else if isSearching {
            message = russian ? "Поиск…" : "Searching…"
        } else if searchError {
            message = russian ? "Не удалось выполнить поиск." : "Search failed."
            button = russian ? "Повторить" : "Retry"
            action = { [weak self] in
                guard let self else { return }
                self.updateQuery(self.searchBar.text)
            }
        } else if query.isEmpty {
            message = russian ? "Найдите музыку в V.Music" : "Search for music in V.Music"
        } else {
            message = russian ? "Ничего не найдено" : "No results"
            let other = searchSources.selectedIndex == 0 ? "SoundCloud" : "YouTube"
            button = (russian ? "Искать в " : "Search on ") + other
            action = { [weak self] in
                guard let self else { return }
                self.searchSources.selectedIndex = self.searchSources.selectedIndex == 0 ? 1 : 0
                self.changeSearchSource()
            }
        }
        let showButton = frame.height >= 140 && frame.width >= 272
        let component = EmptyStateIndicatorComponent(
            context: context, theme: data.theme, fitToHeight: true, animationName: nil, title: nil,
            text: message, actionTitle: showButton ? button : nil, action: action,
            additionalActionTitle: nil, additionalAction: {}
        )
        let size = emptyState.update(transition: .immediate, component: AnyComponent(component), environment: {}, containerSize: frame.size)
        if let view = emptyState.view {
            if view.superview == nil { displayNode.view.addSubview(view) }
            view.isHidden = size.height > frame.height
            view.frame = CGRect(x: frame.minX, y: floor(frame.midY - size.height * 0.5), width: size.width, height: size.height)
        }
    }

    override func tabBarActivateSearch() {
        if !searchBar.isHidden { searchBar.activate() }
    }

    private func changeSection() {
        delayedSearch?.cancel()
        task?.cancel()
        searchGeneration += 1
        isSearching = false
        searchError = false
        setQuery("")
        tracks = []
        if self.sections.selectedIndex == 1 {
            if !lastOnlineQuery.isEmpty {
                setQuery(lastOnlineQuery)
                updateQuery(lastOnlineQuery)
            }
            self.searchBar.activate()
        } else {
            self.searchBar.deactivate(clear: false)
        }
        self.refresh()
    }
    @objc private func changeSearchSource() {
        let query = self.searchBar.text
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.refresh()
            self.searchBar.activate()
        } else {
            self.updateQuery(query)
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
        let alert = MusicMenu(title: sleepTimerTitle, message: russian ? "Остановить V.Music" : "Pause V.Music")
        for minutes in SkygramVMusicService.sleepMinutes {
            let title = "\(minutes)" + (russian ? " мин" : " min")
            alert.add(title) { [weak self] in
                self?.service.setSleepMode(.deadline(Date().addingTimeInterval(Double(minutes * 60))))
            }
        }
        if let track = service.current, track.live != true {
            alert.add(russian ? "После текущего трека" : "After current track") { [weak self] in
                guard let self, self.service.current?.key == track.key else { return }
                self.service.setSleepMode(.endOfTrack)
            }
        }
        if service.sleepMode != .off {
            alert.add(russian ? "Выключить таймер" : "Turn off timer", color: .destructive) { [weak self] in
                self?.service.setSleepMode(.off)
            }
        }
        presentList(alert)
    }

    private var batchTitle: String? {
        guard let batch = service.downloadBatch else {
            let count = service.failedDownloads.count
            return count == 0 ? nil : (russian ? "Не скачано " : "Failed ") + String(count)
        }
        let label = service.batchPaused ? (russian ? "Пауза " : "Paused ") : (russian ? "Обработано " : "Processed ")
        return label + String(batch.done) + " / " + String(batch.total)
            + (russian ? " · Сохранено " : " · Saved ") + String(batch.saved)
    }

    private func downloadTracks(_ tracks: [SkygramVMusicTrack]) {
        let count = tracks.count
        service.downloadAll(tracks) { [weak self] saved in
            guard let self, self.musicPresenter.viewIfLoaded?.window != nil else { return }
            if saved < count {
                self.showDownloadManager()
            } else {
                self.notifyMusic((self.russian ? "Сохранено треков " : "Tracks saved ") + String(saved))
            }
        }
    }

    private func showDownloadManager() {
        let ru = russian
        let failed = service.failedDownloads
        var lines: [String] = []
        if service.downloadBatch != nil, let progress = batchTitle { lines.append(progress) }
        if service.batchRestored {
            lines.append(ru ? "Очередь восстановлена. Нажмите «Продолжить», чтобы возобновить загрузку." : "Queue restored. Tap Resume to continue downloading.")
        }
        if let track = service.batchTrack {
            lines.append(track.artist + " — " + track.title)
            lines.append(ru ? "Пауза и остановка действуют после текущего файла." : "Pause and stop take effect after the current file.")
        }
        if !failed.isEmpty {
            lines.append((ru ? "Не скачано " : "Failed ") + String(failed.count))
            lines.append(contentsOf: failed.prefix(4).map { $0.artist + " — " + $0.title })
        }
        if lines.isEmpty { lines.append(ru ? "Нет активных загрузок" : "No active downloads") }
        let sheet = MusicMenu(title: ru ? "Загрузки" : "Downloads", message: lines.joined(separator: "\n"))
        if service.downloadBatch != nil {
            let paused = service.batchPaused
            let label = paused ? (ru ? "Продолжить" : "Resume") : (ru ? "Приостановить" : "Pause")
            sheet.add(label) { [weak self] in
                self?.service.setBatchPaused(!paused)
            }
            sheet.add(ru ? "Остановить очередь" : "Stop queue", color: .destructive) { [weak self] in
                self?.service.stopDownloadBatch()
            }
        } else if !failed.isEmpty {
            sheet.add(ru ? "Повторить неудачные загрузки" : "Retry failed downloads") { [weak self] in
                self?.downloadTracks(failed)
            }
            sheet.add(ru ? "Убрать список ошибок" : "Dismiss failures") { [weak self] in
                guard let self, self.service.downloadBatch == nil else { return }
                self.service.stopDownloadBatch()
            }
        }
        let remember = service.rememberDownloads
        let persistence = remember ? (ru ? "Не сохранять очередь при выходе" : "Forget queue on app exit") : (ru ? "Запоминать очередь загрузок" : "Remember download queue")
        sheet.add(persistence) { [weak self] in
            self?.service.rememberDownloads = !remember
        }
        sheet.add(ru ? "Кэш музыки" : "Music cache") { [weak self] in self?.showMusicCache() }
        presentList(sheet)
    }

    private var musicPresenter: ViewController {
        if let screen = musicSettingsScreen, screen.viewIfLoaded?.window != nil { return screen }
        return self
    }

    private func showMusicCache() {
        service.measureCache { [weak self] bytes in
            guard let self, self.musicPresenter.viewIfLoaded?.window != nil else { return }
            let ru = self.russian
            let used = String(format: "%.1f", Double(bytes) / 1048576.0)
            let title = ru ? "Кэш музыки · \(used) МБ" : "Music cache · \(used) MB"
            let message = ru ? "При превышении лимита удаляются самые старые загрузки, в том числе скачанные вручную. Текущий трек останется." : "Over the limit, the oldest downloads are removed first, including manual downloads. The current track is kept."
            let alert = MusicMenu(title: title, message: message)
            if self.service.downloadBatch != nil, let progress = self.batchTitle {
                alert.add(progress + (ru ? " · Остановить очередь" : " · Stop queue"), color: .destructive) { [weak self] in
                    self?.service.stopDownloadBatch()
                }
            }
            for limit in SkygramMusicCachePolicy.limitsMB {
                let name = limit == 0 ? (ru ? "Без лимита" : "Unlimited") : String(limit) + (ru ? " МБ" : " MB")
                alert.add((self.service.cacheLimitMB == limit ? "✓ " : "") + name) { [weak self] in
                    self?.service.cacheLimitMB = limit
                }
            }
            if !self.service.downloads.isEmpty || self.service.downloadBatch != nil || !self.service.failedDownloads.isEmpty {
                alert.add(ru ? "Очистить кэш…" : "Clear cache…", color: .destructive) { [weak self] in
                    guard let self else { return }
                    let confirm = MusicMenu(title: ru ? "Удалить все скачанные треки?" : "Remove all downloads?", message: ru ? "Очередь загрузок и список ошибок тоже будут удалены." : "The download queue and failures will also be cleared.")
                    confirm.add(ru ? "Удалить" : "Remove", color: .destructive) { [weak self] in
                        self?.service.clearCache()
                    }
                    self.presentList(confirm)
                }
            }
            self.presentList(alert)
        }
    }

    @objc private func accountPressed() {
        if service.hasSession { openSettings() } else { showLogin() }
    }

    @objc private func openSettings() {
        let screen = skygramMusicSettings(context: context, service: service, login: false) { [weak self] option in
            guard let self else { return }
            switch option {
            case .account: self.showLogin()
            case .refresh: self.service.refreshAccount()
            case .resume:
                guard self.service.current == nil else { return }
                self.service.restoreQueue()
                self.openPlayer()
            case .sleep: self.showSleepTimer()
            case .statistics: self.showListeningStatistics()
            case .downloads: self.showDownloadManager()
            case .cache: self.showMusicCache()
            case .importPlaylist: self.showImportPlaylist()
            case .clearHistory:
                let sheet = MusicMenu(title: self.russian ? "Очистить историю прослушивания?" : "Clear listening history?", message: self.russian ? "Статистика и избранное сохранятся." : "Statistics and favorites will be kept.")
                sheet.add(self.russian ? "Очистить" : "Clear", color: .destructive) { [weak self] in
                    guard let self, !self.service.history.isEmpty else { return }
                    let undo = self.service.clearHistoryWithUndo()
                    let data = self.context.sharedContext.currentPresentationData.with { $0.skygramMusicPresentation }
                    let message = self.russian ? "История прослушивания очищена" : "Listening history cleared"
                    self.musicPresenter.present(UndoOverlayController(presentationData: data, content: .info(title: nil, text: message, timeout: 5.0, customUndoText: data.strings.Undo_Undo), elevatedLayout: false, action: { action in
                        guard case .undo = action else { return false }
                        undo()
                        return true
                    }), in: .window(.root))
                }
                self.presentList(sheet)
            case .signOut:
                let sheet = MusicMenu(title: self.russian ? "Выйти из V.Music?" : "Sign out of V.Music?", message: self.russian ? "Воспроизведение остановится. Очереди воспроизведения и загрузок будут удалены." : "Playback will stop and both playback and download queues will be cleared.")
                sheet.add(self.russian ? "Выйти" : "Sign out", color: .destructive) { [weak self] in self?.service.logout() }
                self.presentList(sheet)
            case .login: break
            }
        }
        musicSettingsScreen = screen
        push(screen)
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
        lines.append(russian ? "При включённой статистике и записи истории «Моя волна» учитывает быстрые пропуски и дослушивания." : "With statistics and history on, your mix considers quick skips and completed tracks.")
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
        let alert = MusicMenu(title: russian ? "Статистика V.Music" : "V.Music statistics", message: lines.joined(separator: "\n"))
        let toggle = enabled ? (russian ? "Приостановить сбор" : "Pause tracking") : (russian ? "Включить сбор" : "Start tracking")
        alert.add(toggle) { [weak self] in
            self?.service.statisticsEnabled = !enabled
        }
        if stats.total > 0 || !service.waveFeedback.scores.isEmpty {
            alert.add(russian ? "Сбросить…" : "Reset…", color: .destructive) { [weak self] in
                guard let self else { return }
                let confirm = MusicMenu(title: self.russian ? "Удалить статистику прослушивания?" : "Delete listening statistics?", message: nil)
                confirm.add(self.russian ? "Удалить" : "Delete", color: .destructive) { [weak self] in
                    self?.service.clearStatistics()
                }
                self.presentList(confirm)
            }
        }
        self.presentList(alert)
    }

    private func showLogin() {
        musicPresenter.push(skygramMusicSettings(context: context, service: service, login: true, perform: { _ in }))
    }

    private func showImportPlaylist() {
        let ru = russian
        if let progress = service.importProgress {
            let sheet = MusicMenu(title: progress.uploading ? (ru ? "Загрузка в Telegram" : "Uploading to Telegram") : (ru ? "Поиск треков" : "Matching tracks"),
                                  message: "\(progress.done) / \(progress.total)")
            sheet.add(ru ? "Остановить" : "Stop", color: .destructive) { [weak self] in self?.service.cancelPlaylistImport() }
            presentList(sheet)
            return
        }
        if let preview = service.importPreview {
            let screen = SkygramMusicController(context: context, detailTitle: preview.name)
            screen.collection = preview
            screen.previewID = preview.id
            musicPresenter.push(screen)
            return
        }
        musicPresenter.present(promptController(context: context, text: ru ? "Импорт плейлиста" : "Import playlist",
            subtitle: ru ? "Публичная ссылка Spotify, SoundCloud или Яндекс Музыки. До 180 треков, у Spotify могут быть доступны только первые 50. Сначала покажем совпадения." : "Public Spotify, SoundCloud or Yandex Music link. Up to 180 songs. Spotify may return only the first 50. Review matches before saving.",
            value: nil, placeholder: "https://…", characterLimit: 2048, apply: { [weak self] value in
                guard let self, let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                self.service.previewPlaylist(value) { [weak self] ready in
                    guard let self, self.musicPresenter.viewIfLoaded?.window != nil else { return }
                    if ready { self.showImportPlaylist() }
                    else { self.notifyMusic(ru ? "Не удалось найти треки. Проверьте ссылку и доступность плейлиста." : "No tracks found. Check the link and playlist availability.") }
                }
            }), in: .window(.root))
    }

    private var previewID: String?

    private func confirmImport(_ playlist: SkygramVMusicPlaylist) {
        guard service.importPreview == playlist else { return }
        let ru = russian
        let message = ru ? "Последний вариант загружает музыку в ваш профиль Telegram. Она может быть видна другим людям." : "The last save option uploads music to your Telegram profile. It may be visible to others."
        let menu = MusicMenu(title: playlist.name, message: message)
        func save(_ like: Bool, _ telegram: Bool) {
            self.service.saveImport(playlist, like: like, telegram: telegram) { [weak self] success, count in
                guard let self else { return }
                if success {
                    let suffix = telegram ? " · Telegram \(count)/\(playlist.tracks.count)" : ""
                    self.notifyMusic((ru ? "Плейлист сохранён" : "Playlist saved") + suffix)
                } else {
                    self.notifyMusic(ru ? "Не удалось сохранить. Обновите библиотеку и проверьте лимиты (30 плейлистов, 500 лайков)." : "Could not save. Refresh the library and check limits (30 playlists, 500 likes).")
                }
            }
        }
        menu.add(ru ? "Только плейлист" : "Playlist only") { save(false, false) }
        menu.add(ru ? "Плейлист и избранное" : "Playlist and favorites") { save(true, false) }
        menu.add(ru ? "Плейлист, избранное и Telegram" : "Playlist, favorites and Telegram") { save(true, true) }
        menu.add(ru ? "Отменить импорт" : "Discard import", color: .destructive) { [weak self] in self?.service.cancelPlaylistImport() }
        presentList(menu)
    }

    private func notifyMusic(_ message: String) {
        let data = context.sharedContext.currentPresentationData.with { $0.skygramMusicPresentation }
        guard musicPresenter.viewIfLoaded?.window != nil else { return }
        musicPresenter.present(UndoOverlayController(presentationData: data, content: .info(title: nil, text: message, timeout: 3.0, customUndoText: nil), elevatedLayout: false, action: { _ in false }), in: .window(.root))
    }

    @objc private func openPlayer() {
        guard self.service.current != nil else { return }
        let controller = AyuMusicPlayerController.vmusic(context: self.context, service: self.service, parentNavigationController: self.navigationController as? NavigationController)
        controller.navigationPresentation = .flatModal
        musicPresenter.push(controller)
    }

    private func updateQuery(_ searchText: String) {
        self.delayedSearch?.cancel()
        self.task?.cancel()
        self.searchGeneration += 1
        if searchesLibrary {
            refresh()
            return
        }
        lastOnlineQuery = searchText
        let generation = self.searchGeneration
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        self.tracks = []
        self.searchError = false
        self.isSearching = !query.isEmpty
        self.sections.selectedIndex = 1
        self.refresh()
        guard !query.isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, generation == self.searchGeneration else { return }
            let source: SkygramMusicSearchSource = self.searchSources.selectedIndex == 1 ? .soundCloud : .youtube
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

    private func openPlaylist(_ id: String?, title: String) {
        let screen = SkygramMusicController(context: context, detailTitle: title)
        screen.selectedPlaylistId = id
        screen.showingAllPlaylists = id == nil
        searchBar.deactivate(clear: false)
        push(screen)
    }

    private func updateMusicList(presentation: ItemListPresentationData, design: SkygramMusicDesign) {
        var items: [ListViewItem] = []
        let reduced = context.sharedContext.currentPresentationData.with { $0.reduceMotion } || UIAccessibility.isReduceMotionEnabled || !SkygramStyledSurface.motion.enabled
        let ru = russian
        func header(_ title: String, _ section: Int32) {
            items.append(ItemListSectionHeaderItem(presentationData: presentation, text: title, sectionId: section))
        }
        func link(_ title: String, _ symbol: String, _ label: String = "", section: Int32 = 0, accent: Bool = false, enabled: Bool = true, action: @escaping () -> Void) {
            let icon = generateTintedImage(image: skygramMenuSymbol(symbol), color: design.primary)
            items.append(ItemListDisclosureItem(presentationData: presentation, systemStyle: skygramMusicGlass ? .glass : .legacy, icon: icon, title: title, enabled: enabled, titleColor: accent ? .accent : .primary, label: label, sectionId: section, style: .blocks, disclosureStyle: accent ? .none : .arrow, action: enabled ? action : nil))
        }
        if isHome {
            if !showingAllPlaylists {
                header(ru ? "Для вас" : "For you", 0)
                let wave = waveLoading ? (ru ? "Подбираем музыку…" : "Finding music…") : (ru ? "Моя волна" : "My Wave")
                link(wave, design.icons.wave, accent: true, enabled: !waveLoading) { [weak self] in self?.playWave() }
                let downloads = ru ? "Скачанные" : "Downloads"
                link(downloads, design.icons.download, batchTitle ?? tracksCountText(service.downloads.count)) { [weak self] in
                    guard let self else { return }
                    self.openPlaylist(self.downloadsID, title: downloads)
                }
                link(ru ? "Новый плейлист" : "New playlist", "plus.circle.fill", accent: true) { [weak self] in self?.namePlaylist(nil, adding: nil) }
                let importing = service.importProgress
                let importTitle = importing.map { $0.uploading ? (ru ? "Загрузка в Telegram" : "Uploading to Telegram") : (ru ? "Поиск треков" : "Matching tracks") }
                    ?? (service.importPreview == nil ? (ru ? "Импорт плейлиста" : "Import playlist") : (ru ? "Проверить треки" : "Review tracks"))
                let progress = importing.map { "\($0.done) / \($0.total)" } ?? ""
                link(importTitle, importing == nil ? "square.and.arrow.down" : "stop.circle", progress, enabled: !service.favoriteBusy) { [weak self] in self?.showImportPlaylist() }
                header(ru ? "Плейлисты" : "Playlists", 1)
            }
            if service.playlists.isEmpty {
                if service.hasSession {
                    items.append(ItemListTextItem(presentationData: presentation, text: .plain(ru ? "Плейлистов пока нет" : "No playlists yet"), sectionId: 1))
                } else {
                    link(ru ? "Войдите в V.Music" : "Sign in to V.Music", design.icons.account, section: 1) { [weak self] in self?.showLogin() }
                }
            }
            for playlist in service.playlists.prefix(showingAllPlaylists ? service.playlists.count : 4) {
                let id = playlist.id
                let name = playlist.name
                link(name, design.icons.playlist, tracksCountText(playlist.tracks.count), section: 1) { [weak self] in self?.openPlaylist(id, title: name) }
            }
            if !showingAllPlaylists && service.playlists.count > 4 {
                let all = ru ? "Все плейлисты" : "All playlists"
                link(all, design.icons.allPlaylists, section: 1) { [weak self] in self?.openPlaylist(nil, title: all) }
            }
        } else {
            let downloads = selectedPlaylist?.id == downloadsID
            if let playlist = selectedPlaylist {
                if previewID == playlist.id {
                    let count = "\(playlist.tracks.count) / \(service.importTotal)" + (service.importLimited ? (ru ? " · часть списка" : " · partial list") : "")
                    link(ru ? "Сохранить плейлист" : "Save playlist", "square.and.arrow.down", count, accent: true, enabled: !service.favoriteBusy) { [weak self] in self?.confirmImport(playlist) }
                } else if let transfer = service.importProgress, transfer.uploading {
                    link(ru ? "Загрузка в Telegram" : "Uploading to Telegram", "stop.circle", "\(transfer.done) / \(transfer.total)") { [weak self] in self?.showImportPlaylist() }
                } else {
                    let title = (downloads || collection != nil) ? (ru ? "Действия с треками" : "Track actions") : (ru ? "Управление плейлистом" : "Playlist actions")
                    link(title, "ellipsis.circle", batchTitle ?? tracksCountText(displayed.count), accent: true) { [weak self] in
                        guard let self, let current = self.selectedPlaylist, current.id == playlist.id else { return }
                        self.showPlaylistActions(current)
                    }
                }
                if displayed.isEmpty {
                    let filtered = !searchBar.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    let message = filtered ? (ru ? "Ничего не найдено" : "No results") : (ru ? "Здесь пока нет треков" : "No tracks yet")
                    items.append(ItemListTextItem(presentationData: presentation, text: .plain(message), sectionId: 0))
                }
            }
            for (index, track) in displayed.enumerated() {
                items.append(MusicTrackItem(height: design.trackRowHeight, inset: design.horizontalInset, configure: { [weak self] row in
                    guard let self else { return }
                    let service = self.service
                    var size: String?
                    if downloads, let bytes = service.downloadedBytes(track) {
                        size = String(format: "%.1f", Double(bytes) / 1048576.0) + (ru ? " МБ" : " MB")
                    }
                    row.configure(track: track, theme: presentation.theme, design: design, liked: service.isFavorite(track), canLike: !service.hasSession || service.accountName != nil, busy: service.favoriteBusy || service.accountLoading, cached: service.cachedURL(for: track) != nil, downloading: service.isDownloading(track), reduced: reduced, playing: service.current?.key == track.key, russian: ru, size: size)
                    row.toggle = { [weak service] in
                        guard let service, !service.favoriteBusy, !service.accountLoading, !service.hasSession || service.accountName != nil else { return }
                        service.toggleFavorite(track)
                    }
                }, play: { [weak self] in
                    guard let self, self.displayed.indices.contains(index), self.displayed[index].key == track.key else { return }
                    self.playTrack(track, queue: self.displayed, index: index)
                }, more: { [weak self] source in
                    guard let self, self.displayed.indices.contains(index), self.displayed[index].key == track.key else { return }
                    self.presentTrackActions(track: track, queue: self.displayed, index: index, sourceView: source)
                }))
            }
        }

        // Keep visible nodes on playback updates. A different item type needs a new node.
        let location = "\(sections.selectedIndex):\(searchSources.selectedIndex):\(searchBar.text)"
        let types = items.map { ObjectIdentifier(type(of: $0)) }
        let reset = listLocation != location
        let common = musicReusablePrefix(previous: listTypes, next: types, reset: reset)
        let deletions = (common ..< listTypes.count).map { ListViewDeleteItem(index: $0, directionHint: nil) }
        let insertions = (common ..< items.count).map { ListViewInsertItem(index: $0, previousIndex: nil, item: items[$0], directionHint: nil) }
        let updates = (0 ..< common).map { ListViewUpdateItem(index: $0, previousIndex: $0, item: items[$0], directionHint: nil) }
        listTypes = types
        listLocation = location
        let scroll = reset && !items.isEmpty ? ListViewScrollToItem(index: 0, position: .top(0), animated: false, curve: .Default(duration: 0), directionHint: .Up) : nil
        list.transaction(deleteIndices: deletions, insertIndicesAndItems: insertions, updateIndicesAndItems: updates, options: [.Synchronous, .LowLatency], scrollToItem: scroll, updateSizeAndInsets: nil, updateOpaqueState: nil)
    }

    private func showPlaylistActions(_ selectedPlaylist: SkygramVMusicPlaylist) {
        if selectedPlaylist.id == downloadsID || collection != nil {
            let sheet = MusicMenu(title: selectedPlaylist.name, message: batchTitle)
            let tracks = displayed
            if !tracks.isEmpty {
                sheet.add(russian ? "Перемешать" : "Shuffle") { [weak self] in
                    self?.service.playShuffled(tracks)
                }
            }
            if selectedPlaylist.id == downloadsID {
                let sort = (russian ? "Сортировка · " : "Sort · ") + downloadOrderName(service.downloadOrder)
                sheet.add(sort) { [weak self] in self?.chooseDownloadOrder() }
                sheet.add(russian ? "Управление загрузками" : "Manage downloads") { [weak self] in self?.showDownloadManager() }
            } else {
                addDownloadAction(to: sheet, tracks: tracks)
            }
            presentList(sheet)
        } else {
            playlistActions(selectedPlaylist)
        }
    }

    private func playTrack(_ track: SkygramVMusicTrack, queue: [SkygramVMusicTrack], index: Int) {
        guard queue.indices.contains(index) else { return }
        guard track.streamId != nil else {
            self.notifyMusic(self.russian ? "Для этого трека Spotify воспроизведение пока недоступно." : "Playback for this Spotify track is not available yet.")
            return
        }
        self.searchBar.deactivate(clear: false)
        self.service.play(queue, at: index)
        self.openPlayer()
    }

    private func showCollection(_ track: SkygramVMusicTrack, album: String?) {
        let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !artist.isEmpty else { return }
        let title = album.map { $0 + " · " + artist } ?? artist
        if collection?.name == title { return }
        let id = UUID().uuidString
        var pool = [track]
        pool.append(contentsOf: displayed)
        pool.append(contentsOf: service.favorites)
        pool.append(contentsOf: service.downloads)
        pool.append(contentsOf: service.history)
        for playlist in service.playlists { pool.append(contentsOf: playlist.tracks) }
        let local = SkygramVMusicTrack.collection(pool, artist: artist, album: album)
        let list = SkygramVMusicPlaylist(id: id, name: title, tracks: local)
        let screen = SkygramMusicController(context: context, detailTitle: title)
        screen.collection = list
        searchBar.deactivate(clear: false)
        push(screen)
        let source: SkygramMusicSearchSource = track.provider == "sc" ? .soundCloud : .youtube
        screen.collectionTask = service.search(title, source: source) { [weak screen] result in
            guard let screen, case let .success(found) = result else { return }
            let merged = SkygramVMusicTrack.collection(local + found, artist: artist, album: album)
            screen.collection = SkygramVMusicPlaylist(id: id, name: title, tracks: merged)
            screen.refresh()
        }
    }

    private func presentTrackActions(track: SkygramVMusicTrack, queue: [SkygramVMusicTrack], index: Int, sourceView: UIView) {
        let alert = MusicMenu(title: track.title, message: track.artist)
        if track.streamId != nil {
            alert.add(self.russian ? "Слушать" : "Play", symbol: "play.fill") { [weak self] in
                self?.playTrack(track, queue: queue, index: index)
            }
        }
        if service.current != nil && track.streamId != nil {
            alert.add(russian ? "Слушать следующим" : "Play next", symbol: "text.insert") { [weak self] in
                self?.service.enqueueNext(track)
            }
            alert.add(russian ? "В конец очереди" : "Add to end of queue", symbol: "text.append") { [weak self] in
                self?.service.appendToQueue(track)
            }
        }
        if collection == nil && sections.selectedIndex == 3 {
            alert.add(russian ? "Убрать из истории" : "Remove from history", color: .destructive, symbol: "clock.arrow.circlepath") { [weak self] in
                self?.service.removeFromHistory(track)
            }
        }
        alert.add(russian ? "В плейлист…" : "Add to playlist…", symbol: "text.badge.plus") { [weak self] in
            self?.choosePlaylist(track)
        }
        if collection == nil, let selectedPlaylist, selectedPlaylist.id != downloadsID {
            alert.add(russian ? "Убрать из плейлиста" : "Remove from playlist", color: .destructive, symbol: "minus.circle") { [weak self] in
                self?.edit(selectedPlaylist, removing: track)
            }
        }
        let liked = self.service.isFavorite(track)
        if !service.favoriteBusy && !service.accountLoading && (!service.hasSession || service.accountName != nil) {
            alert.add(liked ? (self.russian ? "Убрать из избранного" : "Remove from favorites") : (self.russian ? "В избранное" : "Add to favorites"), symbol: liked ? "heart.slash" : "heart") { [weak self] in
                self?.service.toggleFavorite(track)
            }
        }
        if !track.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            alert.add(self.russian ? "Перейти к исполнителю" : "Go to artist", symbol: "person.crop.circle") { [weak self] in
                self?.showCollection(track, album: nil)
            }
            if let album = track.album?.trimmingCharacters(in: .whitespacesAndNewlines), !album.isEmpty {
                alert.add(russian ? "Открыть альбом" : "View album", symbol: "opticaldisc") { [weak self] in
                    self?.showCollection(track, album: album)
                }
            }
        }
        let cached = service.cachedURL(for: track)
        if cached != nil {
            alert.add(russian ? "Удалить загрузку" : "Remove download", color: .destructive, symbol: "trash") { [weak self] in
                self?.service.removeDownload(track)
            }
        } else if track.live != true, track.streamId != nil, !service.isDownloading(track) {
            alert.add(self.russian ? "Скачать в кэш" : "Download to cache", symbol: "arrow.down.circle") { [weak self] in
                guard let self else { return }
                self.service.download(track) { [weak self] url in
                    guard let self else { return }
                    if url == nil {
                        self.notifyMusic(self.russian ? "Не удалось скачать трек." : "Could not download the track.")
                    } else {
                        self.refresh()
                        self.notifyMusic(self.russian ? "Трек скачан" : "Track downloaded")
                    }
                }
            }
        }
        if liked, track.streamId != nil, track.live != true, cached?.pathExtension != "movpkg" {
            alert.add(self.russian ? "Добавить в музыку Telegram" : "Add to Telegram music", symbol: "music.note") { [weak self] in
                self?.service.downloadAndSaveToTelegram(track)
            }
        }
        let data = context.sharedContext.currentPresentationData.with { $0.skygramMusicPresentation }
        let items: [ContextMenuItem] = alert.choices.map { choice in
            let destructive: Bool
            switch choice.color {
            case .destructive: destructive = true
            default: destructive = false
            }
            return .action(ContextMenuActionItem(text: choice.title, textColor: destructive ? .destructive : .primary, icon: { theme in
                guard let name = choice.symbol else { return nil }
                return generateTintedImage(image: skygramMenuSymbol(name), color: destructive ? theme.contextMenu.destructiveColor : theme.contextMenu.primaryColor)
            }, action: { _, finish in
                finish(.default)
                choice.action()
            }))
        }
        let menu = makeContextController(presentationData: data, source: .reference(MusicTrackSource(sourceView)), items: .single(ContextController.Items(content: .list(items))), gesture: nil)
        presentInGlobalOverlay(menu)
    }

    private func presentList(_ menu: MusicMenu) {
        let data = context.sharedContext.currentPresentationData.with { $0.skygramMusicPresentation }
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: menu.heading)]
        for choice in menu.choices {
            let enabled: Bool
            switch choice.color {
            case .disabled: enabled = false
            default: enabled = true
            }
            items.append(ActionSheetButtonItem(title: choice.title, color: choice.color, enabled: enabled, action: { [weak sheet] in
                sheet?.dismissAnimated()
                choice.action()
            }))
        }
        let cancel = ActionSheetButtonItem(title: data.strings.Common_Cancel, font: .bold, action: { [weak sheet] in sheet?.dismissAnimated() })
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [cancel])])
        musicPresenter.present(sheet, in: .window(.root))
    }

    private func edit(_ playlist: SkygramVMusicPlaylist?, name: String? = nil, adding: SkygramVMusicTrack? = nil,
                      removing: SkygramVMusicTrack? = nil, delete: Bool = false) {
        service.editPlaylist(playlist, name: name, adding: adding, removing: removing, delete: delete) { [weak self] saved in
            guard let self, !saved else { return }
            self.notifyMusic(self.russian ? "Не удалось сохранить плейлист. Проверьте название и обновите библиотеку." : "Could not save this playlist. Check its name and refresh your library.")
        }
    }

    private func namePlaylist(_ playlist: SkygramVMusicPlaylist?, adding: SkygramVMusicTrack?) {
        let title = playlist == nil ? (russian ? "Новый плейлист" : "New playlist") : (russian ? "Переименовать" : "Rename")
        present(promptController(context: context, text: title, value: playlist?.name ?? "", placeholder: russian ? "Название" : "Name", characterLimit: 100, apply: { [weak self] name in
            guard let value = name?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return }
            self?.edit(playlist, name: value, adding: adding)
        }), in: .window(.root))
    }

    private func choosePlaylist(_ track: SkygramVMusicTrack) {
        let alert = MusicMenu(title: track.title, message: nil)
        alert.add(russian ? "Новый плейлист" : "New playlist") { [weak self] in
            self?.namePlaylist(nil, adding: track)
        }
        for playlist in service.playlists {
            let exists = playlist.tracks.contains { $0.key == track.key }
            alert.add((exists ? "✓ " : "") + playlist.name, color: exists ? .disabled : .accent) { [weak self] in
                self?.edit(playlist, adding: track)
            }
        }
        presentList(alert)
    }

    private func addDownloadAction(to alert: MusicMenu, tracks: [SkygramVMusicTrack]) {
        if service.downloadBatch != nil {
            alert.add(russian ? "Управление загрузками" : "Manage downloads") { [weak self] in
                self?.showDownloadManager()
            }
        } else if !tracks.isEmpty {
            alert.add(russian ? "Скачать все" : "Download all") { [weak self] in
                self?.downloadTracks(tracks)
            }
        }
    }

    private func playlistActions(_ playlist: SkygramVMusicPlaylist) {
        let alert = MusicMenu(title: playlist.name, message: nil)
        if !playlist.tracks.isEmpty {
            alert.add(russian ? "Перемешать" : "Shuffle") { [weak self] in
                self?.service.playShuffled(playlist.tracks)
            }
            addDownloadAction(to: alert, tracks: playlist.tracks)
        }
        alert.add(russian ? "Переименовать" : "Rename") { [weak self] in self?.namePlaylist(playlist, adding: nil) }
        alert.add(russian ? "Удалить" : "Delete", color: .destructive) { [weak self] in
            guard let self else { return }
            let confirm = MusicMenu(title: self.russian ? "Удалить плейлист?" : "Delete playlist?", message: playlist.name)
            confirm.add(self.russian ? "Удалить" : "Delete", color: .destructive) { [weak self] in self?.edit(playlist, delete: true) }
            self.presentList(confirm)
        }
        presentList(alert)
    }

    private func playWave() {
        guard !self.waveLoading else { return }
        self.waveLoading = true
        self.refresh()
        var seeds = (Array(service.favorites.prefix(30)) + Array(service.history.prefix(15))).shuffled()
        let personalize = service.statisticsEnabled && !service.historyPaused
        if personalize { seeds = service.waveFeedback.ranked(seeds) }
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
                        if track.live != true && track.streamId != nil && !recent.contains(track.key) && seen.insert(track.key).inserted { tracks.append(track) }
                    }
                }
                if tracks.isEmpty { tracks = self.service.downloads.shuffled() }
                if self.service.statisticsEnabled && !self.service.historyPaused {
                    tracks = self.service.waveFeedback.ranked(tracks)
                }
                guard !tracks.isEmpty else {
                    self.notifyMusic(self.russian ? "Не удалось составить подборку." : "Could not load your mix.")
                    return
                }
                self.service.play(tracks, at: 0)
                self.openPlayer()
            }
        }
    }
}
