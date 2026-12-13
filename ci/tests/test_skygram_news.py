"""Portable checks for the subscription feed and the channel join preference."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
UI = ROOT / "submodules/TelegramUI"
NEWS = UI / "Components/News"
LOCAL = NEWS / "NewsScreen/Sources/SkygramLocalNewsScreen.swift"
PANEL = UI / "Components/Chat/ChatChannelSubscriberInputPanelNode/Sources/ChatChannelSubscriberInputPanelNode.swift"


class SkygramNewsTests(unittest.TestCase):
    def swift(self, source):
        swift = shutil.which("swift")
        if not swift:
            self.skipTest("Swift interpreter unavailable")
        with tempfile.TemporaryDirectory() as work:
            script = Path(work) / "main.swift"
            script.write_text(source)
            subprocess.run([swift, str(script)], check=True, timeout=30)

    def test_tab_migration_and_join(self):
        layout = (ROOT / "Swiftgram/SGSimpleSettings/Sources/AyuGramTabBarLayout.swift").read_text()
        layout = layout.split("    public static var settings:")[0].replace("import ObjectiveC", "") + "}\n"
        actions = (NEWS / "NewsFeedSupport/Sources/NewsChannelBarAction.swift").read_text()
        panel = PANEL.read_text()
        choice = panel.split("offersNewsAlongsideJoin = action == ", 1)[1].splitlines()[0]
        self.swift(layout + actions + """
var settings = try JSONDecoder().decode(AyuGramTabBarLayoutSettings.self, from: Data(#"{"hideNews":true}"#.utf8))
precondition(settings.hideNews && settings.preferChannelJoin)
settings.preferChannelJoin = false
settings.hideNews = false
precondition(!settings.isDefault)
let saved = try JSONEncoder().encode(settings)
let loaded = try JSONDecoder().decode(AyuGramTabBarLayoutSettings.self, from: saved)
precondition(!loaded.preferChannelJoin && !loaded.hideNews)
func offer(_ participation: NewsChannelParticipation, _ enabled: Bool, _ prefer: Bool, _ pending: NewsChannelBarPending = .init(), inNews: Bool = false) -> Bool {
    let action = newsChannelBarAction(isBroadcast: true, isInNews: inNews, participation: participation, isMuted: false, featureEnabled: enabled, pending: pending)
    return action == """ + " " + choice.replace("AyuGramTabBarLayout.settings.preferChannelJoin", "prefer") + """
}
precondition(offer(.left, true, true))
precondition(!offer(.left, true, false))
precondition(!offer(.left, false, true))
precondition(!offer(.member, true, true))
precondition(!offer(.kicked, true, true))
precondition(!offer(.left, true, true, inNews: true))
precondition(!offer(.left, true, true, .init(isJoining: true)))
precondition(!offer(.left, true, true, .init(isRemovingFromChats: true)))
precondition(!offer(.left, true, true, .init(isRemovingFromNews: true)))
""")

    def test_latest_posts_albums_privacy_and_search(self):
        source = LOCAL.read_text()
        logic = source[source.index("private struct LocalNewsPage"):]
        self.swift("""
import Foundation
extension Int64 { func toInt64() -> Int64 { self } }
struct Peer { let id: Int64; let compactDisplayTitle: String }
struct Rendered { let peer: Peer? }
struct Counters { let isUnread: Bool; func isIncomingMessageIndexRead(_ index: Int32) -> Bool { index <= 4 } }
struct EngineChatList { struct Item { let renderedPeer: Rendered; let messages: [EngineMessage]; let readCounters: Counters? } }
struct Namespaces { struct Message { static let Cloud = 0 } }
struct TelegramMediaAction {}
struct EngineMessage {
    struct Id: Hashable { let peerId: Int64; let namespace: Int; let id: Int32 }
    var index: Int32 { id.id }
    let id: Id; let text: String; let timestamp: Int32; let groupingKey: Int64?; let media: [Any]
}
struct EngineFeedPosition: Comparable {
    let date: Int32; let peerId: Int64; let id: Int32
    static func < (a: Self, b: Self) -> Bool { a.date < b.date }
}
struct EngineFeedEntry {
    let position: EngineFeedPosition; let messageIds: [EngineMessage.Id]; let groupingKey: Int64?
}
func post(_ peer: Int64, _ id: Int32, _ text: String, _ album: Int64? = nil, _ media: [Any] = []) -> EngineMessage {
    EngineMessage(id: .init(peerId: peer, namespace: 0, id: id), text: text, timestamp: id, groupingKey: album, media: media)
}
func row(_ peer: Int64, _ title: String, _ messages: [EngineMessage]) -> EngineChatList.Item {
    .init(renderedPeer: .init(peer: Peer(id: peer, compactDisplayTitle: title)), messages: messages, readCounters: peer == 4 ? nil : Counters(isUnread: peer != 1))
}
""" + logic + """
private var page = LocalNewsPage()
precondition(page.merge([post(1, 5, "a"), post(1, 4, "b")], offset: 0, total: 5) == 2)
precondition(page.merge([post(1, 3, "c")], offset: 4, total: 5) == 1)
precondition(page.merge([post(1, 6, "d"), post(1, 5, "edited")], offset: 0, total: 6) == 1)
precondition(page.cursor == 3 && page.messages.count == 4)
precondition(page.merge([post(1, 100, "x"), post(1, 99, "y")], offset: 0, total: 100) == 2)
precondition(page.cursor == 99 && !page.exhausted && page.messages.count == 2)
precondition(page.merge([post(1, 99, "y")], offset: 99, total: 100) == 0 && page.exhausted)
precondition(page.merge([], offset: 0, total: 0) == 0 && page.messages.isEmpty && page.exhausted)
let channels = [
    row(1, "First", [post(1, 3, "latest"), post(1, 2, "obsolete")]),
    row(2, "Второй", [post(2, 6, "", 42), post(2, 5, "Фото", 42), post(2, 7, "service", nil, [TelegramMediaAction()])]),
    row(3, "Private", [post(3, 10, "secret")]),
    row(4, "Invalid", [post(5, 12, "wrong channel")])
]
let (entries, messages) = localNewsPosts(channels: channels, excluded: [3], query: "")
precondition(entries.map { $0.position.id } == [6, 3, 2] && messages.count == 4)
precondition(entries[0].messageIds.map { $0.id } == [5, 6])
let history = [Int64(2): [post(2, 4, "older"), post(2, 6, "outdated", 42), post(2, 8, "recent"), post(3, 19, "wrong")]]
let full = localNewsPosts(channels: channels, excluded: [3], query: "", history: history)
precondition(full.0.map { $0.position.id } == [8, 6, 4, 3, 2])
precondition(full.1.count == 6)
precondition(localNewsPosts(channels: channels, excluded: [3], query: "outdated", history: history).0.isEmpty)
precondition(localNewsPosts(channels: channels, excluded: [2, 3], query: "older", history: history).0.isEmpty)
precondition(localNewsPosts(channels: channels, excluded: [3], query: "", unreadOnly: true, history: history).0.map { $0.position.id } == [8, 6])
let unread = localNewsPosts(channels: channels, excluded: [3], query: "", unreadOnly: true)
precondition(unread.0.map { $0.position.id } == [6] && unread.1.count == 2)
precondition(localNewsPosts(channels: channels, excluded: [3], query: "latest", unreadOnly: true).0.isEmpty)
for term in ["фото", "ВТОРОЙ"] {
    let (posts, _) = localNewsPosts(channels: channels, excluded: [3], query: term)
    precondition(posts.count == 1 && posts[0].position.peerId == 2)
}
precondition(localNewsPosts(channels: channels, excluded: [3], query: "secret").0.isEmpty)
""")

    def test_native_header_and_post_actions(self):
        local = LOCAL.read_text()
        for part in ("NewsHeaderView()", "newsHeader.applyScroll(", "newsHeaderSnapTarget(",
                     "fieldStyle: .glass", "updateNewsFeedSettingsInteractively(",
                     "NewsFeedPostExpandedContent(", "openChatMessage(", "makeInstantPageController(",
                     "hasHorizontalScrollingRow(", "newsHeader.selectSegment", "NewsRefreshController()",
                     "newsFeedPinchProgress(", "exportMessageLink(", "applyMaxReadIndexInteractively(",
                     "ayuExportHistoryPage(", "copyProtectionEnabled", "isCopyProtected()", "hiddenChannels"):
            self.assertIn(part, local)
        self.assertNotIn("NewsSearchContentNode(", local)

    def test_search_privacy_and_dialogs(self):
        chat = ROOT / "submodules/ChatListUI/Sources"
        pane = (chat / "ChatListSearchListPaneNode.swift").read_text()
        self.assertIn("SkygramLocalFolders.didChange", pane)
        self.assertIn("where folder.isProtected", pane)
        self.assertIn("remoteApps?.filter", pane)
        self.assertIn("peerFilterChanges: skygramSearchPrivacyChanges()", (chat / "ChatListRecentPeersListItem.swift").read_text())
        for path in (UI / "Sources/SkygramChatLockScreen.swift", ROOT / "Swiftgram/SGSettingsUI/Sources/SkygramChatImageExport.swift"):
            self.assertIn("textAlertController(", path.read_text())
            self.assertNotIn("UIAlertController(", path.read_text())

    def test_server_and_local_surfaces_are_separate(self):
        root = (UI / "Sources/TelegramRootController.swift").read_text()
        local = LOCAL.read_text()
        self.assertIn("if serverFeed { return NewsScreen(context: context) }", root)
        self.assertIn("return SkygramLocalNewsScreen(context: context)", root)
        self.assertEqual(root.count("let ayuShowNews = !AyuGramTabBarLayout.settings.hideNews"), 2)
        self.assertNotIn("showContactsTab && !ayuShowNews", root)
        self.assertNotIn("engine.feed", local)
        for part in ("newsPostItem(", "case .broadcast", "case .member", "SkygramChatLock.lockedPeers",
                     "AyuGramHiddenChats.shared.phrases", "folder.isProtected", "seen.insert(item.identity)",
                     "!excludedPeers().contains(peer.id.toInt64())", "cachedAnchor: true"):
            self.assertIn(part, local)
        panel = PANEL.read_text()
        self.assertIn("offersNewsAlongsideJoin ? .join : action", panel)
        self.assertIn('leftIds.append("addNews")', panel)
        self.assertIn('id: "addNews", content: .icon', panel)
