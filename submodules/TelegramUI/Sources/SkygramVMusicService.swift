import SGSimpleSettings
import Foundation
import AVFoundation
import SwiftSignalKit
import AccountContext
import TelegramAudio
import Security
import TelegramCore
import LocalMediaResources

struct SkygramVMusicTrack: Codable, Equatable {
    let videoId: String
    let provider: String?
    let title: String
    let artist: String
    let length: Double
    let image: String?
    let album: String?
    let live: Bool?

    private enum CodingKeys: String, CodingKey {
        case videoId, provider, title, artist, length, image, album, live
    }

    init(videoId: String, provider: String?, title: String, artist: String, length: Double, image: String?, album: String?, live: Bool?) {
        self.videoId = videoId
        self.provider = provider
        self.title = title
        self.artist = artist
        self.length = length.isFinite ? min(max(0, length), Double(Int32.max)) : 0
        self.image = image
        self.album = album
        self.live = live
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            videoId: container.decode(String.self, forKey: .videoId),
            provider: container.decodeIfPresent(String.self, forKey: .provider),
            title: container.decode(String.self, forKey: .title),
            artist: container.decode(String.self, forKey: .artist),
            length: container.decode(Double.self, forKey: .length),
            image: container.decodeIfPresent(String.self, forKey: .image),
            album: container.decodeIfPresent(String.self, forKey: .album),
            live: container.decodeIfPresent(Bool.self, forKey: .live)
        )
    }

    var key: String { "\(provider ?? "yt"):\(videoId)" }
    var streamId: String? {
        switch provider ?? "yt" {
        case "yt":
            let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
            guard videoId.count == 11, videoId.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
            return videoId
        case "sc":
            guard !videoId.isEmpty, videoId.count <= 16, videoId.unicodeScalars.allSatisfy({ (48 ... 57).contains($0.value) }) else { return nil }
            return "sc-" + videoId
        default:
            return nil
        }
    }
}

private struct SkygramVMusicSearchResponse: Decodable { let items: [SkygramVMusicTrack] }
private struct SkygramSoundCloudResponse: Decodable {
    struct Entry: Decodable {
        struct Thumbnail: Decodable { let id: String?; let url: String? }
        let id: String?
        let title: String?
        let artist: String?
        let uploader: String?
        let duration: Double?
        let thumbnail: String?
        let thumbnails: [Thumbnail]?
        var track: SkygramVMusicTrack? {
            guard let id, let title, !title.isEmpty else { return nil }
            let image = thumbnail ?? thumbnails?.first(where: { $0.id == "t300x300" })?.url ?? thumbnails?.last?.url
            let result = SkygramVMusicTrack(videoId: id, provider: "sc", title: title, artist: artist ?? uploader ?? "SoundCloud", length: duration ?? 0, image: image, album: nil, live: false)
            return result.streamId == nil ? nil : result
        }
    }
    let entries: [Entry]
}
enum SkygramMusicSearchSource { case youtube, soundCloud }
private struct SkygramVMusicResolved: Decodable { let path: String; let hls: Bool }
struct SkygramVMusicPlaylist: Codable, Equatable {
    var id: String
    var name: String
    var tracks: [SkygramVMusicTrack]
}
private struct SkygramVMusicAccount: Decodable {
    struct User: Decodable { let id: String; let username: String }
    struct Profile: Decodable { let liked: [SkygramVMusicTrack]?; let playlists: [SkygramVMusicPlaylist]? }
    let user: User
    let profile: Profile
    let token: String?
}

private enum SkygramVMusicKeychain {
    static func query(_ account: String) -> [String: Any] {
        return [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Skygram.VMusic", kSecAttrAccount as String: account]
    }
    static func read(_ account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func save(_ token: String, account: String) -> Bool {
        let q = query(account)
        let data = Data(token.utf8)
        let status = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var item = q
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
    static func remove(_ account: String) { let _ = SecItemDelete(query(account) as CFDictionary) }
}

/// One V.Music player per Telegram account. Its URLs are always resolved through the configured service.
final class SkygramVMusicService: NSObject {
    static let didChange = Notification.Name("Skygram.VMusic.didChange")
    let player = AVPlayer()
    let context: AccountContext
    private(set) lazy var panelSource = SkygramMusicPanelSource(service: self)
    private(set) var panelSeekId = 0
    private var panelVisible = false
    private let telegramPlayback = MetaDisposable()
    private let activeAccount = MetaDisposable()
    private let session: URLSession
    private let favoritesKey: String
    private let historyKey: String
    private let playlistsKey: String
    private let keychainAccount: String
    private var authToken: String?
    private var audioSession: Disposable?
    private var endObserver: NSObjectProtocol?
    private var statusObserver: NSKeyValueObservation?
    private var playbackObserver: NSKeyValueObservation?
    private var wantsPlayback = false
    private var sessionGeneration = 0
    private var generation = 0
    private var resolveTask: URLSessionDataTask?
    private let accountRemovalDisposable = MetaDisposable()
    private let uploadDisposables = DisposableSet()
    // Serialize cache deletion with the generation check and final move on the URL session queue.
    private let cacheLock = NSLock()
    private var cacheGeneration = 0
    private var cacheRequests: [String: [(URL?) -> Void]] = [:]
    private var uploadingTracks: Set<String> = []
    private(set) var downloadError = false
    private(set) var queue: [SkygramVMusicTrack] = []
    private(set) var index: Int?
    private(set) var favorites: [SkygramVMusicTrack]
    private(set) var history: [SkygramVMusicTrack] = []
    private var serverPlaylists: [SkygramVMusicPlaylist] = []
    private(set) var localPlaylists: [SkygramVMusicPlaylist] = []
    var playlists: [SkygramVMusicPlaylist] { self.serverPlaylists + self.localPlaylists }
    private(set) var accountName: String?
    private(set) var accountError = false
    private(set) var accountLoading = false
    private(set) var favoriteBusy = false
    var hasSession: Bool { return authToken != nil }
    /// Account-local preference; missing values retain automatic uploads.
    var automaticTelegramUpload: Bool {
        get { SkygramMusicPreferences.uploadsLikes(account: context.account.id.int64) }
        set {
            SkygramMusicPreferences.setUploadsLikes(newValue, account: context.account.id.int64)
            changed()
        }
    }
    private(set) var error: String?
    private(set) var isLoading = false
    var shuffle = false
    /// 0: off, 1: queue, 2: current track.
    var repeatMode = 0

    var current: SkygramVMusicTrack? {
        guard let index, queue.indices.contains(index) else { return nil }
        return queue[index]
    }

    var isPlaying: Bool {
        return self.player.timeControlStatus == .playing
    }

    private static var sharedServices: [Int64: SkygramVMusicService] = [:]

    static func shared(context: AccountContext) -> SkygramVMusicService {
        let accountId = context.account.id
        let id = accountId.int64
        if let existing = sharedServices[id] {
            return existing
        }
        let service = SkygramVMusicService(context: context)
        sharedServices[id] = service
        service.accountRemovalDisposable.set((context.sharedContext.accountManager.accountRecords()
        |> filter { view in
            guard let record = view.records.first(where: { $0.id == accountId }) else { return true }
            return record.attributes.contains { attribute in
                if case .loggedOut = attribute { return true }
                return false
            }
        }
        |> take(1)
        |> deliverOnMainQueue).start(next: { [weak service] _ in
            guard let service, sharedServices[id] === service else { return }
            sharedServices.removeValue(forKey: id)
            service.closePanel()
        }))
        return service
    }

    init(context: AccountContext) {
        self.context = context
        let favoritesKey = "skygram.vmusic.favorites.v1.\(context.account.id.int64)"
        self.favoritesKey = favoritesKey
        self.historyKey = "skygram.vmusic.history.v1.\(context.account.id.int64)"
        self.playlistsKey = "skygram.vmusic.playlists.v1.\(context.account.id.int64)"
        self.keychainAccount = "\(context.account.id.int64)"
        self.authToken = SkygramVMusicKeychain.read("\(context.account.id.int64)")
        self.favorites = UserDefaults.standard.data(forKey: favoritesKey).flatMap { try? JSONDecoder().decode([SkygramVMusicTrack].self, from: $0) } ?? []
        self.history = UserDefaults.standard.data(forKey: historyKey).flatMap { try? JSONDecoder().decode([SkygramVMusicTrack].self, from: $0) } ?? []
        self.localPlaylists = UserDefaults.standard.data(forKey: playlistsKey).flatMap { try? JSONDecoder().decode([SkygramVMusicPlaylist].self, from: $0) } ?? []
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 25.0
        self.session = URLSession(configuration: config)
        super.init()
        // Yield the common header and audio session to Telegram music and voice messages.
        self.telegramPlayback.set((context.sharedContext.mediaManager.globalMediaPlayerState
        |> deliverOnMainQueue).start(next: { [weak self] value in
            guard let self, self.panelVisible, let (_, state, _) = value, case let .state(item) = state else { return }
            if case .playing = item.status.status {
                self.closePanel()
            }
        }))
        self.playbackObserver = self.player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.changed() }
        }
        // A stream belongs to its account: leave it when another account becomes primary.
        let accountId = context.account.id
        self.activeAccount.set((context.sharedContext.activeAccountContexts
        |> deliverOnMainQueue).start(next: { [weak self] primary, _, _ in
            guard let self, self.panelVisible, let primary, primary.account.id != accountId else { return }
            self.closePanel()
        }))
        self.endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main, using: { [weak self] notification in
            guard let self, notification.object as? AVPlayerItem === self.player.currentItem else { return }
            if self.repeatMode == 2 { self.seek(0); self.resume() } else { self.next() }
        })
        if self.authToken != nil { self.refreshAccount() }
    }

    deinit {
        self.resolveTask?.cancel()
        self.statusObserver?.invalidate()
        self.playbackObserver?.invalidate()
        self.player.pause()
        self.audioSession?.dispose()
        self.telegramPlayback.dispose()
        self.activeAccount.dispose()
        self.accountRemovalDisposable.dispose()
        self.uploadDisposables.dispose()
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        self.session.invalidateAndCancel()
    }

    private func changed() {
        panelSource.update(context: context, visible: panelVisible)
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    func closePanel() {
        panelVisible = false
        generation += 1
        resolveTask?.cancel()
        statusObserver?.invalidate()
        isLoading = false
        index = nil
        queue = []
        player.replaceCurrentItem(with: nil)
        pause()
    }
    func isFavorite(_ track: SkygramVMusicTrack) -> Bool { favorites.contains { $0.key == track.key } }
    func toggleFavorite(_ track: SkygramVMusicTrack) {
        if let token = authToken {
            guard accountName != nil, !favoriteBusy else { return }
            let remove = isFavorite(track)
            guard let encoded = try? JSONEncoder().encode(track), let object = try? JSONSerialization.jsonObject(with: encoded) else { return }
            let changes: [String: Any] = remove ? ["remove": [track.key]] : ["add": [object]]
            favoriteBusy = true
            changed()
            request(path: "/v2/profile", body: ["liked": changes], token: token) { [weak self] result in
                guard let self, self.authToken == token else { return }
                self.favoriteBusy = false
                if case let .success(data) = result, let account = try? JSONDecoder().decode(SkygramVMusicAccount.self, from: data) {
                    self.accountName = account.user.username
                    self.favorites = Array((account.profile.liked ?? []).reversed())
                    self.serverPlaylists = account.profile.playlists ?? []
                    self.accountError = false
                    if !remove, self.isFavorite(track) { self.downloadAndSaveToTelegram(track, automatic: true) }
                } else { self.accountError = true }
                self.changed()
            }
            return
        }
        if isFavorite(track) { favorites.removeAll { $0.key == track.key } }
        else { favorites.insert(track, at: 0); downloadAndSaveToTelegram(track, automatic: true) }
        if let data = try? JSONEncoder().encode(favorites) { UserDefaults.standard.set(data, forKey: favoritesKey) }
        changed()
    }

    private func request(path: String, body: [String: Any]?, token: String?, completion: @escaping (Result<Data, Error>) -> Void) {
        guard let url = URL(string: "https://vmusic.space" + path) else { completion(.failure(URLError(.badURL))); return }
        var request = URLRequest(url: url)
        request.setValue("ios", forHTTPHeaderField: "X-VMusic-Client")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        session.dataTask(with: request) { data, response, error in
            let result: Result<Data, Error>
            if let error { result = .failure(error) }
            else if let response = response as? HTTPURLResponse, (200 ..< 300).contains(response.statusCode), let data { result = .success(data) }
            else { result = .failure(URLError(.badServerResponse)) }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    func login(username: String, password: String, completion: @escaping (Bool) -> Void) {
        guard !accountLoading else { return }
        accountLoading = true
        changed()
        request(path: "/v2/login", body: ["login": username, "password": password], token: nil) { [weak self] result in
            guard let self else { completion(false); return }
            self.accountLoading = false
            guard case let .success(data) = result, let account = try? JSONDecoder().decode(SkygramVMusicAccount.self, from: data),
                  let token = account.token, SkygramVMusicKeychain.save(token, account: self.keychainAccount) else {
                self.changed(); completion(false); return
            }
            self.authToken = token
            self.accountName = account.user.username
            self.favorites = Array((account.profile.liked ?? []).reversed())
            self.serverPlaylists = account.profile.playlists ?? []
            self.accountError = false
            self.changed()
            completion(true)
        }
    }

    func refreshAccount() {
        guard let token = authToken, !accountLoading else { return }
        accountLoading = true
        changed()
        request(path: "/v2/account", body: nil, token: token) { [weak self] result in
            guard let self, self.authToken == token else { return }
            self.accountLoading = false
            if case let .success(data) = result, let account = try? JSONDecoder().decode(SkygramVMusicAccount.self, from: data) {
                self.accountName = account.user.username
                self.favorites = Array((account.profile.liked ?? []).reversed())
                self.serverPlaylists = account.profile.playlists ?? []
                self.accountError = false
            } else { self.accountError = true }
            self.changed()
        }
    }

    func logout() {
        guard let token = authToken else { return }
        authToken = nil
        accountName = nil
        serverPlaylists = []
        accountLoading = false
        accountError = false
        favoriteBusy = false
        SkygramVMusicKeychain.remove(keychainAccount)
        favorites = UserDefaults.standard.data(forKey: favoritesKey).flatMap { try? JSONDecoder().decode([SkygramVMusicTrack].self, from: $0) } ?? []
        request(path: "/v2/logout", body: [:], token: token) { _ in }
        changed()
    }

    @discardableResult
    func search(_ query: String, source: SkygramMusicSearchSource = .youtube, completion: @escaping (Result<[SkygramVMusicTrack], Error>) -> Void) -> URLSessionDataTask? {
        var components = URLComponents(string: source == .youtube ? "https://vmusic.space/v1/web/youtube" : "https://vmusic.space/v1/soundcloud")!
        components.queryItems = source == .youtube ? [URLQueryItem(name: "q", value: query), URLQueryItem(name: "kind", value: "music"), URLQueryItem(name: "lang", value: "ru")] : [URLQueryItem(name: "q", value: "scsearch18:" + String(query.prefix(220))), URLQueryItem(name: "flat", value: "1")]
        guard let url = components.url else { return nil }
        let task = session.dataTask(with: url) { data, response, error in
            let result: Result<[SkygramVMusicTrack], Error>
            do {
                if let error { throw error }
                guard let response = response as? HTTPURLResponse, (200 ..< 300).contains(response.statusCode), let data else { throw URLError(.badServerResponse) }
                if source == .youtube {
                    result = .success(try JSONDecoder().decode(SkygramVMusicSearchResponse.self, from: data).items.filter { $0.streamId != nil })
                } else {
                    result = .success(try JSONDecoder().decode(SkygramSoundCloudResponse.self, from: data).entries.compactMap(\.track))
                }
            } catch { result = .failure(error) }
            DispatchQueue.main.async { completion(result) }
        }
        task.resume()
        return task
    }

    func play(_ tracks: [SkygramVMusicTrack], at index: Int) {
        guard tracks.indices.contains(index), let streamId = tracks[index].streamId else { return }
        generation += 1
        let token = generation
        resolveTask?.cancel()
        error = nil
        pause()
        player.replaceCurrentItem(with: nil)
        statusObserver?.invalidate()
        panelVisible = true
        queue = tracks
        self.index = index
        self.recordInHistory(tracks[index])
        isLoading = true
        changed()
        if let localURL = cachedURL(for: tracks[index]) {
            let item = AVPlayerItem(url: localURL)
            player.replaceCurrentItem(with: item)
            statusObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
                DispatchQueue.main.async {
                    guard let self, token == self.generation else { return }
                    if item.status == .failed { self.isLoading = false; self.error = "playback"; self.changed() }
                    else if item.status == .readyToPlay { self.isLoading = false; self.changed() }
                }
            }
            resume()
            return
        }
        let live = tracks[index].live == true
        var components = URLComponents(string: "https://vmusic.space/v1/audio/resolve/\(streamId)")!
        components.queryItems = [URLQueryItem(name: "live", value: live ? "1" : "0"), URLQueryItem(name: "retry", value: "0")]
        guard let url = components.url else { return }
        resolveTask = session.dataTask(with: url) { [weak self] data, response, _ in
            DispatchQueue.main.async {
                guard let self, token == self.generation else { return }
                guard let response = response as? HTTPURLResponse, (200 ..< 300).contains(response.statusCode), let data,
                      let result = try? JSONDecoder().decode(SkygramVMusicResolved.self, from: data) else {
                    self.isLoading = false; self.error = "resolve"; self.changed(); return
                }
                let expected = "/v1/audio/\(result.hls ? "playlist" : "file")/\(streamId)" + (live ? "?live=1" : "")
                guard result.path == expected, let stream = URL(string: "https://vmusic.space" + expected) else {
                    self.isLoading = false; self.error = "resolve"; self.changed(); return
                }
                let item = AVPlayerItem(url: stream)
                self.player.replaceCurrentItem(with: item)
                self.statusObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
                    DispatchQueue.main.async {
                        guard let self, token == self.generation else { return }
                        if item.status == .failed { self.isLoading = false; self.error = "playback"; self.changed() }
                        else if item.status == .readyToPlay { self.isLoading = false; self.changed() }
                    }
                }
                self.resume()
            }
        }
        resolveTask?.resume()
    }

    func resume() {
        guard player.currentItem != nil else { return }
        wantsPlayback = true
        context.sharedContext.mediaManager.playlistControl(.playback(.pause), type: nil)
        if audioSession == nil {
            sessionGeneration += 1
            let token = sessionGeneration
            audioSession = context.sharedContext.mediaManager.audioSession.push(audioSessionType: .play(mixWithOthers: false), activate: { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self, self.wantsPlayback, self.sessionGeneration == token else { return }
                    self.player.play()
                    self.changed()
                }
            }, deactivate: { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self, self.sessionGeneration == token else { return }
                    self.pause()
                }
                return .complete()
            })
        } else { player.play() }
        changed()
    }
    func pause() { wantsPlayback = false; sessionGeneration += 1; player.pause(); audioSession?.dispose(); audioSession = nil; changed() }
    func toggle() {
        if isLoading {
            generation += 1
            resolveTask?.cancel()
            isLoading = false
            pause()
        } else if player.rate != 0 {
            pause()
        } else if player.currentItem == nil || player.currentItem?.status == .failed {
            if let index { play(queue, at: index) }
        } else {
            resume()
        }
    }
    func seek(_ seconds: Double) {
        guard seconds.isFinite else { return }
        panelSeekId += 1
        player.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600)) { [weak self] finished in
            if finished { DispatchQueue.main.async { self?.changed() } }
        }
        changed()
    }
    func next() {
        guard let index, !queue.isEmpty else { return }
        if shuffle {
            let candidates = queue.indices.filter { $0 != index && queue[$0].streamId != nil }
            if let next = candidates.randomElement() { play(queue, at: next); return }
        } else if let next = queue.indices.first(where: { $0 > index && queue[$0].streamId != nil }) {
            play(queue, at: next); return
        }
        if repeatMode == 1, let first = queue.indices.first(where: { queue[$0].streamId != nil }) { play(queue, at: first) }
        else { pause() }
    }
    func previous() {
        if player.currentTime().seconds > 3 { seek(0); return }
        guard let index, let previous = queue.indices.reversed().first(where: { $0 < index && queue[$0].streamId != nil }) else { seek(0); return }
        play(queue, at: previous)
    }
    func playShuffled(_ tracks: [SkygramVMusicTrack]) {
        let shuffled = tracks.shuffled()
        guard let index = shuffled.firstIndex(where: { $0.streamId != nil }) else { return }
        play(shuffled, at: index)
    }

    func enqueueNext(_ track: SkygramVMusicTrack) {
        guard track.streamId != nil else { return }
        if let index, queue.indices.contains(index) {
            queue.insert(track, at: min(queue.count, index + 1))
        } else {
            queue = [track]
            index = 0
        }
        changed()
    }

    func isLocalPlaylist(_ playlist: SkygramVMusicPlaylist) -> Bool {
        return playlist.id.hasPrefix("local-")
    }

    @discardableResult
    func createLocalPlaylist(name: String) -> SkygramVMusicPlaylist? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 120 else { return nil }
        let playlist = SkygramVMusicPlaylist(id: "local-" + UUID().uuidString, name: trimmed, tracks: [])
        self.localPlaylists.insert(playlist, at: 0)
        self.saveLocalPlaylists()
        self.changed()
        return playlist
    }

    func renameLocalPlaylist(_ id: String, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 120, let index = self.localPlaylists.firstIndex(where: { $0.id == id }) else { return }
        self.localPlaylists[index].name = trimmed
        self.saveLocalPlaylists()
        self.changed()
    }

    func deleteLocalPlaylist(_ id: String) {
        self.localPlaylists.removeAll { $0.id == id }
        self.saveLocalPlaylists()
        self.changed()
    }

    func add(_ track: SkygramVMusicTrack, toLocalPlaylist id: String) {
        guard let index = self.localPlaylists.firstIndex(where: { $0.id == id }) else { return }
        if !self.localPlaylists[index].tracks.contains(where: { $0.key == track.key }) {
            self.localPlaylists[index].tracks.append(track)
            self.saveLocalPlaylists()
            self.changed()
        }
    }

    func remove(_ track: SkygramVMusicTrack, fromLocalPlaylist id: String) {
        guard let index = self.localPlaylists.firstIndex(where: { $0.id == id }) else { return }
        self.localPlaylists[index].tracks.removeAll { $0.key == track.key }
        self.saveLocalPlaylists()
        self.changed()
    }

    private func saveLocalPlaylists() {
        if let data = try? JSONEncoder().encode(self.localPlaylists) {
            UserDefaults.standard.set(data, forKey: self.playlistsKey)
        }
    }

    func downloadAll(_ tracks: [SkygramVMusicTrack], completion: @escaping (Int) -> Void) {
        var pending = tracks.filter { $0.streamId != nil }
        var downloaded = 0
        let generation = self.cacheGeneration
        guard !pending.isEmpty else { completion(0); return }
        func next() {
            guard generation == self.cacheGeneration, let track = pending.first else { completion(downloaded); return }
            pending.removeFirst()
            self.download(track) { url in
                if url != nil { downloaded += 1 }
                next()
            }
        }
        next()
    }

    func clearHistory() {
        history = []
        UserDefaults.standard.removeObject(forKey: historyKey)
        changed()
    }

    private func recordInHistory(_ track: SkygramVMusicTrack) {
        history.removeAll { $0.key == track.key }
        history.insert(track, at: 0)
        if history.count > 100 {
            history.removeLast(history.count - 100)
        }
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: historyKey)
        }
    }

    func toggleShuffle() { shuffle.toggle(); changed() }
    func cycleRepeat() { repeatMode = (repeatMode + 1) % 3; changed() }

    private var cacheDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("SkygramVMusic-\(context.account.id.int64)", isDirectory: true)
    }

    func cachedURL(for track: SkygramVMusicTrack) -> URL? {
        guard let id = track.streamId, track.live != true else { return nil }
        for ext in ["m4a", "mp3"] {
            let url = cacheDirectory.appendingPathComponent(id).appendingPathExtension(ext)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    func clearCache() {
        cacheLock.lock()
        cacheGeneration &+= 1
        try? FileManager.default.removeItem(at: cacheDirectory)
        cacheLock.unlock()
        let requests = cacheRequests
        cacheRequests.removeAll()
        for callbacks in requests.values {
            for callback in callbacks { callback(nil) }
        }
        changed()
    }

    func download(_ track: SkygramVMusicTrack, completion: @escaping (URL?) -> Void) {
        if let cached = cachedURL(for: track) { completion(cached); return }
        guard let id = track.streamId, track.live != true else { completion(nil); return }
        if cacheRequests[id] != nil { cacheRequests[id]?.append(completion); return }
        cacheRequests[id] = [completion]
        let generation = self.cacheGeneration
        let resolveURL = URL(string: "https://vmusic.space/v1/audio/resolve/\(id)?live=0&retry=0")!
        session.dataTask(with: resolveURL) { [weak self] data, response, _ in
            guard let self else { return }
            guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode),
                  let data, let resolved = try? JSONDecoder().decode(SkygramVMusicResolved.self, from: data),
                  !resolved.hls, resolved.path == "/v1/audio/file/\(id)",
                  let url = URL(string: "https://vmusic.space" + resolved.path) else {
                DispatchQueue.main.async { self.finishDownload(id, generation: generation, url: nil) }; return
            }
            self.session.downloadTask(with: url) { [weak self] temporary, response, error in
                guard let self else { return }
                var destination: URL?
                if error == nil, let temporary, let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode),
                   let mime = response?.mimeType?.lowercased(), let ext = ["audio/mp4": "m4a", "audio/mpeg": "mp3", "audio/x-m4a": "m4a"][mime],
                   let size = (try? FileManager.default.attributesOfItem(atPath: temporary.path)[.size]) as? NSNumber,
                   size.int64Value > 0, size.int64Value <= 100 * 1024 * 1024 {
                    self.cacheLock.lock()
                    if generation == self.cacheGeneration {
                        do {
                            try FileManager.default.createDirectory(at: self.cacheDirectory, withIntermediateDirectories: true)
                            let target = self.cacheDirectory.appendingPathComponent(id).appendingPathExtension(ext)
                            if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
                            try FileManager.default.moveItem(at: temporary, to: target)
                            destination = target
                        } catch { destination = nil }
                    }
                    self.cacheLock.unlock()
                }
                let resultURL = destination
                DispatchQueue.main.async { self.finishDownload(id, generation: generation, url: resultURL) }
            }.resume()
        }.resume()
    }

    private func finishDownload(_ id: String, generation: Int, url: URL?) {
        guard generation == self.cacheGeneration else { return }
        let callbacks = cacheRequests.removeValue(forKey: id) ?? []
        for callback in callbacks { callback(url) }
        changed()
    }

    func downloadAndSaveToTelegram(_ track: SkygramVMusicTrack, automatic: Bool = false) {
        guard !automatic || automaticTelegramUpload else { return }
        guard !uploadingTracks.contains(track.key) else { return }
        uploadingTracks.insert(track.key)
        downloadError = false
        changed()
        download(track) { [weak self] url in
            guard let self else { return }
            guard self.isFavorite(track), !automatic || self.automaticTelegramUpload else { self.uploadingTracks.remove(track.key); self.changed(); return }
            guard let url else { self.uploadingTracks.remove(track.key); self.downloadError = true; self.changed(); return }
            let id = Int64.random(in: Int64.min ... Int64.max)
            let uploadURL = FileManager.default.temporaryDirectory.appendingPathComponent("skygram-vmusic-\(UUID().uuidString).\(url.pathExtension)")
            do { try FileManager.default.copyItem(at: url, to: uploadURL) }
            catch { self.uploadingTracks.remove(track.key); self.downloadError = true; self.changed(); return }
            let resource = LocalFileReferenceMediaResource(localFilePath: uploadURL.path, randomId: id)
            let mime = url.pathExtension == "mp3" ? "audio/mpeg" : "audio/mp4"
            let duration = track.length.isFinite ? Int(max(0, min(track.length, Double(Int32.max)))) : 0
            let attributes: [TelegramMediaFileAttribute] = [.FileName(fileName: "music.\(url.pathExtension)"), .Audio(isVoice: false, duration: duration, title: track.title, performer: track.artist, waveform: nil)]
            let size = ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value
            let file = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: id), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: mime, size: size, attributes: attributes, alternativeRepresentations: [])
            let disposable = MetaDisposable()
            self.uploadDisposables.add(disposable)
            let uploadAndSave = self.context.engine.peers.uploadSavedMusic(file: file)
            |> filter { event in
                if case .result = event { return true }
                return false
            }
            |> take(1)
            |> deliverOnMainQueue
            |> mapToSignal { [weak self] event -> Signal<Never, StandaloneUploadMediaError> in
                guard let self, case let .result(result) = event, case let .media(reference) = result, let uploaded = reference.media as? TelegramMediaFile, self.isFavorite(track), !automatic || self.automaticTelegramUpload else { return .complete() }
                return self.context.engine.peers.addSavedMusic(file: .standalone(media: uploaded))
                |> mapError { _ in .generic }
                |> deliverOnMainQueue
            }
            |> afterDisposed { [weak self, weak disposable] in
                try? FileManager.default.removeItem(at: uploadURL)
                self?.uploadingTracks.remove(track.key)
                if let disposable { self?.uploadDisposables.remove(disposable) }
            }
            disposable.set(uploadAndSave.start(error: { [weak self] _ in
                self?.downloadError = true
                self?.changed()
            }))
        }
    }
}
