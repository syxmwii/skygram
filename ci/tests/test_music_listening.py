"""Portable checks of the local listening ledger and timed lyrics."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

SOURCES = Path(__file__).resolve().parents[2] / "submodules/TelegramUI/Sources"


class MusicListeningTests(unittest.TestCase):
    def swift(self, source):
        swift = shutil.which("swift")
        if not swift:
            self.skipTest("Swift interpreter unavailable")
        with tempfile.TemporaryDirectory() as work:
            script = Path(work) / "main.swift"
            script.write_text(source)
            subprocess.run([swift, str(script)], check=True, timeout=30)

    def test_favorite_action_follows_reused_track_row(self):
        controller = (SOURCES / "SkygramMusicController.swift").read_text()
        fields = controller[controller.index("    var toggle:"):controller.index("    override init(frame:", controller.index("    var toggle:"))]
        binding = controller[controller.index("                    row.toggle = "):controller.index("                }, play: {", controller.index("                    row.toggle = "))]
        self.swift("""
final class Service {
    var favoriteBusy = false
    var accountLoading = false
    var hasSession = false
    var accountName: String?
    var liked: [String] = []
    func toggleFavorite(_ track: String) { liked.append(track) }
}
final class Row {
""" + fields + """
    func makeButton() -> () -> Void { favoriteAction }
}
func bind(_ row: Row, _ service: Service, _ track: String) {
""" + binding + """
}
let service = Service()
var row: Row? = Row()
bind(row!, service, "first")
let tap = row!.makeButton()
tap()
bind(row!, service, "second")
tap()
service.favoriteBusy = true
tap()
service.favoriteBusy = false
service.hasSession = true
tap()
service.accountName = "listener"
service.accountLoading = true
tap()
service.accountLoading = false
tap()
weak var retained = row
row = nil
tap()
precondition(retained == nil)
precondition(service.liked == ["first", "second", "second"])
""")

    def test_music_list_node_reuse(self):
        controller = (SOURCES / "SkygramMusicController.swift").read_text()
        logic = controller[controller.index("private func musicReusablePrefix"):controller.index("private final class MusicTrackItem")]
        self.swift(logic + """
final class Track {}
final class Header {}
let t = ObjectIdentifier(Track.self)
let h = ObjectIdentifier(Header.self)
precondition(musicReusablePrefix(previous: [], next: [h, t], reset: false) == 0)
precondition(musicReusablePrefix(previous: [h, t, t], next: [h, t], reset: false) == 2)
precondition(musicReusablePrefix(previous: [h, t], next: [h, t, t], reset: false) == 2)
precondition(musicReusablePrefix(previous: [h, t], next: [h, h], reset: false) == 1)
precondition(musicReusablePrefix(previous: [t], next: [t], reset: true) == 0)
precondition(musicReusablePrefix(previous: [t], next: [], reset: false) == 0)
""")

    def test_download_batch_cancellation_and_restart(self):
        service = (SOURCES / "SkygramVMusicService.swift").read_text()
        batch = service[service.index("    private var batchRevision"):service.index("    var historyPaused:")]
        self.swift("""import Foundation
typealias SkygramVMusicTrack = Int
final class Library {
    let keychainAccount = UUID().uuidString
    var cacheGeneration = 0
    var pending: [(URL?) -> Void] = []
    func changed() {}
    func download(_ track: Int, completion: @escaping (URL?) -> Void) { pending.append(completion) }
""" + batch + """
}
let library = Library()
library.downloadAll([1, 2]) { _ in fatalError() }
library.downloadAll([4]) { _ in fatalError() }
precondition(library.pending.count == 1)
library.stopDownloadBatch()
library.downloadAll([3, 5]) { saved in
    precondition(saved == 1 && library.downloadBatch == nil)
    precondition(library.failedDownloads == [5])
    library.downloadAll(library.failedDownloads) { retried in
        precondition(retried == 1 && library.failedDownloads.isEmpty)
        exit(0)
    }
    precondition(library.batchTrack == 5)
    library.pending[3](URL(fileURLWithPath: "/tmp/retry"))

}
library.pending[0](nil)
precondition(library.downloadBatch?.done == 0)
library.setBatchPaused(true)
library.setBatchPaused(false)
precondition(library.pending.count == 2)
library.setBatchPaused(true)
library.pending[1](URL(fileURLWithPath: "/tmp/track"))
precondition(library.downloadBatch?.done == 1)
DispatchQueue.main.async {
    precondition(library.pending.count == 2 && library.batchPaused && library.batchTrack == 5)
    library.setBatchPaused(false)
    precondition(library.pending.count == 3)
    library.pending[2](nil)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 2) { fatalError() }
dispatchMain()
""")

    def test_download_batch_persistence(self):
        service = (SOURCES / "SkygramVMusicService.swift").read_text()
        batch = service[service.index("    private var batchRevision"):service.index("    var historyPaused:")]
        self.swift("""import Foundation
typealias SkygramVMusicTrack = Int
let suite = UUID().uuidString
let storage = UserDefaults(suiteName: suite)!
defer { storage.removePersistentDomain(forName: suite) }
final class Library {
    let keychainAccount: String
    init(_ account: String) { keychainAccount = account; restoreDownloadBatch() }
    var requested: [Int] = []
    var pending: [(URL?) -> Void] = []
    func changed() {}
    func download(_ track: Int, completion: @escaping (URL?) -> Void) {
        requested.append(track)
        pending.append(completion)
    }
""" + batch.replace("UserDefaults.standard", "storage") + """
}
let original = Library("a")
original.downloadAll([10, 20, 30]) { _ in fatalError() }
original.pending[0](nil)
let restored = Library("a")
precondition(restored.batchPaused && restored.batchRestored && restored.requested.isEmpty)
precondition(restored.batchTrack == 20 && restored.failedDownloads == [10])
precondition(restored.downloadBatch?.done == 1 && restored.downloadBatch?.saved == 0)
precondition(Library("b").downloadBatch == nil)
restored.setBatchPaused(false)
precondition(restored.requested == [20])
restored.pending[0](URL(fileURLWithPath: "/tmp/music"))
restored.rememberDownloads = false
precondition(Library("a").downloadBatch == nil && restored.batchTrack == 30)
restored.rememberDownloads = true
let resumed = Library("a")
precondition(resumed.downloadBatch?.saved == 1 && resumed.batchTrack == 30)
resumed.setBatchPaused(false)
resumed.pending[0](nil)
let finished = Library("a")
precondition(finished.failedDownloads == [10, 30] && finished.downloadBatch == nil)
precondition(Library("a").failedDownloads == [10, 30])
finished.stopDownloadBatch()
precondition(Library("a").failedDownloads.isEmpty)
let another = Library("c")
another.downloadAll([1, 2]) { _ in fatalError() }
storage.set([1, 2], forKey: "skygram.vmusic.downloadBatch.v1.c.progress")
precondition(Library("c").downloadBatch == nil)
""")

    def test_library_filter_history_and_queue(self):
        service = (SOURCES / "SkygramVMusicService.swift").read_text()
        track = service[service.index("struct SkygramVMusicTrack:"):service.index("private struct SkygramVMusicSearchResponse")]
        queue = service[service.index("    func enqueueNext("):service.index("    private func applyPlaylists")]
        history = service[service.index("    var historyPaused:"):service.index("    func toggleShuffle()")]
        self.swift("import Foundation\n" + track + """
let domain = UUID().uuidString
let storage = UserDefaults(suiteName: domain)!
defer { storage.removePersistentDomain(forName: domain) }
final class Player {
    var history: [SkygramVMusicTrack] = []
    let historyKey: String
    init(_ id: String) { historyKey = id }
    var queue: [SkygramVMusicTrack] = []
    var index: Int?
    var current: SkygramVMusicTrack? { index.map { queue[$0] } }
    var shuffle = true
    var repeatMode = 2
    func play(_ tracks: [SkygramVMusicTrack], at i: Int) { queue = tracks; index = i }
    func changed() {}
    func cancelContinuation() {}
    func record(_ track: SkygramVMusicTrack) { recordInHistory(track) }
""" + queue + history.replace("UserDefaults.standard", "storage") + """
}
func song(_ id: String, _ title: String) -> SkygramVMusicTrack {
    SkygramVMusicTrack(videoId: id, provider: "sc", title: title, artist: "Группа", length: 60, image: nil, album: "Album", live: nil)
}
let a = song("1", "День"), b = song("2", "Ночь"), c = song("3", "Утро")
let sizes: [String: Int64] = [a.key: 12, b.key: 87]
precondition(SkygramVMusicTrack.DownloadOrder.newest.sortedTracks([a, b, c], sizes: sizes) == [a, b, c])
precondition(SkygramVMusicTrack.DownloadOrder.largest.sortedTracks([c, a, b], sizes: sizes) == [b, a, c])
precondition(SkygramVMusicTrack.DownloadOrder.title.sortedTracks([c, b, a], sizes: sizes) == [a, b, c])
precondition(SkygramVMusicTrack.DownloadOrder.artist.sortedTracks([c, b, a], sizes: sizes) == [a, b, c])
precondition(SkygramVMusicTrack.collection([a, b, a], artist: " группа ", album: "ALBUM").map { $0.key } == [a.key, b.key])
precondition(SkygramVMusicTrack.collection([a], artist: "Группа", album: "Другой").isEmpty)
precondition(SkygramVMusicTrack.collection([a], artist: "Группа", album: nil).count == 1)
precondition(SkygramVMusicTrack.collection([a], artist: "Другой", album: "Album").isEmpty)
let all = [a, b, c]
precondition(SkygramVMusicTrack.filtered(all, by: "  гРУП   НОЧЬ  alb ") == [b])
precondition(SkygramVMusicTrack.filtered(all, by: "  ") == all)
precondition(SkygramVMusicTrack.filtered(all, by: "нет").isEmpty)
let player = Player("first")
player.record(a)
player.historyPaused = true
player.record(b)
precondition(player.history == [a] && Player("first").historyPaused && !Player("other").historyPaused)
player.historyPaused = false
player.record(c)
player.record(a)
precondition(player.history == [a, c])
player.removeFromHistory(a)
let stored = try JSONDecoder().decode([SkygramVMusicTrack].self, from: storage.data(forKey: "first")!)
precondition(stored == [c])
player.clearHistory()
precondition(player.history.isEmpty && storage.data(forKey: "first") == nil)
player.record(a)
player.record(b)
let undoClear = player.clearHistoryWithUndo()
player.record(c)
player.record(a)
undoClear()
precondition(player.history == [a, c, b])
let restoredHistory = try JSONDecoder().decode([SkygramVMusicTrack].self, from: storage.data(forKey: "first")!)
precondition(restoredHistory == player.history)
player.removeFromHistory(b)
undoClear()
precondition(player.history == [a, c])
let expiredUndo = player.clearHistoryWithUndo()
player.record(b)
player.clearHistory()
expiredUndo()
precondition(player.history.isEmpty)
for i in 1...100 { player.record(song(String(i), "Track")) }
let undoFull = player.clearHistoryWithUndo()
player.record(song("101", "New"))
undoFull()
precondition(player.history.count == 100 && player.history.first?.videoId == "101" && player.history.last?.videoId == "2")
player.play([a, b], at: 1)
player.appendToQueue(c)
player.enqueueNext(a)
precondition(player.queue == [a, b, a, c] && player.index == 1)
precondition(!player.shuffle && player.repeatMode == 0)
precondition(!player.removeQueuedTrack(at: 1) && !player.moveQueuedTrack(from: -1, to: 0))
precondition(player.moveQueuedTrack(from: 0, to: 3) && player.index == 0)
precondition(player.moveQueuedTrack(from: 2, to: 0) && player.index == 1)
precondition(player.moveQueuedTrack(from: 1, to: 3) && player.index == 3)
precondition(player.current == b && player.removeQueuedTrack(at: 1) && player.index == 2)
precondition(player.current == b && !player.removeQueuedTrack(at: 2))
player.keepCurrentTrackOnly()
precondition(player.queue == [b] && player.current == b && player.index == 0)
""")

    def test_cache_size_and_protected_eviction(self):
        service = (SOURCES / "SkygramVMusicService.swift").read_text()
        policy = service[service.index("enum SkygramMusicCachePolicy"):service.index("struct SkygramSavedQueue:")]
        self.swift("import Foundation\n" + policy + """
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".movpkg")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: directory) }
let one = directory.appendingPathComponent("audio")
try Data(repeating: 1, count: 25).write(to: one)
try Data(repeating: 2, count: 75).write(to: directory.appendingPathComponent("more"))
typealias Policy = SkygramMusicCachePolicy
precondition(Policy.bytes(at: one) == 25 && Policy.bytes(at: directory) == 100)
func expired(_ limit: Int64, _ protected: Set<String>) -> [String] {
    Policy.evictionOrder(newestFirst: ["new", "middle", "old"], sizes: ["new": 50, "middle": 30, "old": 20], protected: protected, limit: limit)
}
precondition(expired(0, []).isEmpty && expired(100, []).isEmpty)
precondition(expired(80, []) == ["old"])
precondition(expired(50, []) == ["old", "middle"])
precondition(expired(80, ["old"]) == ["middle"])
precondition(expired(10, ["old", "middle"]) == ["new"])
""")

    def test_resume_window_and_wave_feedback(self):
        service = (SOURCES / "SkygramVMusicService.swift").read_text()
        track = service[service.index("struct SkygramVMusicTrack:"):service.index("private struct SkygramVMusicSearchResponse")]
        models = service[service.index("struct SkygramSavedQueue:"):service.index("/// One V.Music player")]
        self.swift("import Foundation\n" + track + models + """
let tracks = (0..<350).map { id in
    SkygramVMusicTrack(videoId: String(id), provider: "sc", title: "Test", artist: "A", length: 60, image: nil, album: nil, live: nil)
}
for index in [0, 149, 220, 349] {
    let saved = SkygramSavedQueue(tracks, index: index, shuffle: true, repeatMode: 2)!
    let copy = try JSONDecoder().decode(SkygramSavedQueue.self, from: JSONEncoder().encode(saved))
    precondition(copy.valid && copy.tracks.count == 200 && copy.tracks[copy.index] == tracks[index])
    precondition(copy.resumeTime(45) == 45 && copy.resumeTime(58) == 0 && copy.resumeTime(.nan) == 0)
}
precondition(SkygramSavedQueue(tracks, index: -1, shuffle: false, repeatMode: 0) == nil)
var wave = SkygramWaveFeedback()
wave.record(tracks[0], completed: false)
wave.record(tracks[1], completed: true)
precondition(wave.ranked(Array(tracks.prefix(3))) == [tracks[1], tracks[2], tracks[0]])
for track in tracks { wave.record(track, completed: true) }
precondition(wave.scores.count == 300)
""")

    def test_sleep_timer(self):
        service = (SOURCES / "SkygramVMusicService.swift").read_text()
        timer = service[service.index("final class SkygramSleepTimer"):service.index("struct SkygramSavedQueue:")]
        self.swift("import Foundation\n" + timer + """
let sleepTimer = SkygramSleepTimer()
let now = Date()
sleepTimer.set(.endOfTrack) { fatalError() }
precondition(sleepTimer.consumeTrackEnd() && !sleepTimer.consumeTrackEnd())
let deadline = now.addingTimeInterval(60)
sleepTimer.set(.deadline(deadline)) { fatalError() }
precondition(!sleepTimer.consumeTrackEnd(now: now))
precondition(sleepTimer.consumeTrackEnd(now: deadline))
sleepTimer.set(.deadline(now)) { fatalError() }
sleepTimer.cancel()
var count = 0
sleepTimer.set(.deadline(now)) { count += 1 }
RunLoop.main.run(until: Date().addingTimeInterval(0.1))
precondition(count == 1 && sleepTimer.mode == .off)
""")

    def test_seek_pause_buffering_and_per_track_totals(self):
        service = (SOURCES / "SkygramVMusicService.swift").read_text()
        track = service[service.index("struct SkygramVMusicTrack:"):service.index("private struct SkygramVMusicSearchResponse")]
        stats = service[service.index("struct SkygramListeningStats:"):service.index("final class SkygramVMusicService:")]
        self.swift("import Foundation\n" + track + stats + """
var clock = SkygramListeningClock()
func sample(_ position: Double, _ time: Double, _ playing: Bool = true, _ key: String = "A") -> Double {
    clock.sample(key: key, position: position, time: time, playing: playing)
}
precondition(sample(0, 0) == 0)
precondition(sample(2, 2) == 2)
precondition(sample(2, 4) == 0)
precondition(sample(70, 5) == 0)
precondition(sample(4, 6) == 0)
precondition(sample(5, 7, false) == 1)
precondition(sample(5, 80) == 0)
precondition(sample(6, 81, true, "B") == 0)
precondition(sample(.nan, 82) == 0)
var stats = SkygramListeningStats()
for id in ["A", "B", "A"] {
    let track = SkygramVMusicTrack(videoId: id, provider: "yt", title: id, artist: "My Artist", length: 60, image: nil, album: nil, live: nil)
    stats.record(5, track: track)
    stats.record(-5, track: track)
    stats.record(.infinity, track: track)
}
let restored = try JSONDecoder().decode(SkygramListeningStats.self, from: JSONEncoder().encode(stats))
precondition(restored.total == 15 && restored.artists["My Artist"] == 15)
precondition(restored.tracks["yt:A"]?.seconds == 10 && restored.tracks["yt:B"]?.seconds == 5)
""")

    def test_lyrics_gate_and_sync(self):
        player = (SOURCES / "AyuMusicPlayer/AyuMusicPlayerController.swift").read_text()
        self.assertIn("self.vmusic?.lyricsEnabled == true", player)
        self.assertIn("AyuLyricsProvider.shared.lyrics(for: query, strictArtist: false)", player)
        self.assertIn("self.lyricsView.update(time: current +", player)
        self.swift((SOURCES / "AyuMusicPlayer/AyuLyricsModel.swift").read_text() + r"""
let parsed = AyuLyricsParser.parseLRC("[00:01.00]First\n[00:04.25]Second", duration: 7)!
let timed = AyuLyrics(lines: parsed.lines, isSynced: true, hasWordTiming: false, source: "fixture")
precondition(timed.lineIndex(at: 0.9) == nil)
precondition(timed.lineIndex(at: 4.24) == 0)
precondition(timed.lineIndex(at: 4.25) == 1)
precondition(timed.lineIndex(at: 2.0) == 0)
""")
