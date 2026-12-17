"""Compile the real Swift preview/save flow against an isolated profile transport."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

SOURCE = Path(__file__).resolve().parents[2] / "submodules/TelegramUI/Sources/SkygramVMusicService.swift"


@unittest.skipUnless(shutil.which("swift"), "Swift unavailable")
class ImportTests(unittest.TestCase):
    def test_import(self):
        src = SOURCE.read_text()
        models = src[src.index("struct SkygramVMusicTrack:"):src.index("private enum SkygramVMusicKeychain")]
        flow = src[src.index("    private var importRevision"):src.index("    func play(_ tracks:")]
        apply = src[src.index("    private func applyPlaylists"):src.index("    /// Keep server metadata")]
        harness = """
final class Store {
    var authToken: String?
    var accountName: String?
    var hasSession: Bool { authToken != nil }
    var favoriteBusy = false
    var accountLoading = false
    var localPlaylists: [SkygramVMusicPlaylist] = []
    var serverPlaylists: [SkygramVMusicPlaylist] = []
    var playlistObjects: [[String: Any]] = []
    var favorites: [SkygramVMusicTrack] = []
    let session = URLSession.shared
    let favoritesKey = UUID().uuidString
    let keychainAccount = UUID().uuidString
    func isFavorite(_ track: SkygramVMusicTrack) -> Bool { favorites.contains(track) }
    func saveLocalPlaylists() {}
    func changed() {}
    func downloadAndSaveToTelegram(_ track: SkygramVMusicTrack, allowed: @escaping () -> Bool, completion: @escaping (Bool) -> Void) {
        fatalError("Upload must be opt-in")
    }
    func request(path: String, body: [String: Any], token: String, completion: (Result<Data, Error>) -> Void) {
        precondition(path == "/v2/profile")
        let lists = (body["playlists"] as! [String: Any])["add"]!
        let liked = (body["liked"] as? [String: Any])?["add"] ?? []
        let profile: [String: Any] = ["user": ["id":"1","username":"fixture"], "profile":["playlists":lists, "liked":liked]]
        completion(.success(try! JSONSerialization.data(withJSONObject: profile)))
    }
    func stage(_ list: SkygramVMusicPlaylist) { importPreview = list }
"""
        checks = """
}
let raw = Data(#"{"result":{"title":"List","tracks":[{},{"track":{"title":"Test","durationMs":12300,"artists":[{"name":"A"}]}}]}}"#.utf8)
private let source = SkygramImportSource.yandex(raw)!
precondition(source.items.count == 1 && source.total == 2 && source.items[0]["length"] as? Double == 12.3)
let track = SkygramVMusicTrack(videoId: "123", provider: "sc", title: "Test", artist: "A", length: 10, image: nil, album: nil, live: nil)
for online in [false, true] {
    let store = Store()
    if online { store.authToken = "fixture"; store.accountName = "fixture" }
    let list = SkygramVMusicPlaylist(id: (online ? "" : "local-") + UUID().uuidString, name: "List", tracks: [track])
    store.stage(list)
    store.cancelPlaylistImport()
    store.saveImport(list, like: true, telegram: false) { ok, _ in precondition(!ok) }
    store.stage(list)
    store.saveImport(list, like: true, telegram: false) { ok, count in precondition(ok && count == 0) }
    precondition(store.favorites == [track])
    precondition((online ? store.serverPlaylists : store.localPlaylists) == [list])
    store.saveImport(list, like: true, telegram: false) { ok, _ in precondition(!ok) }
    UserDefaults.standard.removeObject(forKey: store.favoritesKey)
}
"""
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "main.swift"
            path.write_text("import Foundation\n#if canImport(FoundationNetworking)\nimport FoundationNetworking\n#endif\n" +
                            models + harness + flow + apply + checks)
            subprocess.run(["swift", str(path)], check=True)
