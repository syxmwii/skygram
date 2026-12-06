import Foundation
import UIKit
import AVFoundation
import AsyncDisplayKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import SGSimpleSettings

private final class SkygramMusicTrackCell: UITableViewCell {
    private static let artworkCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 100
        return cache
    }()
    private let cover = UIImageView()
    private var artworkTask: URLSessionDataTask?
    private var artworkKey: String?
    let heart = UIButton(type: .system)
    var toggle: (() -> Void)?
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .subtitle, reuseIdentifier: reuseIdentifier)
        self.heart.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        self.heart.addTarget(self, action: #selector(self.tapped), for: .touchUpInside)
        self.accessoryView = self.heart
        self.cover.contentMode = .scaleAspectFill
        self.cover.clipsToBounds = true
        self.cover.layer.cornerRadius = SkygramVisualStyle.atLaunch == .nothing ? 3 : 9
        self.contentView.addSubview(self.cover)
        self.textLabel?.numberOfLines = 1
        self.detailTextLabel?.numberOfLines = 1
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func prepareForReuse() { super.prepareForReuse(); self.artworkTask?.cancel(); self.artworkTask = nil; self.artworkKey = nil }
    override func layoutSubviews() {
        super.layoutSubviews()
        self.cover.frame = CGRect(x: 16, y: floor((self.contentView.bounds.height - 48) / 2), width: 48, height: 48)
        let x: CGFloat = 76
        self.textLabel?.frame = CGRect(x: x, y: 13, width: max(0, self.contentView.bounds.width - x - 8), height: 22)
        self.detailTextLabel?.frame = CGRect(x: x, y: 37, width: max(0, self.contentView.bounds.width - x - 8), height: 18)
    }
    func setArtwork(_ track: SkygramVMusicTrack, tint: UIColor, background: UIColor) {
        self.artworkTask?.cancel()
        self.artworkKey = track.key
        self.cover.backgroundColor = background
        self.cover.tintColor = tint
        self.cover.contentMode = .center
        self.cover.image = UIImage(systemName: "music.note")
        let candidate = track.image ?? ((track.provider ?? "yt") == "yt" && track.streamId != nil ? "https://i.ytimg.com/vi/\(track.videoId)/mqdefault.jpg" : nil)
        guard let candidate, let url = URL(string: candidate), url.scheme == "https", let host = url.host?.lowercased(), host == "i.ytimg.com" || host.hasSuffix(".sndcdn.com") || host.hasSuffix(".scdn.co") else { return }
        if let image = Self.artworkCache.object(forKey: candidate as NSString) { self.cover.contentMode = .scaleAspectFill; self.cover.image = image; return }
        let key = track.key
        self.artworkTask = URLSession.shared.dataTask(with: url) { [weak self] data, response, _ in
            guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode), let data, data.count <= 2 * 1024 * 1024, let image = UIImage(data: data) else { return }
            Self.artworkCache.setObject(image, forKey: candidate as NSString)
            DispatchQueue.main.async {
                guard let self, self.artworkKey == key else { return }
                self.cover.contentMode = .scaleAspectFill
                self.cover.image = image
            }
        }
        self.artworkTask?.resume()
    }
    @objc private func tapped() { self.toggle?() }
}

private final class SkygramMusicWaveCell: UITableViewCell {
    private let card = UIView()
    private let symbol = UIImageView(image: UIImage(systemName: "waveform"))
    private let title = UILabel()
    private let subtitle = UILabel()
    private let playIcon = UIImageView(image: UIImage(systemName: "play.fill"))
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        self.backgroundColor = .clear
        self.selectionStyle = .none
        self.card.layer.cornerRadius = SkygramVisualStyle.atLaunch == .nothing ? 6 : 20
        self.card.clipsToBounds = true
        self.contentView.addSubview(self.card)
        self.symbol.contentMode = .scaleAspectFit
        self.playIcon.contentMode = .scaleAspectFit
        self.title.font = .systemFont(ofSize: 20, weight: .bold)
        self.subtitle.font = .systemFont(ofSize: 13)
        self.subtitle.numberOfLines = 2
        for view: UIView in [self.symbol, self.title, self.subtitle, self.playIcon] { self.card.addSubview(view) }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() {
        super.layoutSubviews()
        self.card.frame = self.contentView.bounds.insetBy(dx: 16, dy: 5)
        self.symbol.frame = CGRect(x: 18, y: 22, width: 36, height: 36)
        self.title.frame = CGRect(x: 68, y: 17, width: max(0, self.card.bounds.width - 116), height: 25)
        self.subtitle.frame = CGRect(x: 68, y: 46, width: max(0, self.card.bounds.width - 116), height: 36)
        self.playIcon.frame = CGRect(x: max(0, self.card.bounds.width - 40), y: 32, width: 18, height: 22)
    }
    func configure(theme: PresentationTheme, russian: Bool, loading: Bool) {
        let accent = theme.list.itemAccentColor
        self.card.backgroundColor = accent.withAlphaComponent(theme.overallDarkAppearance ? 0.24 : 0.14)
        self.symbol.tintColor = accent
        self.playIcon.tintColor = accent
        self.title.textColor = theme.list.itemPrimaryTextColor
        self.subtitle.textColor = theme.list.itemSecondaryTextColor
        self.title.text = russian ? "Моя волна" : "My Wave"
        self.subtitle.text = loading ? (russian ? "Подбираем музыку…" : "Finding music…") : (russian ? "Музыка по вашим лайкам" : "Music based on your favorites")
        self.accessibilityLabel = "\(self.title.text ?? ""), \(self.subtitle.text ?? "")"
        self.accessibilityTraits = .button
    }
}

/// Native V.Music browser; playback opens Skygram's existing full-screen music player.
final class SkygramMusicController: ViewController, UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate {
    private let context: AccountContext
    private let service: SkygramVMusicService
    private let russian: Bool
    private let searchBar = UISearchBar()
    private let heading = UILabel()
    private let accountButton = UIButton(type: .system)
    private let sections = UISegmentedControl(items: [])
    private let searchSources = UISegmentedControl(items: ["YouTube", "SoundCloud"])
    private let table = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()
    private let miniPlayer = UIView()
    private let miniTitle = UIButton(type: .system)
    private let miniPlay = UIButton(type: .system)
    private var tracks: [SkygramVMusicTrack] = []
    private var task: URLSessionDataTask?
    private var delayedSearch: DispatchWorkItem?
    private var searchGeneration = 0
    private var observer: NSObjectProtocol?
    private var isSearching = false
    private var searchError = false
    private var lastAccountError = false
    private var lastDownloadError = false
    private var selectedPlaylist: SkygramVMusicPlaylist?
    private var showingAllPlaylists = false
    private var waveLoading = false
    private var layout: ContainerViewLayout?

    init(context: AccountContext) {
        self.context = context
        self.service = SkygramVMusicService(context: context)
        let data = context.sharedContext.currentPresentationData.with { $0 }
        self.russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        super.init(navigationBarPresentationData: nil)
        self.title = self.russian ? "Музыка" : "Music"
        self.tabBarItem.title = self.title
        self.tabBarItem.image = UIImage(systemName: "music.note")?.withRenderingMode(.alwaysTemplate)
        self.tabBarItem.selectedImage = UIImage(systemName: "music.note")?.withRenderingMode(.alwaysTemplate)
        self.statusBar.statusBarStyle = data.theme.rootController.statusBarStyle.style
    }
    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit {
        self.task?.cancel()
        self.delayedSearch?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        let data = self.context.sharedContext.currentPresentationData.with { $0 }
        let theme = data.theme
        self.displayNode.backgroundColor = theme.list.plainBackgroundColor
        self.heading.text = self.title
        self.heading.font = .systemFont(ofSize: 28, weight: .bold)
        self.heading.textColor = theme.list.itemPrimaryTextColor
        self.displayNode.view.addSubview(self.heading)
        self.searchBar.placeholder = self.russian ? "Поиск в V.Music" : "Search V.Music"
        self.searchBar.searchBarStyle = .minimal
        self.searchBar.delegate = self
        self.displayNode.view.addSubview(self.searchBar)
        self.accountButton.addTarget(self, action: #selector(self.accountPressed), for: .touchUpInside)
        self.accountButton.tintColor = theme.list.itemAccentColor
        self.displayNode.view.addSubview(self.accountButton)
        self.sections.insertSegment(withTitle: self.russian ? "Главная" : "Home", at: 0, animated: false)
        self.sections.insertSegment(withTitle: self.russian ? "Поиск" : "Search", at: 1, animated: false)
        self.sections.insertSegment(withTitle: self.russian ? "Избранное" : "Favorites", at: 2, animated: false)
        self.sections.selectedSegmentIndex = 0
        self.sections.addTarget(self, action: #selector(self.changeSection), for: .valueChanged)
        self.displayNode.view.addSubview(self.sections)
        self.searchSources.selectedSegmentIndex = 0
        self.searchSources.addTarget(self, action: #selector(self.changeSearchSource), for: .valueChanged)
        self.displayNode.view.addSubview(self.searchSources)
        self.table.backgroundColor = .clear
        self.table.separatorStyle = .singleLine
        self.table.dataSource = self
        self.table.delegate = self
        self.table.keyboardDismissMode = .onDrag
        self.table.rowHeight = 68
        self.table.register(SkygramMusicTrackCell.self, forCellReuseIdentifier: "track")
        self.table.register(SkygramMusicWaveCell.self, forCellReuseIdentifier: "wave")
        self.table.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(self.trackLongPressed(_:))))
        self.displayNode.view.addSubview(self.table)
        self.emptyLabel.textAlignment = .center
        self.emptyLabel.numberOfLines = 0
        self.emptyLabel.textColor = theme.list.itemSecondaryTextColor
        self.emptyLabel.isUserInteractionEnabled = false
        self.displayNode.view.addSubview(self.emptyLabel)
        self.miniPlayer.backgroundColor = theme.list.itemBlocksBackgroundColor
        self.miniPlayer.layer.cornerRadius = SkygramVisualStyle.atLaunch == .nothing ? 6 : 16
        self.miniTitle.tintColor = theme.list.itemPrimaryTextColor
        self.miniPlay.tintColor = theme.list.itemAccentColor
        self.miniTitle.contentHorizontalAlignment = .left
        self.miniTitle.titleLabel?.lineBreakMode = .byTruncatingTail
        self.miniTitle.addTarget(self, action: #selector(self.openPlayer), for: .touchUpInside)
        self.miniPlay.addTarget(self, action: #selector(self.togglePlayback), for: .touchUpInside)
        self.miniPlayer.addSubview(self.miniTitle)
        self.miniPlayer.addSubview(self.miniPlay)
        self.displayNode.view.addSubview(self.miniPlayer)
        self.observer = NotificationCenter.default.addObserver(forName: SkygramVMusicService.didChange, object: self.service, queue: .main, using: { [weak self] _ in self?.refresh() })
        self.displayNodeDidLoad()
        self.refresh()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.layout = layout
        let width = layout.size.width
        let top = layout.safeInsets.top
        let bottom = max(layout.intrinsicInsets.bottom, layout.inputHeight ?? 0)
        self.heading.frame = CGRect(x: 16, y: top + 3, width: max(0, width - 144), height: 44)
        self.accountButton.frame = CGRect(x: max(0, width - 130), y: top + 3, width: 114, height: 44)
        self.searchBar.frame = CGRect(x: 8, y: top + 48, width: max(0, width - 16), height: 48)
        self.sections.frame = CGRect(x: 16, y: top + 100, width: max(0, width - 32), height: 32)
        let showSources = self.sections.selectedSegmentIndex == 1 && self.selectedPlaylist == nil
        self.searchSources.isHidden = !showSources
        self.searchSources.frame = CGRect(x: 16, y: top + 140, width: max(0, width - 32), height: 28)
        let contentTop = top + (showSources ? 176 : 140)
        let showPlayer = self.service.current != nil
        let miniHeight: CGFloat = showPlayer ? 64 : 0
        let contentBottom = max(contentTop, layout.size.height - bottom - miniHeight)
        self.table.frame = CGRect(x: 0, y: contentTop, width: width, height: max(0, contentBottom - contentTop))
        self.emptyLabel.frame = self.table.frame.insetBy(dx: 30, dy: 20)
        self.miniPlayer.isHidden = !showPlayer
        self.miniPlayer.frame = CGRect(x: 8, y: layout.size.height - bottom - 60, width: max(0, width - 16), height: 56)
        self.miniTitle.frame = CGRect(x: 14, y: 0, width: max(0, self.miniPlayer.bounds.width - 72), height: 56)
        self.miniPlay.frame = CGRect(x: max(0, self.miniPlayer.bounds.width - 56), y: 6, width: 44, height: 44)
    }

    private var displayed: [SkygramVMusicTrack] {
        if let selectedPlaylist { return selectedPlaylist.tracks }
        return self.sections.selectedSegmentIndex == 2 ? self.service.favorites : self.tracks
    }
    private var isHome: Bool { self.sections.selectedSegmentIndex == 0 && self.selectedPlaylist == nil }
    private func refresh() {
        guard self.isNodeLoaded else { return }
        self.table.reloadData()
        let query = self.searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let message: String
        if self.selectedPlaylist != nil {
            message = self.russian ? "В этом плейлисте пока нет треков." : "This playlist is empty."
        } else if self.sections.selectedSegmentIndex == 2 {
            if self.service.accountLoading { message = self.russian ? "Загрузка избранного…" : "Loading favorites…" }
            else if self.service.hasSession && self.service.accountName == nil { message = self.russian ? "Не удалось загрузить аккаунт V.Music. Нажмите на значок профиля, чтобы повторить." : "Could not load V.Music account. Tap the profile icon to retry." }
            else if self.service.accountName != nil { message = self.russian ? "Здесь появятся треки из избранного V.Music." : "Your V.Music favorites appear here." }
            else { message = self.russian ? "Здесь будут понравившиеся треки. Список хранится на этом устройстве." : "Liked tracks appear here and are stored on this device." }
        }
        else if self.isSearching { message = self.russian ? "Поиск…" : "Searching…" }
        else if self.searchError { message = self.russian ? "Не удалось выполнить поиск. Попробуйте ещё раз." : "Search failed. Please try again." }
        else if query.isEmpty { message = self.russian ? "Найдите музыку в V.Music" : "Search for music in V.Music" }
        else { message = self.russian ? "Ничего не найдено" : "No results" }
        self.emptyLabel.text = message
        self.emptyLabel.isHidden = self.isHome || self.selectedPlaylist != nil || !self.displayed.isEmpty
        self.accountButton.setImage(UIImage(systemName: self.service.accountName == nil ? "person.crop.circle" : "person.crop.circle.fill.badge.checkmark"), for: .normal)
        self.accountButton.setTitle(self.service.accountName.map { " @\($0)" } ?? (self.russian ? " Войти" : " Sign in"), for: .normal)
        self.accountButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        self.accountButton.titleLabel?.lineBreakMode = .byTruncatingTail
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
        if let track = self.service.current {
            self.miniTitle.setTitle("\(track.title) — \(track.artist)", for: .normal)
            let icon = self.service.isLoading || self.service.player.rate > 0 ? "pause.fill" : "play.fill"
            self.miniPlay.setImage(UIImage(systemName: icon), for: .normal)
            self.miniPlay.accessibilityLabel = self.service.isLoading || self.service.player.rate > 0 ? (self.russian ? "Пауза" : "Pause") : (self.russian ? "Воспроизвести" : "Play")
        }
        if let layout = self.layout { self.containerLayoutUpdated(layout, transition: .immediate) }
    }

    @objc private func changeSection() {
        self.selectedPlaylist = nil
        self.showingAllPlaylists = false
        if self.sections.selectedSegmentIndex == 1 { self.searchBar.becomeFirstResponder() }
        else { self.searchBar.resignFirstResponder() }
        self.refresh()
    }
    @objc private func changeSearchSource() {
        let query = self.searchBar.text ?? ""
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { self.refresh(); self.searchBar.becomeFirstResponder() }
        else { self.searchBar(self.searchBar, textDidChange: query) }
    }
    @objc private func togglePlayback() { self.service.toggle() }
    @objc private func accountPressed() {
        let title = self.service.accountName.map { "V.Music · @\($0)" } ?? "V.Music"
        let message = self.service.accountError ? (self.russian ? "Не удалось связаться с аккаунтом." : "Could not reach the account.") : nil
        let alert = UIAlertController(title: title, message: message, preferredStyle: .actionSheet)
        if self.service.hasSession {
            alert.addAction(UIAlertAction(title: self.russian ? "Обновить избранное" : "Refresh favorites", style: .default, handler: { [weak self] _ in self?.service.refreshAccount() }))
            alert.addAction(UIAlertAction(title: self.russian ? "Выйти" : "Sign out", style: .destructive, handler: { [weak self] _ in self?.service.logout() }))
        } else {
            alert.addAction(UIAlertAction(title: self.russian ? "Войти" : "Sign in", style: .default, handler: { [weak self] _ in self?.showLogin() }))
        }
        alert.addAction(UIAlertAction(title: self.russian ? "Очистить кэш музыки" : "Clear music cache", style: .destructive, handler: { [weak self] _ in self?.service.clearCache() }))
        alert.addAction(UIAlertAction(title: self.russian ? "Отмена" : "Cancel", style: .cancel))
        alert.popoverPresentationController?.sourceView = self.accountButton
        alert.popoverPresentationController?.sourceRect = self.accountButton.bounds
        self.context.sharedContext.mainWindow?.presentNative(alert)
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
        let generation = self.searchGeneration
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        self.tracks = []
        self.searchError = false
        self.isSearching = !query.isEmpty
        self.sections.selectedSegmentIndex = query.isEmpty ? 0 : 1
        self.selectedPlaylist = nil
        self.showingAllPlaylists = false
        self.refresh()
        guard !query.isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, generation == self.searchGeneration else { return }
            let source: SkygramMusicSearchSource = self.searchSources.selectedSegmentIndex == 1 ? .soundCloud : .youtube
            self.task = self.service.search(query, source: source) { [weak self] result in
                guard let self, generation == self.searchGeneration else { return }
                self.isSearching = false
                switch result { case let .success(items): self.tracks = items; case .failure: self.searchError = true }
                self.refresh()
            }
        }
        self.delayedSearch = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }
    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) { searchBar.resignFirstResponder() }
    func numberOfSections(in tableView: UITableView) -> Int { return self.isHome && !self.showingAllPlaylists ? 2 : 1 }
    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return self.isHome && !self.showingAllPlaylists && indexPath.section == 0 ? 108 : 68
    }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if self.isHome {
            if self.showingAllPlaylists { return 1 + self.service.playlists.count }
            return section == 0 ? 1 : max(1, min(4, self.service.playlists.count)) + (self.service.playlists.count > 4 ? 1 : 0)
        }
        return self.selectedPlaylist != nil ? 1 + max(1, self.displayed.count) : self.displayed.count
    }
    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if let selectedPlaylist { return selectedPlaylist.name }
        guard self.isHome else { return nil }
        if self.showingAllPlaylists { return self.russian ? "Все плейлисты" : "All playlists" }
        return section == 0 ? (self.russian ? "ДЛЯ ВАС" : "FOR YOU") : (self.russian ? "ПЛЕЙЛИСТЫ" : "PLAYLISTS")
    }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if self.isHome && !self.showingAllPlaylists && indexPath.section == 0 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "wave", for: indexPath) as! SkygramMusicWaveCell
            cell.configure(theme: self.context.sharedContext.currentPresentationData.with { $0 }.theme, russian: self.russian, loading: self.waveLoading)
            return cell
        }
        if (self.selectedPlaylist != nil || self.showingAllPlaylists) && indexPath.row == 0 {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            let theme = self.context.sharedContext.currentPresentationData.with { $0 }.theme
            cell.backgroundColor = theme.list.itemBlocksBackgroundColor
            cell.textLabel?.textColor = theme.list.itemAccentColor
            cell.textLabel?.text = self.russian ? "‹ Назад" : "‹ Back"
            return cell
        }
        if self.selectedPlaylist != nil && self.displayed.isEmpty {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            let theme = self.context.sharedContext.currentPresentationData.with { $0 }.theme
            cell.backgroundColor = theme.list.itemBlocksBackgroundColor
            cell.textLabel?.textColor = theme.list.itemSecondaryTextColor
            cell.textLabel?.text = self.russian ? "В этом плейлисте пока нет треков" : "This playlist is empty"
            cell.selectionStyle = .none
            return cell
        }
        if self.isHome {
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
            let theme = self.context.sharedContext.currentPresentationData.with { $0 }.theme
            cell.backgroundColor = theme.list.itemBlocksBackgroundColor
            cell.textLabel?.textColor = theme.list.itemPrimaryTextColor
            cell.detailTextLabel?.textColor = theme.list.itemSecondaryTextColor
            cell.imageView?.tintColor = theme.list.itemAccentColor
            cell.accessoryType = .disclosureIndicator
            if !self.showingAllPlaylists && indexPath.section == 0 {
                cell.imageView?.image = UIImage(systemName: "waveform.circle.fill")
                cell.textLabel?.text = self.russian ? "Моя волна" : "My Wave"
                cell.detailTextLabel?.text = self.waveLoading ? (self.russian ? "Подбираем музыку…" : "Finding music…") : (self.russian ? "Подборка по вашим лайкам" : "Based on your favorites")
            } else if self.service.playlists.isEmpty {
                cell.imageView?.image = UIImage(systemName: "music.note.list")
                cell.textLabel?.text = self.service.hasSession ? (self.russian ? "Плейлистов пока нет" : "No playlists yet") : (self.russian ? "Войдите в V.Music" : "Sign in to V.Music")
                cell.detailTextLabel?.text = self.russian ? "Плейлисты из вашего аккаунта" : "Playlists from your account"
                cell.accessoryType = .none
                cell.selectionStyle = .none
            } else if !self.showingAllPlaylists && indexPath.row == 4 {
                cell.textLabel?.text = self.russian ? "Все плейлисты" : "All playlists"
                cell.imageView?.image = UIImage(systemName: "square.grid.2x2")
            } else {
                let playlist = self.service.playlists[indexPath.row - (self.showingAllPlaylists ? 1 : 0)]
                cell.imageView?.image = UIImage(systemName: "music.note.list")
                cell.textLabel?.text = playlist.name
                cell.detailTextLabel?.text = "\(playlist.tracks.count) \(self.russian ? "треков" : "tracks")"
            }
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "track", for: indexPath) as! SkygramMusicTrackCell
        let track = self.displayed[indexPath.row - (self.selectedPlaylist != nil ? 1 : 0)]
        let theme = self.context.sharedContext.currentPresentationData.with { $0 }.theme
        cell.backgroundColor = theme.list.itemBlocksBackgroundColor
        cell.textLabel?.text = track.title
        cell.textLabel?.textColor = theme.list.itemPrimaryTextColor
        cell.detailTextLabel?.text = track.artist + (self.service.cachedURL(for: track) == nil ? "" : "  ·  ↓")
        cell.detailTextLabel?.textColor = theme.list.itemSecondaryTextColor
        cell.setArtwork(track, tint: theme.list.itemAccentColor, background: theme.list.itemHighlightedBackgroundColor)
        cell.heart.tintColor = theme.list.itemAccentColor
        let liked = self.service.isFavorite(track)
        cell.heart.setImage(UIImage(systemName: liked ? "heart.fill" : "heart"), for: .normal)
        cell.heart.isEnabled = !self.service.favoriteBusy && (!self.service.hasSession || self.service.accountName != nil)
        cell.heart.accessibilityLabel = liked ? (self.russian ? "Убрать из избранного" : "Remove from favorites") : (self.russian ? "В избранное" : "Add to favorites")
        cell.toggle = { [weak self] in self?.service.toggleFavorite(track) }
        return cell
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if (self.selectedPlaylist != nil || self.showingAllPlaylists) && indexPath.row == 0 {
            if self.selectedPlaylist != nil { self.selectedPlaylist = nil } else { self.showingAllPlaylists = false }
            self.refresh()
            return
        }
        if self.isHome {
            if !self.showingAllPlaylists && indexPath.section == 0 { self.playWave(); return }
            if self.service.playlists.isEmpty { if !self.service.hasSession { self.showLogin() }; return }
            if !self.showingAllPlaylists && indexPath.row == 4 { self.showingAllPlaylists = true; self.refresh(); return }
            let index = indexPath.row - (self.showingAllPlaylists ? 1 : 0)
            guard self.service.playlists.indices.contains(index) else { return }
            self.selectedPlaylist = self.service.playlists[index]
            self.refresh()
            return
        }
        let queue = self.displayed
        let index = indexPath.row - (self.selectedPlaylist != nil ? 1 : 0)
        guard queue.indices.contains(index) else { return }
        guard queue[index].streamId != nil else {
            self.showError(self.russian ? "Для этого трека Spotify воспроизведение пока недоступно." : "Playback for this Spotify track is not available yet.")
            return
        }
        self.searchBar.resignFirstResponder()
        self.service.play(queue, at: index)
        self.openPlayer()
    }

    @objc private func trackLongPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, !self.isHome, let indexPath = self.table.indexPathForRow(at: gesture.location(in: self.table)) else { return }
        let index = indexPath.row - (self.selectedPlaylist != nil ? 1 : 0)
        guard self.displayed.indices.contains(index) else { return }
        let track = self.displayed[index]
        let alert = UIAlertController(title: track.title, message: track.artist, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: self.russian ? "Скачать в кэш" : "Download to cache", style: .default, handler: { [weak self] _ in
            guard let self else { return }
            self.service.download(track) { [weak self] url in
                guard let self else { return }
                if url == nil { self.showError(self.russian ? "Не удалось скачать трек." : "Could not download the track.") }
                else { self.refresh() }
            }
        }))
        if self.service.isFavorite(track) {
            alert.addAction(UIAlertAction(title: self.russian ? "Добавить в музыку Telegram" : "Add to Telegram music", style: .default, handler: { [weak self] _ in
                self?.service.downloadAndSaveToTelegram(track)
            }))
        }
        alert.addAction(UIAlertAction(title: self.russian ? "Отмена" : "Cancel", style: .cancel))
        alert.popoverPresentationController?.sourceView = self.table
        alert.popoverPresentationController?.sourceRect = self.table.rectForRow(at: indexPath)
        self.context.sharedContext.mainWindow?.presentNative(alert)
    }

    private func playWave() {
        guard !self.waveLoading else { return }
        self.waveLoading = true
        self.refresh()
        let artist = self.service.favorites.shuffled().first(where: { !$0.artist.isEmpty })?.artist
        let query = artist.map { "\($0) mix" } ?? (self.russian ? "популярная музыка" : "popular music")
        let _ = self.service.search(query) { [weak self] result in
            guard let self else { return }
            self.waveLoading = false
            self.refresh()
            guard case let .success(tracks) = result, !tracks.isEmpty else {
                self.showError(self.russian ? "Не удалось составить подборку." : "Could not load your mix.")
                return
            }
            self.service.play(tracks, at: 0)
            self.openPlayer()
        }
    }
}
