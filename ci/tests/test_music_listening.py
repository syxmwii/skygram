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
    func record(_ track: SkygramVMusicTrack) { recordInHistory(track) }
""" + queue + history.replace("UserDefaults.standard", "storage") + """
}
func song(_ id: String, _ title: String) -> SkygramVMusicTrack {
    SkygramVMusicTrack(videoId: id, provider: "sc", title: title, artist: "Группа", length: 60, image: nil, album: "Album", live: nil)
}
let a = song("1", "День"), b = song("2", "Ночь"), c = song("3", "Утро")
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
        policy = service[service.index("enum SkygramMusicCachePolicy"):service.index("/// One V.Music player")]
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

    def test_sleep_timer(self):
        service = (SOURCES / "SkygramVMusicService.swift").read_text()
        timer = service[service.index("final class SkygramSleepTimer"):service.index("/// One V.Music player")]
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
