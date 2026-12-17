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

extension SkygramVMusicTrack {
    static func collection(_ tracks: [Self], artist: String, album: String?) -> [Self] {
        func normalized(_ text: String) -> String {
            text.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }
        let name = normalized(artist)
        let release = album.map(normalized)
        guard !name.isEmpty, release != "" else { return [] }
        var seen = Set<String>()
        return tracks.filter { track in
            normalized(track.artist) == name && (release == nil || normalized(track.album ?? "") == release)
                && seen.insert(track.key).inserted
        }
    }

    enum DownloadOrder: String, CaseIterable {
        case newest, largest, artist, title

        func sortedTracks(_ tracks: [SkygramVMusicTrack], sizes: [String: Int64]) -> [SkygramVMusicTrack] {
            switch self {
            case .newest: return tracks
            case .largest:
                return tracks.sorted { (sizes[$0.key] ?? 0) > (sizes[$1.key] ?? 0) }
            case .artist:
                return tracks.sorted {
                    let order = $0.artist.localizedCaseInsensitiveCompare($1.artist)
                    return order == .orderedSame ? $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending : order == .orderedAscending
                }
            case .title:
                return tracks.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            }
        }
    }

    static func filtered(_ tracks: [Self], by query: String) -> [Self] {
        let words = query.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return tracks }
        return tracks.filter { track in
            let text = [track.artist, track.title, track.album ?? ""].joined(separator: " ").lowercased()
            return words.allSatisfy { text.contains($0) }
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
private struct SkygramImportBatch: Decodable { let tracks: [SkygramVMusicTrack] }

private struct SkygramImportSource {
    let name: String
    let items: [[String: Any]]
    let total: Int
    let limited: Bool

    static func parse(_ object: [String: Any]) -> Self? {
        guard let items = object["items"] as? [[String: Any]], !items.isEmpty else { return nil }
        let name = (object["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return Self(name: name.isEmpty ? "Playlist" : String(name.prefix(70)), items: Array(items.prefix(180)),
                    total: object["total"] as? Int ?? items.count, limited: items.count > 180 || object["limited"] as? Bool == true)
    }

    static func yandex(_ data: Data) -> Self? {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let result = json["result"] as? [String: Any], let tracks = result["tracks"] as? [[String: Any]] else { return nil }
        let items: [[String: Any]] = tracks.prefix(180).compactMap { row in
            guard let track = row["track"] as? [String: Any], let title = track["title"] as? String, !title.isEmpty,
                  let artists = track["artists"] as? [[String: Any]] else { return nil }
            let artist = artists.compactMap { $0["name"] as? String }.joined(separator: ", ")
            guard !artist.isEmpty else { return nil }
            return ["title": String(title.prefix(220)), "artist": String(artist.prefix(150)),
                    "length": ((track["durationMs"] as? NSNumber)?.doubleValue ?? 0) / 1000]
        }
        return parse(["name": result["title"] as? String ?? "Яндекс Музыка", "items": items, "total": tracks.count, "limited": tracks.count > 180])
    }
}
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

/// AVFoundation owns HLS packages. Persist only sandbox-relative paths;
/// packages are playable locally but are not single files suitable for upload.
private final class SkygramHLSCache: NSObject, AVAssetDownloadDelegate, @unchecked Sendable {
    private let identifier: String
    private var paths: [String: String]
    private var pending: [Int: (String, (URL?) -> Void)] = [:]
    private var locations: [Int: URL] = [:]
    private var session: AVAssetDownloadURLSession?

    init(account: String) {
        identifier = "skygram.vmusic.hls." + account
        paths = UserDefaults.standard.dictionary(forKey: identifier) as? [String: String] ?? [:]
        super.init()
    }

    private func local(_ path: String) -> URL? {
        guard path.hasPrefix("Library/"), !path.contains(".."), path.hasSuffix(".movpkg") else { return nil }
        return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(path)
    }

    func existing(_ id: String) -> URL? {
        guard let path = paths[id], let url = local(path), FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    func forget(_ id: String) {
        paths.removeValue(forKey: id)
        UserDefaults.standard.set(paths, forKey: identifier)
    }

    func clear() {
        session?.invalidateAndCancel()
        session = nil
        pending.removeAll()
        for url in locations.values { try? FileManager.default.removeItem(at: url) }
        locations.removeAll()
        for path in paths.values {
            if let url = local(path) { try? FileManager.default.removeItem(at: url) }
        }
        paths.removeAll()
        UserDefaults.standard.removeObject(forKey: identifier)
    }

    func download(_ id: String, title: String, url: URL, completion: @escaping (URL?) -> Void) {
        guard #available(iOS 15.0, *) else { completion(nil); return }
        if session == nil {
            let config = URLSessionConfiguration.background(withIdentifier: identifier + "." + UUID().uuidString)
            config.sessionSendsLaunchEvents = false
            session = AVAssetDownloadURLSession(configuration: config, assetDownloadDelegate: self, delegateQueue: .main)
        }
        let config = AVAssetDownloadConfiguration(asset: AVURLAsset(url: url), title: title)
        guard let task = session?.makeAssetDownloadTask(downloadConfiguration: config) else { completion(nil); return }
        pending[task.taskIdentifier] = (id, completion)
        task.resume()
    }

    func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask, willDownloadTo location: URL) {
        if session === self.session { locations[assetDownloadTask.taskIdentifier] = location }
    }

    func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask, didFinishDownloadingTo location: URL) {
        if session === self.session {
            locations[assetDownloadTask.taskIdentifier] = location
        } else {
            try? FileManager.default.removeItem(at: location)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard session === self.session, let (id, completion) = pending.removeValue(forKey: task.taskIdentifier) else { return }
        if pending.isEmpty {
            session.finishTasksAndInvalidate()
            self.session = nil
        }
        let url = locations.removeValue(forKey: task.taskIdentifier)?.resolvingSymlinksInPath()
        let root = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().path + "/"
        guard error == nil, let url, url.path.hasPrefix(root),
              local(String(url.path.dropFirst(root.count))) != nil,
              AVURLAsset(url: url).assetCache?.isPlayableOffline == true else {
            if let url { try? FileManager.default.removeItem(at: url) }
            completion(nil)
            return
        }
        paths[id] = String(url.path.dropFirst(root.count))
        UserDefaults.standard.set(paths, forKey: identifier)
        completion(url)
    }
}

/// A local listening ledger, keyed by Telegram account. Only elapsed time and
/// display names are persisted, never the source URLs or an event-by-event log.
struct SkygramListeningStats: Codable {
    struct Entry: Codable {
        let title: String
        let artist: String
        var seconds: Double
    }

    private(set) var total: Double = 0
    private(set) var tracks: [String: Entry] = [:]
    private(set) var artists: [String: Double] = [:]

    mutating func record(_ seconds: Double, track: SkygramVMusicTrack) {
        guard seconds.isFinite, seconds > 0 else { return }
        total += seconds
        let artist = String(track.artist.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        let key = track.key
        // Bound defaults storage even when listening to long algorithmic queues.
        if tracks.count >= 2000, tracks[key] == nil, let lowest = tracks.min(by: { $0.value.seconds < $1.value.seconds }) {
            tracks.removeValue(forKey: lowest.key)
        }
        tracks[key, default: Entry(title: String(track.title.prefix(160)), artist: artist, seconds: 0)].seconds += seconds
        if !artist.isEmpty {
            if artists.count >= 2000, artists[artist] == nil, let lowest = artists.min(by: { $0.value < $1.value }) {
                artists.removeValue(forKey: lowest.key)
            }
            artists[artist, default: 0] += seconds
        }
    }
}

struct SkygramListeningClock {
    private var anchor: (key: String, position: Double, time: Double)?

    mutating func sample(key: String, position: Double, time: Double, playing: Bool) -> Double {
        guard position.isFinite, time.isFinite else { anchor = nil; return 0 }
        let previous = anchor
        anchor = playing ? (key, position, time) : nil
        guard let previous, previous.key == key else { return 0 }
        let delta = position - previous.position
        let elapsed = time - previous.time
        // A discontinuity in the stream or a seek must not inflate listening time.
        guard elapsed > 0, delta > 0, delta <= elapsed + 0.5 else { return 0 }
        return min(delta, elapsed)
    }
}

/// Owned by one player. A manual track change only cancels the end-of-track mode.
final class SkygramSleepTimer {
    enum Mode: Equatable {
        case off
        case endOfTrack
        case deadline(Date)
    }

    private(set) var mode: Mode = .off
    private var timer: Foundation.Timer?

    deinit { timer?.invalidate() }

    func cancel() {
        timer?.invalidate()
        timer = nil
        mode = .off
    }

    func set(_ mode: Mode, onExpiry: @escaping () -> Void) {
        cancel()
        self.mode = mode
        guard case let .deadline(date) = mode else { return }
        let timer = Foundation.Timer(fire: date, interval: 0, repeats: false) { [weak self] fired in
            guard let self, self.timer === fired else { return }
            self.cancel()
            onExpiry()
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func consumeTrackEnd(now: Date = Date()) -> Bool {
        switch mode {
        case .off: return false
        case .deadline(let date) where date > now: return false
        default:
            cancel()
            return true
        }
    }
}

enum SkygramMusicCachePolicy {
    static let limitsMB = [0, 256, 512, 1024, 2048, 5120]

    static func bytes(at url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
        guard let values = try? url.resourceValues(forKeys: keys), values.isSymbolicLink != true else { return 0 }
        if values.isRegularFile == true { return Int64(values.fileSize ?? 0) }
        guard values.isDirectory == true, url.pathExtension == "movpkg",
              let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var result: Int64 = 0
        for case let file as URL in files {
            if let info = try? file.resourceValues(forKeys: keys), info.isRegularFile == true, info.isSymbolicLink != true {
                result += Int64(info.fileSize ?? 0)
            }
        }
        return result
    }

    static func evictionOrder(newestFirst: [String], sizes: [String: Int64], protected: Set<String>, limit: Int64) -> [String] {
        guard limit > 0 else { return [] }
        var total = newestFirst.reduce(Int64(0)) { $0 + (sizes[$1] ?? 0) }
        var expired: [String] = []
        for key in newestFirst.reversed() {
            if total <= limit { break }
            guard !protected.contains(key), let size = sizes[key], size > 0 else { continue }
            expired.append(key)
            total -= size
        }
        return expired
    }
}

struct SkygramSavedQueue: Codable {
    let tracks: [SkygramVMusicTrack]
    let index: Int
    let shuffle: Bool
    let repeatMode: Int

    init?(_ queue: [SkygramVMusicTrack], index: Int, shuffle: Bool, repeatMode: Int) {
        guard queue.indices.contains(index), queue[index].streamId != nil else { return nil }
        let start = min(max(0, index - 25), max(0, queue.count - 200))
        tracks = Array(queue.dropFirst(start).prefix(200))
        self.index = index - start
        self.shuffle = shuffle
        self.repeatMode = repeatMode
    }

    var valid: Bool {
        tracks.count <= 200 && tracks.indices.contains(index) && tracks[index].streamId != nil && (0...2).contains(repeatMode)
    }

    func resumeTime(_ seconds: Double) -> Double {
        guard valid, seconds.isFinite, seconds > 0 else { return 0 }
        let track = tracks[index]
        guard track.live != true, seconds + 3 < track.length else { return 0 }
        return seconds
    }
}

struct SkygramWaveFeedback: Codable {
    private(set) var scores: [String: Int] = [:]
    mutating func record(_ track: SkygramVMusicTrack, completed: Bool) {
        guard track.live != true, track.length >= 30 else { return }
        if scores.count >= 300 && scores[track.key] == nil, let key = scores.keys.first {
            scores.removeValue(forKey: key)
        }
        scores[track.key] = min(3, max(-3, (scores[track.key] ?? 0) + (completed ? 1 : -1)))
    }

    func ranked(_ seeds: [SkygramVMusicTrack]) -> [SkygramVMusicTrack] {
        seeds.sorted { (scores[$0.key] ?? 0) > (scores[$1.key] ?? 0) }
    }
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
    private let sleepTimer = SkygramSleepTimer()
    var sleepMode: SkygramSleepTimer.Mode { sleepTimer.mode }

    static let sleepMinutes = [15, 30, 45, 60]

    func setSleepMode(_ mode: SkygramSleepTimer.Mode) {
        guard mode != .endOfTrack || (current != nil && current?.live != true) else { return }
        sleepTimer.set(mode) { [weak self] in
            guard let self else { return }
            if self.isLoading {
                self.generation += 1
                self.resolveTask?.cancel()
                self.isLoading = false
                self.seeking = false
            }
            self.pause()
        }
        changed()
    }

    private var endObserver: NSObjectProtocol?
    private var statusObserver: NSKeyValueObservation?
    private var playbackObserver: NSKeyValueObservation?
    private var listeningObserver: Any?
    private var listeningClock = SkygramListeningClock()
    private var unflushedSeconds = 0.0
    private var seeking = false
    private var continuationKey: String { "skygram.vmusic.continue.v1." + keychainAccount }
    private var continuationTask: URLSessionDataTask?
    private var continuationRevision = 0

    var continueQueue: Bool {
        get { UserDefaults.standard.bool(forKey: continuationKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: continuationKey)
            cancelContinuation()
            if newValue { extendQueueIfNeeded() }
            changed()
        }
    }

    private func cancelContinuation() {
        continuationRevision += 1
        continuationTask?.cancel()
        continuationTask = nil
    }

    private func extendQueueIfNeeded() {
        guard continueQueue, continuationTask == nil, repeatMode == 0, !shuffle, sleepMode != .endOfTrack,
              let index, let track = current, track.live != true, queue.count - index <= 3,
              !track.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let request = continuationRevision
        continuationTask = search(track.artist, source: track.provider == "sc" ? .soundCloud : .youtube) { [weak self] result in
            guard let self, self.continuationRevision == request else { return }
            self.continuationTask = nil
            guard self.continueQueue, self.repeatMode == 0, !self.shuffle, self.sleepMode != .endOfTrack,
                  let index = self.index, self.queue.count - index <= 3, case let .success(items) = result else { return }
            var excluded = Set(self.queue.map { $0.key })
            excluded.formUnion(self.history.prefix(30).map { $0.key })
            let fresh = items.shuffled().filter { candidate in
                candidate.live != true && candidate.streamId != nil && excluded.insert(candidate.key).inserted
            }
            guard !fresh.isEmpty else { return }
            let ranked = self.statisticsEnabled && !self.historyPaused ? self.waveFeedback.ranked(fresh) : fresh
            self.queue.append(contentsOf: ranked.prefix(10))
            self.changed()
        }
    }

    private var feedbackKey: String { "skygram.vmusic.waveFeedback.v1." + keychainAccount }
    private(set) var waveFeedback = SkygramWaveFeedback()
    private var feedbackRecorded = false
    private var listenedThisTrack = 0.0
    private var savedQueueKey: String { "skygram.vmusic.queue.v1." + keychainAccount }
    private var queueObserver: Any?
    private var queueDirty = false
    private var resumeOffset = 0.0

    var rememberQueue: Bool {
        get { queueObserver != nil }
        set {
            guard newValue != rememberQueue else { return }
            UserDefaults.standard.set(newValue, forKey: savedQueueKey + ".enabled")
            if newValue {
                queueObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 10, preferredTimescale: 600), queue: .main) { [weak self] _ in
                    self?.saveQueuePosition()
                }
                queueDirty = true
            } else if let observer = queueObserver {
                player.removeTimeObserver(observer)
                queueObserver = nil
                clearSavedQueue()
            }
            changed()
        }
    }

    private func clearSavedQueue() {
        UserDefaults.standard.removeObject(forKey: savedQueueKey)
        UserDefaults.standard.removeObject(forKey: savedQueueKey + ".time")
    }

    private func saveQueuePosition() {
        guard rememberQueue, resumeOffset == 0, !isLoading, !seeking, current != nil, player.currentItem != nil else { return }
        let seconds = player.currentTime().seconds
        if seconds.isFinite && seconds >= 0 { UserDefaults.standard.set(seconds, forKey: savedQueueKey + ".time") }
    }

    private func persistQueue() {
        guard rememberQueue, queueDirty, let index else { return }
        queueDirty = false
        guard let snapshot = SkygramSavedQueue(queue, index: index, shuffle: shuffle, repeatMode: repeatMode),
              let data = try? JSONEncoder().encode(snapshot), data.count <= 512 * 1024 else {
            clearSavedQueue()
            return
        }
        UserDefaults.standard.set(data, forKey: savedQueueKey)
    }

    var savedQueue: SkygramSavedQueue? {
        guard rememberQueue, current == nil, let data = UserDefaults.standard.data(forKey: savedQueueKey),
              let snapshot = try? JSONDecoder().decode(SkygramSavedQueue.self, from: data), snapshot.valid else { return nil }
        return snapshot
    }

    func restoreQueue() {
        guard let snapshot = savedQueue else { return }
        shuffle = snapshot.shuffle
        repeatMode = snapshot.repeatMode
        let seconds = snapshot.resumeTime(UserDefaults.standard.double(forKey: savedQueueKey + ".time"))
        play(snapshot.tracks, at: snapshot.index, offset: seconds)
    }

    private func recordFeedback(completed: Bool) {
        guard statisticsEnabled, !historyPaused, !feedbackRecorded, let track = current else { return }
        if completed {
            guard listenedThisTrack >= track.length * 0.75 else { return }
        } else {
            guard isPlaying, listenedThisTrack < 15, player.currentTime().seconds < 15 else { return }
        }
        feedbackRecorded = true
        waveFeedback.record(track, completed: completed)
        if let data = try? JSONEncoder().encode(waveFeedback) { UserDefaults.standard.set(data, forKey: feedbackKey) }
    }

    private var statsKey: String { "skygram.vmusic.stats.v1." + keychainAccount }
    private var statsEnabledKey: String { "skygram.vmusic.statsEnabled.v1." + keychainAccount }
    private var lyricsEnabledKey: String { "skygram.vmusic.lyricsEnabled.v1." + keychainAccount }
    private(set) var listeningStats = SkygramListeningStats()
    var statisticsEnabled: Bool {
        get { listeningObserver != nil }
        set {
            guard newValue != statisticsEnabled else { return }
            UserDefaults.standard.set(newValue, forKey: statsEnabledKey)
            if newValue {
                listeningObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 2, preferredTimescale: 600), queue: .main) { [weak self] _ in
                    self?.sampleListening()
                }
                sampleListening()
            } else if let observer = listeningObserver {
                sampleListening(stop: true)
                player.removeTimeObserver(observer)
                listeningObserver = nil
            }
            changed()
        }
    }
    var lyricsEnabled: Bool {
        get { UserDefaults.standard.object(forKey: lyricsEnabledKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: lyricsEnabledKey)
            changed()
        }
    }

    func clearStatistics() {
        listeningClock = SkygramListeningClock()
        unflushedSeconds = 0
        listeningStats = SkygramListeningStats()
        waveFeedback = SkygramWaveFeedback()
        listenedThisTrack = 0
        UserDefaults.standard.removeObject(forKey: feedbackKey)
        UserDefaults.standard.removeObject(forKey: statsKey)
        sampleListening()
        changed()
    }

    private func sampleListening(stop: Bool = false) {
        guard statisticsEnabled, let track = current else { return }
        let playing = !stop && !seeking && isPlaying
        let delta = listeningClock.sample(key: track.key, position: player.currentTime().seconds,
                                          time: ProcessInfo.processInfo.systemUptime, playing: playing)
        if delta > 0 {
            listenedThisTrack += delta
            listeningStats.record(delta, track: track)
            unflushedSeconds += delta
        }
        if unflushedSeconds > 0, !playing || unflushedSeconds >= 30,
           let data = try? JSONEncoder().encode(listeningStats) {
            UserDefaults.standard.set(data, forKey: statsKey)
            unflushedSeconds = 0
        }
    }
    private var recordedGeneration: Int?
    private var wantsPlayback = false
    private var sessionGeneration = 0
    private var generation = 0
    var playbackGeneration: Int { generation }
    private var resolveTask: URLSessionDataTask?
    private let accountRemovalDisposable = MetaDisposable()
    private let uploadDisposables = DisposableSet()
    // Serialize cache deletion with the generation check and final move on the URL session queue.
    private lazy var hlsCache = SkygramHLSCache(account: keychainAccount)
    private let cacheLock = NSLock()
    private var cacheGeneration = 0
    private var cacheRequests: [String: [(URL?) -> Void]] = [:] {
        didSet { if oldValue.count != cacheRequests.count { updateLiveStatus() } }
    }
    private var uploadingTracks: Set<String> = []
    private(set) var downloadError = false
    private(set) var queue: [SkygramVMusicTrack] = [] { didSet { queueDirty = true } }
    private(set) var index: Int?
    private(set) var favorites: [SkygramVMusicTrack]
    private(set) var history: [SkygramVMusicTrack] = []
    private var playlistObjects: [[String: Any]] = []
    private(set) var downloads: [SkygramVMusicTrack] = []
    private var measuredSizes: [String: Int64] = [:]
    private var measurementRevision = 0
    private var downloadOrderKey: String { "skygram.vmusic.downloadOrder.v1." + keychainAccount }
    var downloadOrder: SkygramVMusicTrack.DownloadOrder {
        get { UserDefaults.standard.string(forKey: downloadOrderKey).flatMap(SkygramVMusicTrack.DownloadOrder.init(rawValue:)) ?? .newest }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: downloadOrderKey)
            changed()
        }
    }

    func orderedDownloads(_ tracks: [SkygramVMusicTrack]) -> [SkygramVMusicTrack] {
        downloadOrder.sortedTracks(tracks, sizes: measuredSizes)
    }

    func downloadedBytes(_ track: SkygramVMusicTrack) -> Int64? { measuredSizes[track.key] }
    var downloadRevision: Int { measurementRevision }
    private var cacheLimitKey: String { "skygram.vmusic.cacheMB.v1." + keychainAccount }
    var cacheLimitMB: Int {
        get {
            let value = UserDefaults.standard.integer(forKey: cacheLimitKey)
            return SkygramMusicCachePolicy.limitsMB.contains(value) ? value : 0
        }
        set {
            guard SkygramMusicCachePolicy.limitsMB.contains(newValue) else { return }
            UserDefaults.standard.set(newValue, forKey: cacheLimitKey)
            scheduleCacheTrim()
        }
    }

    private var downloadsKey: String { "skygram.vmusic.downloads.v1." + keychainAccount }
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
    var shuffle = false { didSet { queueDirty = true } }
    /// 0: off, 1: queue, 2: current track.
    var repeatMode = 0 { didSet { queueDirty = true } }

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
            service.historyEdit += 1
            service.closePanel()
            service.continueQueue = false
            service.rememberQueue = false
            service.clearSavedQueue()
            service.statisticsEnabled = false
            service.clearStatistics()
            UserDefaults.standard.removeObject(forKey: service.statsEnabledKey)
            UserDefaults.standard.removeObject(forKey: service.lyricsEnabledKey)
            service.clearCache()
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
        let known = UserDefaults.standard.data(forKey: downloadsKey).flatMap { try? JSONDecoder().decode([SkygramVMusicTrack].self, from: $0) } ?? []
        var seen = Set<String>()
        let candidates = known + history + favorites + localPlaylists.flatMap { $0.tracks }
        let files = Set((try? FileManager.default.contentsOfDirectory(atPath: cacheDirectory.path)) ?? [])
        downloads = candidates.filter { track in
            guard let id = track.streamId, track.live != true, seen.insert(track.key).inserted else { return false }
            return files.contains(id + ".m4a") || files.contains(id + ".mp3") || hlsCache.existing(id) != nil
        }
        saveDownloads()
        restoreDownloadBatch()
        scheduleCacheTrim()
        // Yield the common header and audio session to Telegram music and voice messages.
        self.telegramPlayback.set((context.sharedContext.mediaManager.globalMediaPlayerState
        |> deliverOnMainQueue).start(next: { [weak self] value in
            guard let self, self.panelVisible, let (_, state, _) = value, case let .state(item) = state else { return }
            if case .playing = item.status.status {
                self.closePanel()
            }
        }))
        if let data = UserDefaults.standard.data(forKey: statsKey),
           let saved = try? JSONDecoder().decode(SkygramListeningStats.self, from: data) {
            listeningStats = saved
        }
        if let data = UserDefaults.standard.data(forKey: feedbackKey),
           let saved = try? JSONDecoder().decode(SkygramWaveFeedback.self, from: data) { waveFeedback = saved }
        self.rememberQueue = UserDefaults.standard.bool(forKey: savedQueueKey + ".enabled")
        self.statisticsEnabled = UserDefaults.standard.bool(forKey: statsEnabledKey)
        self.playbackObserver = self.player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                if self.isPlaying, self.recordedGeneration != self.generation, let track = self.current {
                    self.recordedGeneration = self.generation
                    self.recordInHistory(track)
                    self.extendQueueIfNeeded()
                }
                self.sampleListening()
                self.changed()
            }
        }
        // A stream belongs to its account: leave it when another account becomes primary.
        let accountId = context.account.id
        self.activeAccount.set((context.sharedContext.activeAccountContexts
        |> deliverOnMainQueue).start(next: { [weak self] primary, _, _ in
            guard let self, primary?.account.id != accountId else { return }
            self.cancelPlaylistImport()
            if self.panelVisible { self.closePanel() }
        }))
        self.endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main, using: { [weak self] notification in
            guard let self, notification.object as? AVPlayerItem === self.player.currentItem else { return }
            guard self.wantsPlayback else { return }
            self.recordFeedback(completed: true)
            if self.sleepTimer.consumeTrackEnd() {
                self.pause()
                self.seek(0)
                return
            }
            if self.repeatMode == 2 { self.seek(0); self.resume() } else { self.next(automatic: true) }
        })
        if self.authToken != nil { self.refreshAccount() }
    }

    deinit {
        self.resolveTask?.cancel()
        self.statusObserver?.invalidate()
        self.playbackObserver?.invalidate()
        if let observer = listeningObserver { player.removeTimeObserver(observer) }
        if let observer = queueObserver { player.removeTimeObserver(observer) }
        self.player.pause()
        self.audioSession?.dispose()
        self.telegramPlayback.dispose()
        self.activeAccount.dispose()
        self.accountRemovalDisposable.dispose()
        SkygramLiveStatus.status(context.account.id.int64).clear(owner: self)
        self.uploadDisposables.dispose()
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        self.session.invalidateAndCancel()
    }

    private let meter = SkygramFileMeter()
    private var meterTrack: String?
    private var meterURL: URL?
    private var meterRevision = -1
    private func updateLiveStatus() {
        var deadline: Date?
        if case let .deadline(date) = sleepMode { deadline = date }
        let live = SkygramLiveStatus.status(context.account.id.int64)
        live.readLevels = { [weak self] completion in
            guard let self, self.isPlaying, let current = self.current else { completion(nil); return }
            if self.meterTrack != current.key || self.meterRevision != self.downloadRevision {
                self.meterTrack = current.key
                self.meterRevision = self.downloadRevision
                self.meterURL = self.cachedURL(for: current)
            }
            guard let url = self.meterURL, ["mp3", "m4a"].contains(url.pathExtension.lowercased()) else { completion(nil); return }
            let generation = self.generation
            self.meter.read(url: url, seconds: self.player.currentTime().seconds) { [weak self] result in
                completion(self?.generation == generation ? result : nil)
            }
        }
        live.update(owner: self, title: panelVisible ? (current?.title ?? "") : "", playing: panelVisible && isPlaying,
                    downloads: cacheRequests.count, deadline: deadline, endOfTrack: sleepMode == .endOfTrack,
                    toggle: { [weak self] in self?.toggle() })
    }

    private func changed() {
        updateLiveStatus()
        persistQueue()
        panelSource.update(context: context, visible: panelVisible)
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    func closePanel() {
        meterTrack = nil
        meterURL = nil
        meter.reset()
        cancelContinuation()
        saveQueuePosition()
        sleepTimer.cancel()
        sampleListening(stop: true)
        seeking = false
        panelVisible = false
        generation += 1
        resolveTask?.cancel()
        statusObserver?.invalidate()
        isLoading = false
        index = nil
        queue = []
        scheduleCacheTrim()
        player.replaceCurrentItem(with: nil)
        pause()
    }
    func isFavorite(_ track: SkygramVMusicTrack) -> Bool { favorites.contains { $0.key == track.key } }
    func toggleFavorite(_ track: SkygramVMusicTrack) {
        if let token = authToken {
            guard accountName != nil, !accountLoading, !favoriteBusy else { return }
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
                    self.applyPlaylists(account, data: data)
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
            self.cancelPlaylistImport()
            self.authToken = token
            self.accountName = account.user.username
            self.favorites = Array((account.profile.liked ?? []).reversed())
            self.applyPlaylists(account, data: data)
            self.accountError = false
            self.changed()
            completion(true)
        }
    }

    func refreshAccount() {
        guard let token = authToken, !accountLoading, !favoriteBusy else { return }
        accountLoading = true
        changed()
        request(path: "/v2/account", body: nil, token: token) { [weak self] result in
            guard let self, self.authToken == token else { return }
            self.accountLoading = false
            if case let .success(data) = result, let account = try? JSONDecoder().decode(SkygramVMusicAccount.self, from: data) {
                self.accountName = account.user.username
                self.favorites = Array((account.profile.liked ?? []).reversed())
                self.applyPlaylists(account, data: data)
                self.accountError = false
            } else { self.accountError = true }
            self.changed()
        }
    }

    func logout() {
        cancelPlaylistImport()
        historyEdit += 1
        stopDownloadBatch()
        guard let token = authToken else { return }
        closePanel()
        clearSavedQueue()
        authToken = nil
        accountName = nil
        serverPlaylists = []
        playlistObjects = []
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
        guard let url = components.url else { completion(.failure(URLError(.badURL))); return nil }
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

    private var importRevision = 0
    private var importTask: URLSessionDataTask?
    private(set) var importProgress: (done: Int, total: Int, uploading: Bool)?
    private(set) var importPreview: SkygramVMusicPlaylist?
    private(set) var importTotal = 0
    private(set) var importLimited = false

    func cancelPlaylistImport() {
        importRevision &+= 1
        importTask?.cancel()
        importTask = nil
        importProgress = nil
        importPreview = nil
        changed()
    }

    private func importRequest(_ url: URL, body: [String: Any]?, revision: Int, completion: @escaping (Data?) -> Void) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 45)
        request.httpShouldHandleCookies = false
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        let task = session.dataTask(with: request) { [weak self] data, response, _ in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.importRevision == revision else { return }
                self.importTask = nil
                guard (response as? HTTPURLResponse)?.statusCode == 200, let data, data.count <= 8_000_000 else {
                    completion(nil)
                    return
                }
                completion(data)
            }
        }
        importTask = task
        task.resume()
    }

    func previewPlaylist(_ input: String, completion: @escaping (Bool) -> Void) {
        guard importProgress == nil, !accountLoading, !favoriteBusy else { completion(false); return }
        cancelPlaylistImport()
        let revision = importRevision
        let token = authToken
        importProgress = (0, 0, false)
        changed()
        func finish(_ playlist: SkygramVMusicPlaylist?) {
            guard self.importRevision == revision else { return }
            self.importProgress = nil
            self.importPreview = self.authToken == token ? playlist : nil
            self.changed()
            completion(self.importPreview != nil)
        }
        func resolve(_ source: SkygramImportSource, offset: Int, found: [SkygramVMusicTrack]) {
            guard self.importRevision == revision, self.authToken == token else { finish(nil); return }
            let end = min(offset + 3, source.items.count)
            guard end > offset else {
                var seen = Set<String>()
                let tracks = found.filter { $0.streamId != nil && $0.length > 0 && seen.insert($0.key).inserted }
                self.importTotal = max(source.total, source.items.count)
                self.importLimited = source.limited
                let id = (token == nil ? "local-" : "") + UUID().uuidString
                finish(tracks.isEmpty ? nil : SkygramVMusicPlaylist(id: id, name: source.name, tracks: tracks))
                return
            }
            self.importProgress = (offset, source.items.count, false)
            self.changed()
            let batch = Array(source.items[offset ..< end])
            self.importRequest(URL(string: "https://vmusic.space/v1/import/resolve")!, body: ["items": batch], revision: revision) { data in
                guard let data, let response = try? JSONDecoder().decode(SkygramImportBatch.self, from: data) else { finish(nil); return }
                resolve(source, offset: end, found: found + response.tracks)
            }
        }
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var link = URLComponents(string: value), link.scheme == "https", link.user == nil, link.password == nil, link.port == nil else { finish(nil); return }
        link.query = nil
        link.fragment = nil
        guard let url = link.string else { finish(nil); return }
        importRequest(URL(string: "https://vmusic.space/v1/import/playlist")!, body: ["url": url], revision: revision) { data in
            guard let data, let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { finish(nil); return }
            if object["regionRestricted"] as? Bool == true {
                guard let endpoint = object["sourceURL"] as? String, let url = URL(string: endpoint),
                      url.scheme == "https", url.host == "api.music.yandex.ru", url.user == nil, url.password == nil, url.port == nil,
                      url.path.hasPrefix("/users/") || url.path.hasPrefix("/playlist/") else { finish(nil); return }
                self.importRequest(url, body: nil, revision: revision) { raw in
                    guard let raw, let source = SkygramImportSource.yandex(raw) else { finish(nil); return }
                    resolve(source, offset: 0, found: [])
                }
            } else if let source = SkygramImportSource.parse(object) {
                resolve(source, offset: 0, found: [])
            } else { finish(nil) }
        }
    }

    func saveImport(_ playlist: SkygramVMusicPlaylist, like: Bool, telegram: Bool, completion: @escaping (Bool, Int) -> Void) {
        guard importPreview == playlist, !favoriteBusy, !accountLoading, importProgress == nil,
              !telegram || like, !playlist.tracks.isEmpty, playlist.tracks.count <= 180,
              !hasSession || (accountName != nil && serverPlaylists.count < 30) else { completion(false, 0); return }
        let newLikes = like ? playlist.tracks.filter { !isFavorite($0) } : []
        guard !hasSession || newLikes.isEmpty || favorites.count + newLikes.count <= 500 else { completion(false, 0); return }
        let revision = importRevision
        let token = authToken
        func upload(_ index: Int, _ count: Int) {
            guard self.importRevision == revision, self.authToken == token else { return }
            guard telegram, index < playlist.tracks.count else {
                self.importProgress = nil
                self.changed()
                completion(true, count)
                return
            }
            self.importProgress = (index, playlist.tracks.count, true)
            self.changed()
            let track = playlist.tracks[index]
            let key = "nortgram.music.import.uploaded." + self.keychainAccount
            if UserDefaults.standard.stringArray(forKey: key)?.contains(track.key) == true {
                DispatchQueue.main.async { upload(index + 1, count + 1) }
                return
            }
            self.downloadAndSaveToTelegram(track, allowed: { [weak self] in self?.importRevision == revision }) { success in
                if success {
                    let saved = UserDefaults.standard.stringArray(forKey: key) ?? []
                    UserDefaults.standard.set(Array((saved + [track.key]).suffix(2000)), forKey: key)
                }
                DispatchQueue.main.async { upload(index + 1, count + (success ? 1 : 0)) }
            }
        }
        guard let token else {
            guard playlist.id.hasPrefix("local-") else { completion(false, 0); return }
            localPlaylists.insert(playlist, at: 0)
            saveLocalPlaylists()
            favorites.insert(contentsOf: newLikes, at: 0)
            if let data = try? JSONEncoder().encode(favorites) { UserDefaults.standard.set(data, forKey: favoritesKey) }
            importPreview = nil
            upload(0, 0)
            return
        }
        guard !playlist.id.hasPrefix("local-"), let encoded = try? JSONEncoder().encode(playlist),
              var object = (try? JSONSerialization.jsonObject(with: encoded)) as? [String: Any],
              let likes = try? JSONEncoder().encode(newLikes), let rows = try? JSONSerialization.jsonObject(with: likes) else {
            completion(false, 0); return
        }
        object["cover"] = "0"
        object["description"] = ""
        var body: [String: Any] = ["playlists": ["add": [object]]]
        if !newLikes.isEmpty { body["liked"] = ["add": rows] }
        favoriteBusy = true
        changed()
        request(path: "/v2/profile", body: body, token: token) { [weak self] result in
            guard let self, self.authToken == token else { return }
            self.favoriteBusy = false
            defer { self.changed() }
            guard case let .success(data) = result, let account = try? JSONDecoder().decode(SkygramVMusicAccount.self, from: data) else {
                completion(false, 0); return
            }
            self.favorites = Array((account.profile.liked ?? []).reversed())
            self.applyPlaylists(account, data: data)
            guard self.importRevision == revision else { return }
            guard self.serverPlaylists.first(where: { $0.id == playlist.id })?.tracks.map({ $0.key }) == playlist.tracks.map({ $0.key }),
                  !like || playlist.tracks.allSatisfy({ self.isFavorite($0) }) else { completion(false, 0); return }
            self.importPreview = nil
            upload(0, 0)
        }
    }

    func play(_ tracks: [SkygramVMusicTrack], at index: Int, offset: Double = 0) {
        guard tracks.indices.contains(index), let streamId = tracks[index].streamId else { return }
        cancelContinuation()
        if sleepMode == .endOfTrack && current?.key != tracks[index].key { sleepTimer.cancel() }
        generation += 1
        let token = generation
        resolveTask?.cancel()
        error = nil
        pause()
        seeking = false
        player.replaceCurrentItem(with: nil)
        statusObserver?.invalidate()
        feedbackRecorded = false
        listenedThisTrack = 0
        resumeOffset = offset
        if rememberQueue { UserDefaults.standard.set(offset, forKey: savedQueueKey + ".time") }
        panelVisible = true
        queue = tracks
        self.index = index
        scheduleCacheTrim()
        isLoading = true
        wantsPlayback = true
        changed()
        if let localURL = cachedURL(for: tracks[index]) {
            preparePlayback(url: localURL, token: token)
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
                self.preparePlayback(url: stream, token: token)
            }
        }
        resolveTask?.resume()
    }

    private func preparePlayback(url: URL, token: Int) {
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        statusObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self, token == self.generation, item === self.player.currentItem else { return }
                if item.status == .failed {
                    self.isLoading = false
                    self.error = "playback"
                    self.pause()
                } else if item.status == .readyToPlay && self.isLoading {
                    self.isLoading = false
                    if self.wantsPlayback { self.resume() } else { self.changed() }
                }
            }
        }
    }

    func resume() {
        guard let item = player.currentItem else { return }
        if item.status == .unknown {
            if let index { play(queue, at: index, offset: resumeOffset) }
            return
        }
        guard item.status == .readyToPlay else { return }
        if resumeOffset > 0 {
            seek(resumeOffset)
            resumeOffset = 0
        }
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
    func pause() {
        saveQueuePosition()
        sampleListening(stop: true)
        wantsPlayback = false
        sessionGeneration += 1
        player.pause()
        audioSession?.dispose()
        audioSession = nil
        changed()
    }
    func toggle() {
        if isLoading {
            generation += 1
            resolveTask?.cancel()
            isLoading = false
            pause()
        } else if player.rate != 0 || (wantsPlayback && player.currentItem?.status == .readyToPlay) {
            pause()
        } else if player.currentItem == nil || player.currentItem?.status == .failed {
            if let index { play(queue, at: index, offset: resumeOffset) }
        } else {
            resume()
        }
    }
    func seek(_ seconds: Double) {
        guard seconds.isFinite else { return }
        sampleListening(stop: true)
        seeking = true
        panelSeekId += 1
        let seekId = panelSeekId
        let token = generation
        player.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600)) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.panelSeekId == seekId, self.generation == token else { return }
                self.seeking = false
                self.sampleListening()
                self.changed()
            }
        }
        changed()
    }
    func next(automatic: Bool = false) {
        guard let index, !queue.isEmpty else { return }
        if !automatic { recordFeedback(completed: false) }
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
        guard let index, queue.indices.contains(index) else {
            play([track], at: 0)
            return
        }
        queue.insert(track, at: index + 1)
        // Explicit ordering takes precedence over random playback and single-track repeat.
        shuffle = false
        if repeatMode == 2 { repeatMode = 0 }
        changed()
    }

    func appendToQueue(_ track: SkygramVMusicTrack) {
        guard track.streamId != nil, let index, queue.indices.contains(index) else { return }
        queue.append(track)
        changed()
    }

    // Keep the playing occurrence, even if the same track appears several times.
    @discardableResult
    func moveQueuedTrack(from source: Int, to destination: Int) -> Bool {
        guard let current = index, queue.indices.contains(current),
              queue.indices.contains(source), queue.indices.contains(destination), source != destination else { return false }
        let moved = queue.remove(at: source)
        queue.insert(moved, at: destination)
        if current == source { index = destination }
        else if source < current && current <= destination { index = current - 1 }
        else if destination <= current && current < source { index = current + 1 }
        changed()
        return true
    }

    @discardableResult
    func removeQueuedTrack(at row: Int) -> Bool {
        guard let current = index, queue.indices.contains(current), queue.indices.contains(row), row != current else { return false }
        queue.remove(at: row)
        if row < current { index = current - 1 }
        changed()
        return true
    }

    func keepCurrentTrackOnly() {
        guard let current else { return }
        cancelContinuation()
        queue = [current]
        index = 0
        changed()
    }

    private func applyPlaylists(_ account: SkygramVMusicAccount, data: Data) {
        serverPlaylists = account.profile.playlists ?? []
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let profile = object?["profile"] as? [String: Any]
        playlistObjects = profile?["playlists"] as? [[String: Any]] ?? []
    }

    /// Keep server metadata (cover, release source and provider-specific track fields)
    /// when modifying the displayed subset of a playlist.
    func editPlaylist(_ original: SkygramVMusicPlaylist?, name: String? = nil,
                      adding: SkygramVMusicTrack? = nil, removing: SkygramVMusicTrack? = nil,
                      delete: Bool = false, completion: @escaping (Bool) -> Void) {
        let local = original.map { localPlaylists.contains($0) } ?? !hasSession
        let title = (name ?? original?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 120 || name == nil else { completion(false); return }
        var updated = original ?? SkygramVMusicPlaylist(id: (local ? "local-" : "") + UUID().uuidString, name: title, tracks: [])
        updated.name = title
        if let adding, !updated.tracks.contains(where: { $0.key == adding.key }) { updated.tracks.append(adding) }
        if let removing, let i = updated.tracks.firstIndex(where: { $0.key == removing.key }) {
            updated.tracks.remove(at: i)
        }
        if local {
            if let index = localPlaylists.firstIndex(where: { $0.id == updated.id }) {
                if delete { localPlaylists.remove(at: index) } else { localPlaylists[index] = updated }
            } else if original == nil { localPlaylists.insert(updated, at: 0) }
            else { completion(false); return }
            saveLocalPlaylists()
            changed()
            completion(true)
            return
        }
        guard let token = authToken, accountName != nil, !favoriteBusy, !accountLoading else { completion(false); return }
        var object: [String: Any] = ["id": updated.id, "cover": "0", "description": ""]
        if let original {
            guard serverPlaylists.contains(original),
                  let existing = playlistObjects.first(where: { $0["id"] as? String == original.id }) else { completion(false); return }
            object = existing
        }
        object["name"] = updated.name
        let oldTracks = object["tracks"] as? [[String: Any]] ?? []
        guard oldTracks.count == (original?.tracks.count ?? 0) else { completion(false); return }
        var tracks = oldTracks
        if let removing, let i = original?.tracks.firstIndex(where: { $0.key == removing.key }) {
            tracks.remove(at: i)
        }
        if let adding, updated.tracks.count > oldTracks.count {
            guard let data = try? JSONEncoder().encode(adding),
                  let value = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { completion(false); return }
            tracks.append(value)
        }
        object["tracks"] = tracks
        let changes: [String: Any] = delete ? ["remove": [updated.id]] : ["add": [object]]
        favoriteBusy = true
        changed()
        request(path: "/v2/profile", body: ["playlists": changes], token: token) { [weak self] result in
            guard let self, self.authToken == token else { return }
            self.favoriteBusy = false
            defer { self.changed() }
            guard case let .success(data) = result,
                  let account = try? JSONDecoder().decode(SkygramVMusicAccount.self, from: data) else { completion(false); return }
            self.applyPlaylists(account, data: data)
            let saved = self.serverPlaylists.first { $0.id == updated.id }
            completion(delete ? saved == nil : (saved?.name == title && saved?.tracks.map { $0.key } == updated.tracks.map { $0.key }))
        }
    }

    private func saveLocalPlaylists() {
        if let data = try? JSONEncoder().encode(self.localPlaylists) {
            UserDefaults.standard.set(data, forKey: self.playlistsKey)
        }
    }

    private var batchRevision = 0
    private var batchTracks: [SkygramVMusicTrack] = []
    private var batchCompletion: ((Int) -> Void)?
    private var batchInFlight = false
    private(set) var batchPaused = false
    private(set) var failedDownloads: [SkygramVMusicTrack] = []
    private(set) var downloadBatch: (done: Int, total: Int, saved: Int)?

    private var batchKey: String { "skygram.vmusic.downloadBatch.v1." + keychainAccount }
    private var failedIndices: [Int] = []
    private(set) var batchRestored = false

    var rememberDownloads: Bool {
        get { UserDefaults.standard.object(forKey: batchKey + ".enabled") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: batchKey + ".enabled")
            writeBatchManifest()
            changed()
        }
    }

    private func forgetBatchManifest() {
        UserDefaults.standard.removeObject(forKey: batchKey)
        UserDefaults.standard.removeObject(forKey: batchKey + ".progress")
    }

    // Write track metadata only when the queue changes. Per-track updates store just the cursor and failures.
    private func writeBatchManifest() {
        forgetBatchManifest()
        guard rememberDownloads else { return }
        let tracks = downloadBatch == nil ? failedDownloads : batchTracks
        guard !tracks.isEmpty, let data = try? JSONEncoder().encode(tracks) else { return }
        UserDefaults.standard.set(data, forKey: batchKey)
        if downloadBatch == nil {
            UserDefaults.standard.set([-1], forKey: batchKey + ".progress")
        } else {
            writeBatchProgress()
        }
    }

    private func writeBatchProgress() {
        guard rememberDownloads, let state = downloadBatch else { return }
        UserDefaults.standard.set([state.done] + failedIndices, forKey: batchKey + ".progress")
    }

    private func restoreDownloadBatch() {
        guard rememberDownloads, let data = UserDefaults.standard.data(forKey: batchKey),
              let tracks = try? JSONDecoder().decode([SkygramVMusicTrack].self, from: data), !tracks.isEmpty,
              let progress = UserDefaults.standard.array(forKey: batchKey + ".progress") as? [Int],
              let done = progress.first else { forgetBatchManifest(); return }
        if progress == [-1] {
            failedDownloads = tracks
            return
        }
        let errors = Array(progress.dropFirst())
        guard (0...tracks.count).contains(done), errors.allSatisfy({ $0 >= 0 && $0 < done }),
              Set(errors).count == errors.count else { forgetBatchManifest(); return }
        failedDownloads = errors.map { tracks[$0] }
        if done == tracks.count {
            writeBatchManifest()
            return
        }
        failedIndices = errors
        batchTracks = tracks
        downloadBatch = (done, tracks.count, done - errors.count)
        batchPaused = true
        batchRestored = true
    }

    var batchTrack: SkygramVMusicTrack? {
        guard let state = downloadBatch, batchTracks.indices.contains(state.done) else { return nil }
        return batchTracks[state.done]
    }

    func setBatchPaused(_ paused: Bool) {
        guard downloadBatch != nil, paused != batchPaused else { return }
        batchPaused = paused
        if !paused { batchRestored = false }
        changed()
        if !paused { advanceBatch(revision: batchRevision) }
    }

    func stopDownloadBatch() {
        batchRevision += 1
        forgetBatchManifest()
        batchRestored = false
        failedIndices = []
        batchTracks = []
        batchCompletion = nil
        batchInFlight = false
        batchPaused = false
        downloadBatch = nil
        failedDownloads = []
        changed()
    }

    func downloadAll(_ tracks: [SkygramVMusicTrack], completion: @escaping (Int) -> Void) {
        guard downloadBatch == nil, !tracks.isEmpty else { return }
        batchRevision += 1
        batchTracks = tracks
        batchCompletion = completion
        failedDownloads = []
        failedIndices = []
        downloadBatch = (0, tracks.count, 0)
        writeBatchManifest()
        changed()
        advanceBatch(revision: batchRevision)
    }

    private func advanceBatch(revision: Int) {
        guard revision == batchRevision, !batchInFlight, let state = downloadBatch else { return }
        guard let track = batchTrack else {
            let completion = batchCompletion
            batchCompletion = nil
            batchTracks = []
            batchPaused = false
            downloadBatch = nil
            failedIndices = []
            writeBatchManifest()
            changed()
            completion?(state.saved)
            return
        }
        guard !batchPaused else { return }
        batchInFlight = true
        download(track) { [weak self] url in
            guard let self, revision == self.batchRevision else { return }
            self.batchInFlight = false
            if url == nil {
                self.failedDownloads.append(track)
                self.failedIndices.append(state.done)
            }
            self.downloadBatch = (state.done + 1, state.total, state.saved + (url == nil ? 0 : 1))
            self.writeBatchProgress()
            self.changed()
            DispatchQueue.main.async { [weak self] in self?.advanceBatch(revision: revision) }
        }
    }

    var historyPaused: Bool {
        get { UserDefaults.standard.bool(forKey: historyKey + ".paused") }
        set {
            UserDefaults.standard.set(newValue, forKey: historyKey + ".paused")
            changed()
        }
    }

    private var historyEdit = 0

    // A newer manual edit supersedes an older undo. Playback can still append new history.
    func clearHistoryWithUndo() -> () -> Void {
        let previous = history
        clearHistory()
        let edit = historyEdit
        return { [weak self] in
            guard let self, self.historyEdit == edit else { return }
            self.historyEdit += 1
            var seen = Set(self.history.map { $0.key })
            let restored = previous.filter { seen.insert($0.key).inserted }
            self.history = Array((self.history + restored).prefix(100))
            self.saveHistory()
            self.changed()
        }
    }

    func removeFromHistory(_ track: SkygramVMusicTrack) {
        historyEdit += 1
        history.removeAll { $0.key == track.key }
        saveHistory()
        changed()
    }

    func clearHistory() {
        historyEdit += 1
        history = []
        UserDefaults.standard.removeObject(forKey: historyKey)
        changed()
    }

    private func recordInHistory(_ track: SkygramVMusicTrack) {
        guard !historyPaused else { return }
        history.removeAll { $0.key == track.key }
        history.insert(track, at: 0)
        if history.count > 100 {
            history.removeLast(history.count - 100)
        }
        saveHistory()
    }

    private func saveHistory() {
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
        return hlsCache.existing(id)
    }

    func measureCache(completion: @escaping (Int64) -> Void) {
        let revision = measurementRevision
        let missing: [(String, URL)] = downloads.compactMap { track in
            guard measuredSizes[track.key] == nil, let url = cachedURL(for: track) else { return nil }
            return (track.key, url)
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let results = missing.map { ($0.0, SkygramMusicCachePolicy.bytes(at: $0.1)) }
            DispatchQueue.main.async {
                guard let self else { return }
                guard revision == self.measurementRevision else {
                    self.measureCache(completion: completion)
                    return
                }
                for (key, size) in results where size > 0 { self.measuredSizes[key] = size }
                completion(self.downloads.reduce(Int64(0)) { $0 + (self.measuredSizes[$1.key] ?? 0) })
            }
        }
    }

    private var trimRequest = 0

    private func scheduleCacheTrim() {
        trimRequest += 1
        guard cacheLimitMB > 0 else { return }
        let request = trimRequest
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.trimRequest == request else { return }
            self.measureCache { [weak self] bytes in
                guard let self, self.trimRequest == request else { return }
                let limit = Int64(self.cacheLimitMB) * 1024 * 1024
                guard limit > 0 && bytes > limit else { return }
                var protected = self.uploadingTracks
                if let current = self.current { protected.insert(current.key) }
                let keys = SkygramMusicCachePolicy.evictionOrder(newestFirst: self.downloads.map { $0.key },
                    sizes: self.measuredSizes, protected: protected, limit: limit)
                let candidates = Set(keys)
                var removed = Set<String>()
                for track in self.downloads where candidates.contains(track.key) {
                    guard let id = track.streamId, self.cacheRequests[id] == nil, let url = self.cachedURL(for: track) else { continue }
                    do { try FileManager.default.removeItem(at: url) } catch { continue }
                    if url.pathExtension == "movpkg" { self.hlsCache.forget(id) }
                    removed.insert(track.key)
                    self.measuredSizes.removeValue(forKey: track.key)
                }
                if !removed.isEmpty {
                    self.downloads.removeAll { removed.contains($0.key) }
                    self.saveDownloads()
                    self.changed()
                }
            }
        }
    }

    private func saveDownloads() {
        measurementRevision += 1
        if let data = try? JSONEncoder().encode(downloads) { UserDefaults.standard.set(data, forKey: downloadsKey) }
    }

    func removeDownload(_ track: SkygramVMusicTrack) {
        guard let id = track.streamId, let url = cachedURL(for: track) else { return }
        if current?.key == track.key { closePanel() }
        do { try FileManager.default.removeItem(at: url) } catch { return }
        hlsCache.forget(id)
        measuredSizes.removeValue(forKey: track.key)
        downloads.removeAll { $0.key == track.key }
        saveDownloads()
        changed()
    }

    func clearCache() {
        if importProgress?.uploading == true { cancelPlaylistImport() }
        meter.reset()
        meterURL = nil
        meterTrack = nil
        stopDownloadBatch()
        trimRequest += 1
        measuredSizes.removeAll()
        hlsCache.clear()
        downloads = []
        saveDownloads()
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

    func isDownloading(_ track: SkygramVMusicTrack) -> Bool {
        guard let id = track.streamId else { return false }
        return cacheRequests[id] != nil
    }

    func download(_ track: SkygramVMusicTrack, completion: @escaping (URL?) -> Void) {
        if let cached = cachedURL(for: track) { completion(cached); return }
        guard let id = track.streamId, track.live != true else { completion(nil); return }
        if cacheRequests[id] != nil { cacheRequests[id]?.append(completion); return }
        cacheRequests[id] = [{ [weak self] url in
            if let self, url != nil {
                self.downloads.removeAll { $0.key == track.key }
                self.downloads.insert(track, at: 0)
                self.measuredSizes.removeValue(forKey: track.key)
                self.saveDownloads()
                self.scheduleCacheTrim()
            }
            completion(url)
        }]
        let generation = self.cacheGeneration
        NotificationCenter.default.post(name: Self.didChange, object: self)
        let resolveURL = URL(string: "https://vmusic.space/v1/audio/resolve/\(id)?live=0&retry=0")!
        session.dataTask(with: resolveURL) { [weak self] data, response, _ in
            guard let self else { return }
            guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode),
                  let data, let resolved = try? JSONDecoder().decode(SkygramVMusicResolved.self, from: data),
                  resolved.path == "/v1/audio/\(resolved.hls ? "playlist" : "file")/\(id)",
                  let url = URL(string: "https://vmusic.space" + resolved.path) else {
                DispatchQueue.main.async { self.finishDownload(id, generation: generation, url: nil) }; return
            }
            if resolved.hls {
                DispatchQueue.main.async {
                    guard generation == self.cacheGeneration else { return }
                    self.hlsCache.download(id, title: track.title, url: url) { [weak self] localURL in
                        self?.finishDownload(id, generation: generation, url: localURL)
                    }
                }
                return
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

    func downloadAndSaveToTelegram(_ track: SkygramVMusicTrack, automatic: Bool = false, allowed: @escaping () -> Bool = { true }, completion: @escaping (Bool) -> Void = { _ in }) {
        guard !automatic || automaticTelegramUpload else { completion(false); return }
        guard !uploadingTracks.contains(track.key) else { completion(false); return }
        uploadingTracks.insert(track.key)
        downloadError = false
        changed()
        download(track) { [weak self] url in
            guard let self else { return }
            guard allowed(), self.isFavorite(track), !automatic || self.automaticTelegramUpload else { self.uploadingTracks.remove(track.key); self.changed(); completion(false); return }
            guard let url, ["m4a", "mp3"].contains(url.pathExtension) else {
                self.uploadingTracks.remove(track.key)
                self.downloadError = true
                self.changed()
                completion(false)
                return
            }
            let id = Int64.random(in: Int64.min ... Int64.max)
            let uploadURL = FileManager.default.temporaryDirectory.appendingPathComponent("skygram-vmusic-\(UUID().uuidString).\(url.pathExtension)")
            do { try FileManager.default.copyItem(at: url, to: uploadURL) }
            catch { self.uploadingTracks.remove(track.key); self.downloadError = true; self.changed(); completion(false); return }
            let resource = LocalFileReferenceMediaResource(localFilePath: uploadURL.path, randomId: id)
            let mime = url.pathExtension == "mp3" ? "audio/mpeg" : "audio/mp4"
            let duration = track.length.isFinite ? Int(max(0, min(track.length, Double(Int32.max)))) : 0
            let attributes: [TelegramMediaFileAttribute] = [.FileName(fileName: "music.\(url.pathExtension)"), .Audio(isVoice: false, duration: duration, title: track.title, performer: track.artist, waveform: nil)]
            let size = ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value
            let file = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: id), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: mime, size: size, attributes: attributes, alternativeRepresentations: [])
            let disposable = MetaDisposable()
            self.uploadDisposables.add(disposable)
            var adding = false
            let uploadAndSave = self.context.engine.peers.uploadSavedMusic(file: file)
            |> filter { event in
                if case .result = event { return true }
                return false
            }
            |> take(1)
            |> deliverOnMainQueue
            |> mapToSignal { [weak self] event -> Signal<Never, StandaloneUploadMediaError> in
                guard let self, case let .result(result) = event, case let .media(reference) = result, let uploaded = reference.media as? TelegramMediaFile, allowed(), self.isFavorite(track), !automatic || self.automaticTelegramUpload else { return .complete() }
                adding = true
                return self.context.engine.peers.addSavedMusic(file: .standalone(media: uploaded))
                |> mapError { _ in .generic }
                |> deliverOnMainQueue
            }
            |> afterDisposed { [weak self, weak disposable] in
                try? FileManager.default.removeItem(at: uploadURL)
                DispatchQueue.main.async { [weak self] in
                    self?.uploadingTracks.remove(track.key)
                    self?.scheduleCacheTrim()
                }
                if let disposable { self?.uploadDisposables.remove(disposable) }
            }
            disposable.set(uploadAndSave.start(error: { [weak self] _ in
                self?.downloadError = true
                self?.changed()
                completion(false)
            }, completed: {
                completion(adding)
            }))
        }
    }
}


/// One bounded PCM window per visible widget tick. No tap on the playback session.
private final class SkygramFileMeter {
    private let queue = DispatchQueue(label: "skygram.widget.levels", qos: .utility)
    private var file: AVAudioFile?
    private var lastURL: URL?

    func reset() {
        queue.async {
            self.lastURL = nil
            self.file = nil
        }
    }

    func read(url: URL, seconds: Double, completion: @escaping (String?) -> Void) {
        queue.async {
            let result = self.sample(url: url, seconds: seconds)
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func sample(url: URL, seconds: Double) -> String? {
        if lastURL != url {
            file = try? AVAudioFile(forReading: url)
            lastURL = url
        }
        guard let file, file.length > 0 else { return nil }
        let offset = seconds * file.processingFormat.sampleRate
        guard offset.isFinite, offset >= 0, offset < Double(file.length),
              let pcm = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096) else { return nil }
        file.framePosition = AVAudioFramePosition(offset)
        do { try file.read(into: pcm) } catch { return nil }
        guard pcm.frameLength >= 4, let data = pcm.floatChannelData, pcm.format.channelCount > 0 else { return nil }
        let glyphs = Array("▁▂▃▄▅▆▇█")
        let width = Int(pcm.frameLength) / 4
        var result = ""
        for bin in 0..<4 {
            var power: Float = 0
            for i in (bin * width)..<((bin + 1) * width) {
                let value = data[0][i * pcm.stride]
                power += value * value
            }
            let rms = sqrt(power / Float(width))
            guard rms.isFinite else { return nil }
            result.append(glyphs[Int(min(7, rms * 24))])
        }
        return result
    }
}
