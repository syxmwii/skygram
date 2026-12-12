"""Run the Swift playlist logic with an in-memory V.Music profile transport."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

SOURCE = Path(__file__).resolve().parents[2] / "submodules/TelegramUI/Sources/SkygramVMusicService.swift"


@unittest.skipUnless(shutil.which("swift"), "Swift interpreter unavailable")
class MusicLibraryTests(unittest.TestCase):
    def test_playlists(self):
        source = SOURCE.read_text()
        models = source[source.index("struct SkygramVMusicTrack:"):source.index("private enum SkygramVMusicKeychain")]
        edits = source[source.index("    private func applyPlaylists"):source.index("    private func saveLocalPlaylists")]
        harness = """
final class Library {
    var authToken: String?
    var accountName: String?
    var hasSession: Bool { authToken != nil }
    var favoriteBusy = false
    var accountLoading = false
    var localPlaylists: [SkygramVMusicPlaylist] = []
    var serverPlaylists: [SkygramVMusicPlaylist] = []
    var playlistObjects: [[String: Any]] = []
    func saveLocalPlaylists() {}
    func changed() {}
    func request(path: String, body: [String: Any], token: String, completion: (Result<Data, Error>) -> Void) {
        precondition(path == "/v2/profile")
        let delta = body["playlists"] as! [String: Any]
        var objects = playlistObjects
        for id in delta["remove"] as? [String] ?? [] {
            objects.removeAll { $0["id"] as? String == id }
        }
        for item in delta["add"] as? [[String: Any]] ?? [] {
            objects.removeAll { $0["id"] as? String == item["id"] as? String }
            objects.append(item)
        }
        let profile: [String: Any] = ["user": ["id":"1","username":"fixture"], "profile":["playlists":objects]]
        completion(.success(try! JSONSerialization.data(withJSONObject: profile)))
    }
"""
        checks = """
}
let library = Library()
let track = SkygramVMusicTrack(videoId: "123", provider: "sc", title: "Test", artist: "A", length: 10, image: nil, album: nil, live: nil)
precondition(track.streamId == "sc-123")
for online in [false, true] {
    if online { library.authToken = "fixture"; library.accountName = "fixture" }
    func current() -> SkygramVMusicPlaylist { (online ? library.serverPlaylists : library.localPlaylists)[0] }
    library.editPlaylist(nil, name: " ") { precondition(!$0) }
    library.editPlaylist(nil, name: "  List  ", adding: track) { precondition($0) }
    precondition(current().name == "List")
    if online { library.playlistObjects[0]["description"] = "untouched" }
    library.editPlaylist(current(), adding: track) { precondition($0) }
    precondition(current().tracks == [track])
    library.editPlaylist(current(), name: "Edited") { precondition($0) }
    precondition(current().name == "Edited")
    library.editPlaylist(current(), removing: track) { precondition($0) }
    precondition(current().tracks.isEmpty)
    if online { precondition(library.playlistObjects[0]["description"] as? String == "untouched") }
    library.editPlaylist(current(), delete: true) { precondition($0) }
    precondition(library.localPlaylists.isEmpty && library.serverPlaylists.isEmpty)
}
"""
        with tempfile.TemporaryDirectory() as tmp:
            script = Path(tmp) / "check.swift"
            script.write_text("import Foundation\n" + models + harness + edits + checks)
            subprocess.run(["swift", str(script)], check=True, timeout=30)
