"""Portable checks of Skygram chat data paths. No iOS target required."""
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

SWIFT_GEOMETRY_IMPORTS = """import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
"""


def source(path):
    return (ROOT / path).read_text()


class ChatFeatures(unittest.TestCase):
    def run_swift(self, text):
        swift = shutil.which("swift")
        if not swift:
            self.skipTest("Swift unavailable")
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "main.swift"
            path.write_text(text)
            subprocess.run([swift, str(path)], check=True, timeout=30)

    def test_swipe_rail_thresholds_and_motion(self):
        rail = source("submodules/TelegramUI/Components/Chat/ChatMessageSwipeToReplyNode/Sources/ChatSwipeSelection.swift")
        self.run_swift(SWIFT_GEOMETRY_IMPORTS + rail + """
for threshold: CGFloat in [45, 60] {
    var gesture = ChatSwipeSelection()
    func move(_ distance: CGFloat, _ y: CGFloat) {
        gesture.update(translation: CGPoint(x: -distance, y: y), threshold: threshold)
    }
    move(threshold - 1, -70)
    precondition(!gesture.isOpen)
    precondition(gesture.releasedIndex(ended: true, horizontal: 100, threshold: threshold) == nil)
    move(threshold, 40)
    precondition(gesture.isOpen && gesture.offset == 0)
    for (dy, expected) in [(13, 0), (14, 1), (8, 1), (7, 0), (-14, -1), (-8, -1), (-7, 0), (-20, -1), (20, 1)] {
        move(threshold + 10, 40 + CGFloat(dy))
        precondition(gesture.offset == expected)
        precondition(gesture.releasedIndex(ended: true, horizontal: -threshold, threshold: threshold) == expected + 1)
    }
    precondition(gesture.releasedIndex(ended: false, horizontal: -100, threshold: threshold) == nil)
    precondition(gesture.releasedIndex(ended: true, horizontal: -threshold + 7, threshold: threshold) == nil)
    move(threshold - 6, 60)
    precondition(gesture.isOpen && gesture.offset == 1)
    move(threshold - 7, 60)
    precondition(!gesture.isOpen && gesture.offset == 0)
    move(threshold, -90)
    precondition(gesture.isOpen && gesture.offset == 0)
}
let initialSize = ChatSwipeMotion.growth(at: 0)
precondition(initialSize.width == 0 && initialSize.height == 0)
precondition(ChatSwipeMotion.growth(at: 0.26).height > 1)
let finalSize = ChatSwipeMotion.growth(at: 1)
precondition(finalSize.width == 1 && finalSize.height == 1)
precondition(ChatSwipeMotion.pulse(at: 0.6) == 0)
for hz in [60, 120] {
    var previousWidth: CGFloat = 0
    for frame in 0...hz {
        let sample = ChatSwipeMotion.growth(at: Double(frame) / Double(hz))
        precondition(sample.width >= previousWidth && sample.width <= 1)
        precondition(sample.height >= 0 && sample.height < 1.13)
        previousWidth = sample.width
    }
}
""")

    def test_native_wall_panes(self):
        base = "submodules/TelegramUI/Components/PeerInfo/PeerInfoPaneNode/Sources/"
        panes = source(base + "PeerInfoPaneNode.swift")
        keys = panes[panes.index("public enum PeerInfoPaneKey"):panes.index("public struct PeerInfoStatusData")]
        core = source("submodules/TelegramCore/Sources/SyncCore/SyncCore_CachedUserData.swift")
        tabs = core[core.index("public enum TelegramProfileTab"):core.index("extension TelegramProfileTab")]
        available = source(base + "PeerInfoAvailablePanes.swift")
        wall = available[available.index("public func peerInfoPanesWithWall"):available.index("/// Whether the profile has stories")]
        colors = available[available.index("public func profilePaneUsesProfileColor"):]
        swipe = source(base + "PeerInfoTabSwipe.swift").replace("import UIKit", "")
        self.run_swift(SWIFT_GEOMETRY_IMPORTS + tabs + keys + wall + colors + swipe + """
precondition(PeerInfoPaneKey.storyArchive.rawValue == 16 && PeerInfoPaneKey.wall.tab == nil)
precondition(peerInfoPanesWithWall(nil, isMyProfile: true, hasChannel: true) == nil)
precondition(peerInfoPanesWithWall([], isMyProfile: false, hasChannel: false) == [])
precondition(peerInfoPanesWithWall([], isMyProfile: false, hasChannel: true) == [.wall])
precondition(peerInfoPanesWithWall([.stories, .gifts, .storyArchive], isMyProfile: true, hasChannel: false) == [.stories, .gifts, .wall, .storyArchive])
let panes: [PeerInfoPaneKey] = [.media, .wall, .files, .music]
precondition(peerInfoPanesWithWall([.media, .files, .music], isMyProfile: false, hasChannel: true) == panes)
precondition(peerInfoPanesWithWall(panes, isMyProfile: false, hasChannel: true) == panes)
precondition(peerInfoTabSwipe(availablePanes: panes, currentKey: .media, transitionFraction: -0.5)?.neighbour == .wall)
precondition(peerInfoTabSwipe(availablePanes: panes, currentKey: .wall, transitionFraction: 0.5)?.neighbour == .media)
precondition(PeerInfoPaneKey.wall.isChat && !profilePaneUsesProfileColor(.wall))
precondition(PeerInfoPaneKey.guestbook.tab == nil && !PeerInfoPaneKey.guestbook.isChat)
precondition(peerInfoPanesWithGuestbook(nil) == nil)
precondition(peerInfoPanesWithGuestbook([]) == [.guestbook])
precondition(peerInfoPanesWithGuestbook([.stories, .gifts, .files]) == [.stories, .gifts, .guestbook, .files])
precondition(peerInfoPanesWithGuestbook([.music, .media, .links]) == [.music, .media, .guestbook, .links])
let withBook: [PeerInfoPaneKey] = [.media, .wall, .guestbook, .files, .music]
precondition(peerInfoPanesWithGuestbook(panes) == withBook && peerInfoPanesWithGuestbook(withBook) == withBook)
precondition(peerInfoTabSwipe(availablePanes: withBook, currentKey: .wall, transitionFraction: -0.5)?.neighbour == .guestbook)
""")

    def test_message_outline_round_trip_and_old_preferences(self):
        source_data = source("submodules/TelegramPresentationData/Sources/PresentationData.swift")
        prefs = source("submodules/TelegramUIPreferences/Sources/PresentationThemeSettings.swift")
        mode = source("submodules/TelegramUIPreferences/Sources/BubblelessThemeSettings.swift")
        coding_key = source("submodules/TelegramCore/Sources/TelegramEngine/Utils/StringCodingKey.swift")
        corners = source_data.split("public struct PresentationChatBubbleCorners:", 1)[1].split("\n}", 1)[0]
        settings = prefs[prefs.index("public struct PresentationChatBubbleSettings:"):prefs.index("public struct PresentationThemeSettings:")]
        switch_mode = mode[mode.index("mutating func setMessageBubbleMode"):mode.index("var currentModeTheme:")]
        self.run_swift(SWIFT_GEOMETRY_IMPORTS + coding_key + """
struct EngineMemoryBuffer { let data: Data }
struct EnginePostboxDecoder { let buffer: EngineMemoryBuffer }
enum EngineAdaptedPostboxDecoder { struct RawObjectData: Codable { let data: Data } }
public struct PresentationThemeReference: Equatable {
    let value: Data
    init(decoder: EnginePostboxDecoder) { value = decoder.buffer.data }
    init(_ id: UInt8) { value = Data([id]) }
}
struct EnginePostboxEncoder {
    func encodeObjectToRawData(_ ref: PresentationThemeReference) -> EngineAdaptedPostboxDecoder.RawObjectData {
        .init(data: ref.value)
    }
}
""" + settings + "public struct PresentationChatBubbleCorners:" + corners + """
}
struct Preferences {
    var chatBubbleSettings: PresentationChatBubbleSettings
    let theme = PresentationThemeReference(1)
    let automaticThemeSwitchSetting = (theme: PresentationThemeReference(2), enabled: true)
""" + switch_mode + """
}
let legacy = try JSONDecoder().decode(PresentationChatBubbleSettings.self, from: Data("{}".utf8))
precondition(legacy.bubbleMode && !legacy.bubblelessOutline)
var prefs = Preferences(chatBubbleSettings: legacy)
prefs.setMessageBubbleMode(false, outlined: true)
let encoded = try JSONEncoder().encode(prefs.chatBubbleSettings)
let restored = try JSONDecoder().decode(PresentationChatBubbleSettings.self, from: encoded)
precondition(restored == prefs.chatBubbleSettings && restored.bubblelessTheme == prefs.theme)
let outlined = PresentationChatBubbleCorners(settings: restored)
precondition(outlined.bubblelessOutline && !outlined.bubbleMode)
prefs.chatBubbleSettings.bubblelessTheme = PresentationThemeReference(3)
prefs.setMessageBubbleMode(false)
precondition(prefs.chatBubbleSettings.bubblelessTheme == PresentationThemeReference(3))
precondition(!prefs.chatBubbleSettings.bubblelessOutline)
prefs.setMessageBubbleMode(true, outlined: true)
precondition(prefs.chatBubbleSettings.bubbleMode && !prefs.chatBubbleSettings.bubblelessOutline)
""")

    def test_bot_warning_confirmation_and_opt_out(self):
        settings = source("Swiftgram/SGSimpleSettings/Sources/NortGramBotWarnings.swift")
        ui = source("submodules/PresentationDataUtils/Sources/AlertTheme.swift")
        action = ui[ui.index("public enum NortGramBotAction"):ui.index("public func textAlertController(")]
        self.run_swift(settings + """
enum AyuGramSettings { static let didChange = Notification.Name("test") }
public struct Signal<T, E> {}
public enum NoError {}
public struct PresentationData {
    let strings = (baseLanguageCode: "ru", Conversation_OpenBotLinkOpen: "Open", Common_Cancel: "Cancel")
}
struct DataSource { func with<T>(_ f: (PresentationData) -> T) -> T { f(PresentationData()) } }
public struct AccountContext {
    struct ID { let int64: Int64 }
    struct Account { let id: ID }
    struct Shared { let currentPresentationData = DataSource() }
    let sharedContext = Shared()
    let account: Account
}
struct TextAlertAction {
    enum Style { case defaultAction, genericAction }
    let type: Style
    let title: String
    let action: () -> Void
}
public class ViewController {
    var actions = [TextAlertAction]()
}
enum Layout { case vertical }
func i18n(_ key: String, _ locale: String) -> String { key }
func textAlertController(context: AccountContext, updatedPresentationData: (initial: PresentationData, signal: Signal<PresentationData, NoError>)?, title: String?, text: String, actions: [TextAlertAction], actionLayout: Layout, dismissOnOutsideTap: Bool) -> ViewController {
    let alert = ViewController()
    alert.actions = actions
    return alert
}
""" + action + """
let id = Int64.random(in: 1...Int64.max - 1)
let context = AccountContext(account: .init(id: .init(int64: id)))
let key = "nortgram.botWarnings.disabled." + String(id)
defer { UserDefaults.standard.removeObject(forKey: key) }
var proceeded = 0
func show(_ action: NortGramBotAction) -> ViewController? {
    action.alert(context: context, updatedPresentationData: nil, proceed: { proceeded += 1 })
}
let first = show(.open)!
precondition(show(.open) == nil && proceeded == 0)
first.actions[2].action()
precondition(NortGramBotWarnings.needsReminder(account: id) && proceeded == 0)
show(.send)!.actions[0].action()
precondition(proceeded == 1 && NortGramBotWarnings.enabled(account: id))
precondition(show(.open) == nil && proceeded == 2)
precondition(NortGramBotWarnings.needsReminder(account: id + 1))
NortGramBotWarnings.setEnabled(true, account: id)
show(.open)!.actions[1].action()
precondition(UserDefaults.standard.bool(forKey: key) && proceeded == 3)
precondition(show(.send) == nil && proceeded == 4)
NortGramBotWarnings.setEnabled(true, account: id)
precondition(NortGramBotWarnings.needsReminder(account: id))
""")

    def test_native_image_export_selected_albums(self):
        history = source("submodules/TelegramUI/Sources/ChatHistoryListNode.swift")
        export = history[history.index("func exportChatImage("):history.index("public func messageGroupInCurrentHistoryView(")]
        group = export[export.index("var groups: [[EngineMessage]]"):export.index("imageExport(context,")]
        self.run_swift("""
struct EngineMessage {
    struct ID { let namespace: Int; let value: Int }
    let id: ID
    let groupingKey: Int?
    init(_ value: Int, _ key: Int?, _ namespace: Int = 0) {
        id = ID(namespace: namespace, value: value)
        groupingKey = key
    }
    func _asMessage() -> EngineMessage { self }
}
let messages = [EngineMessage(1, nil), EngineMessage(2, nil), EngineMessage(3, 10),
                EngineMessage(5, 10), EngineMessage(6, 10, 1), EngineMessage(7, 11)]
""" + group + """
precondition(groups.map { group in group.map { $0.id.value } } == [[1], [2], [3, 5], [6], [7]])
""")
        for token in ("ChatMessageItemImpl(", "selection: .none", "interaction.isImageExport = true",
                      "groups.reversed()", "attributes.isPlaying = false"):
            self.assertIn(token, export)
        menu = source("submodules/TelegramUI/Sources/Chat/ChatControllerSkygramMenu.swift")
        for token in ("!message.containsSecretMedia", "!message._asMessage().isCopyProtected()",
                      "self.selectedMessageIds == ids", "messages.count == ids.count", "Namespaces.Peer.SecretChat"):
            self.assertIn(token, menu)
        renderer = source("Swiftgram/SGSettingsUI/Sources/SkygramChatImageExport.swift")
        self.assertIn("nodeConfiguredForParams", renderer)
        self.assertIn("canvas.view.drawHierarchy", renderer)
        self.assertNotIn("[медиа]", renderer)

    def test_bot_warning_targets_and_mentions(self):
        ui = source("submodules/TelegramUI/Sources/Chat/NortGramBotWarning.swift")
        cases = ui[ui.index("extension ResolvedUrl"):ui.index("    init(input: NSAttributedString)")]
        mentions = ui[ui.index("    init(text: String, entities:"):ui.index("extension NSAttributedString")]
        self.run_swift("""
import Foundation
struct TelegramUser { let id: Int; let botInfo: Bool?; let name: String }
enum EnginePeer {
    typealias Id = Int
    case user(TelegramUser), group
    var id: Int { if case let .user(user) = self { return user.id }; return -1 }
    var addressName: String? { if case let .user(user) = self { return user.name }; return nil }
}
enum ChatPresentationInputQueryResult {
    case contextRequestResult(EnginePeer?, Int?), mentions([EnginePeer]), other
}
enum Navigation { case withBotStartPayload, withAttachBot, withBotApp, chat }
enum ResolvedUrl {
    case peer(Any?, Navigation), botStart, groupBotStart, botInvite, startAttach, gameStart, other
}
enum Kind { case Mention, BotCommand, TextMention(Int), Code, Url }
struct MessageTextEntity { let range: Range<Int>; let type: Kind }
""" + cases + mentions + """
let guest = TelegramUser(id: 5, botInfo: true, name: "GuestBot")
let human = TelegramUser(id: 6, botInfo: nil, name: "GuestBot")
precondition(ResolvedUrl.peer(guest, .chat).nortGramOpensBot)
precondition(!ResolvedUrl.peer(human, .chat).nortGramOpensBot)
precondition(!ResolvedUrl.peer(nil, .chat).nortGramOpensBot)
precondition(!ResolvedUrl.other.nortGramOpensBot)
for target in [ResolvedUrl.botStart, .groupBotStart, .botInvite, .gameStart, .startAttach, .peer(nil, .withBotApp)] {
    precondition(target.nortGramOpensBot)
}
let text = "🌙 @guestbot /go@Tools @skip"
let mentions = NortGramBotMentions(text: text, entities: [
    .init(range: 3..<12, type: .Mention), .init(range: 13..<22, type: .BotCommand),
    .init(range: 23..<28, type: .Code), .init(range: 33..<55, type: .Mention)
])
precondition(mentions.names == ["guestbot", "Tools"])
precondition(mentions.matchesKnownBot(in: [.contextRequestResult(.user(guest), nil)], selected: []))
precondition(mentions.matchesKnownBot(in: [], selected: [.user(guest)]))
precondition(!mentions.matchesKnownBot(in: [.mentions([.user(human), .group])], selected: []))
let byId = NortGramBotMentions(text: "Name", entities: [.init(range: 0..<4, type: .TextMention(5))])
precondition(byId.matchesKnownBot(in: [.mentions([.user(guest)])], selected: []))
precondition(!byId.matchesKnownBot(in: [.mentions([.user(human)])], selected: []))
""")

    def test_bot_warning_before_side_effects(self):
        base = "submodules/TelegramUI/Sources/"
        controller = source(base + "Chat/ChatControllerLoadDisplayNode.swift")
        inline = controller.split("}, sendContextResult:", 1)[1].split("}, sendBotCommand:", 1)[0]
        self.assertLess(inline.index("confirmBotAction(.send)"), inline.index("presentPaidMessageAlertIfNeeded"))
        self.assertLess(inline.index("confirmBotAction(.send)"), inline.index("enqueueChatContextResult"))
        node = source(base + "ChatControllerNode.swift").split("func sendCurrentMessage(", 1)[1]
        self.assertLess(node.index("nortGramMentionsBot"), node.index("justSentTextMessage = true"))
        self.assertIn("textInputPanelNode.inputTextState.content == draft.effectiveInputState.content", node)
        self.assertIn("textMessageRefused()", node)
        self.assertIn("guestChatAttribute", node)
        peers = source("submodules/TelegramCore/Sources/TelegramEngine/Peers/TelegramEnginePeers.swift")
        check = peers.split("func nortGramMentionsBot(", 1)[1].split("public func resolvePeerByName", 1)[0]
        self.assertNotIn("network.", check)
        self.assertNotIn("resolvePeerByName(", check)
        for lang in ("ru", "en"):
            strings = source(f"Swiftgram/SGStrings/Strings/{lang}.lproj/SGLocalizable.strings")
            self.assertEqual(strings.count('"NortGram.BotWarning" ='), 1)

    def test_imessage_portrait_outside_name(self):
        source_text = source("submodules/TelegramUI/Components/ChatTitleView/Sources/ChatTitleComponent.swift")
        layout = source_text[source_text.index("struct ChatTitlePortraitLayout {"):source_text.index("public final class ChatNavigationBarTitleView:")]
        self.run_swift(SWIFT_GEOMETRY_IMPORTS + layout + """
for height: CGFloat in [44, 56, 60, 68, ChatTitlePortraitLayout.height] {
    for available: CGFloat in [110, 150, 225, 390] {
        let width = available - ChatTitlePortraitLayout.leadingSpace(height: height)
        for label: CGFloat in [16, 20, 32, 38] {
            let layout = ChatTitlePortraitLayout(width: width, height: height, labelHeight: label)
            let bounds = CGRect(origin: .zero, size: layout.size)
            precondition(layout.size.width == available && layout.size.height == height)
            precondition(bounds.contains(layout.name) && bounds.contains(layout.photo))
            precondition(layout.photo.width == 44 && layout.photo.height == 44)
            precondition(layout.name.height >= label && !layout.photo.intersects(layout.name))
            if height == ChatTitlePortraitLayout.height {
                precondition(layout.photo.maxY + 4 <= layout.name.minY)
                precondition(abs(layout.photo.midX - layout.name.midX) <= 0.5)
            } else {
                precondition(layout.photo.maxX + 4 <= layout.name.minX)
            }
        }
    }
}
""")
        self.assertIn("self.portraitButton.addSubview(view)", source_text)
        self.assertIn("self.component?.portraitTapped?()", source_text)

    def test_tailless_chat_bubbles_keep_timestamp(self):
        data = source("submodules/TelegramPresentationData/Sources/PresentationData.swift")
        corners = data[data.index("public struct PresentationChatBubbleCorners:"):data.index("    /// The corners the app's presentation data")]
        self.run_swift("import Foundation\n" + corners + """
}
var chat = PresentationChatBubbleCorners(mainRadius: 16, auxiliaryRadius: 5, mergeBubbleCorners: true)
chat.hasTails = false
precondition(!chat.hidesMessageStatus)
let square = PresentationChatBubbleCorners(mainRadius: 6, auxiliaryRadius: 3, mergeBubbleCorners: true, hasTails: false)
precondition(!square.hidesMessageStatus)
var feed = square
feed.hidesMessageStatus = true
precondition(feed != square && feed.hidesMessageStatus && !feed.hasTails)
""")
        for node in ("ChatMessageTextBubbleContentNode", "ChatMessageRichDataBubbleContentNode", "ChatMessageAttachedContentNode"):
            body = source(f"submodules/TelegramUI/Components/Chat/{node}/Sources/{node}.swift")
            self.assertNotIn("chatBubbleCorners.hasTails", body)
            self.assertEqual(body.count("chatBubbleCorners.hidesMessageStatus"), 2 if node == "ChatMessageAttachedContentNode" else 1)
            self.assertIn("hidesIncomingStatus", body)
        self.assertIn("hidesMessageStatus: true", source("submodules/TelegramUI/Sources/SharedAccountContext.swift"))

    def test_round_zoom_below_preview(self):
        layout = source("submodules/TelegramUI/Components/VideoMessageCameraScreen/Sources/VideoMessageCameraLayout.swift")
        geometry = layout[layout.index("func videoMessageCameraPreviewFrameAbovePanel("):layout.index("/// Whether the round preview on a phone")]
        self.run_swift(SWIFT_GEOMETRY_IMPORTS + """
func floorToScreenPixels(_ value: CGFloat) -> CGFloat { floor(value * 3) / 3 }
""" + geometry + """
let cases: [(CGRect, CGFloat, CGFloat)] = [
    (CGRect(x: 12, y: 145, width: 369, height: 369), 70, 756),
    (CGRect(x: 12, y: 92, width: 358, height: 358), 12, 272),
    (CGRect(x: 44, y: 110, width: 369, height: 369), 24, 408),
    (CGRect(x: 12, y: 34, width: 296, height: 296), 32, 305)
]
for (frame, top, panel) in cases {
    let layout = videoMessageCameraZoomLayout(preview: frame, topY: top, panelTop: panel)!
    precondition(layout.preview.minY >= top && layout.preview.width == layout.preview.height)
    precondition(abs(layout.preview.midX - frame.midX) < 0.5)
    precondition(abs(layout.zoom.midX - layout.preview.midX) < 0.5)
    precondition(layout.zoom.minY == layout.preview.maxY + 10 && layout.zoom.height == 44)
    precondition(layout.zoom.maxY <= panel - 56)
    if panel == 756 { precondition(layout.preview == frame) }
}
precondition(videoMessageCameraZoomLayout(preview: CGRect(x: 0, y: 0, width: 300, height: 300), topY: 24, panelTop: 140) == nil)
""")

    def test_round_zoom_hardware_limit_and_ramp(self):
        src = source("submodules/Camera/Sources/RoundVideoZoom.swift")
        code = src[src.index("public func roundVideoZoomLimit"):src.index("public func roundVideoMaximumZoom")]
        code += src[src.index("public func roundVideoRampRate"):]
        self.run_swift("import Foundation\n" + code + """
precondition(roundVideoZoomLimit(available: 61, threshold: 1, lenses: []) == 3)
precondition(roundVideoZoomLimit(available: 61, threshold: 2, lenses: [1, 5]) == 5)
precondition(roundVideoZoomLimit(available: 1.8, threshold: 6, lenses: [3]) == 1.8)
precondition(roundVideoZoomLimit(available: 61, threshold: 60, lenses: [1, 3]) == 5)
precondition(roundVideoRampRate(from: 1, to: 2) == roundVideoRampRate(from: 2, to: 1))
precondition(roundVideoRampRate(from: 1, to: 5) > roundVideoRampRate(from: 1, to: 2))
""")

    def test_subtitle_files_and_seek(self):
        src = source("submodules/GalleryUI/Sources/Items/NortGramSubtitles.swift")
        code = src[src.index("struct NortGramCue"):src.index("final class NortGramSubtitles")]
        self.run_swift("import Foundation\n" + code + r'''
let cues = NortGramCue.parse("WEBVTT\r\n\r\n00:03.200 --> 00:04.000 align:start\r\nB\r\n\r\n1\r\n00:00:01,000 --> 00:00:02,300\r\n<b>А</b>\r\nЕщё\r\n\r\n00:99.000 --> 01:02.000\r\nBad")
precondition(cues.count == 2)
precondition(NortGramCue.active(cues, at: 0.99) == nil)
precondition(NortGramCue.active(cues, at: 3.2) == "B")
precondition(NortGramCue.active(cues, at: 1.0) == "А\nЕщё")
precondition(NortGramCue.active(cues, at: 2.3) == nil)
precondition(NortGramCue.active([], at: 100) == nil)
''')

    def test_inline_values_and_entity_exclusions(self):
        src = source("submodules/TelegramUI/Components/Chat/ChatMessageTextBubbleContentNode/Sources/ChatMessageTextBubbleContentNode.swift")
        code = src[src.index("private enum NortGramInlineValue"):]
        self.run_swift("""
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
struct MessageTextEntity { let range: Range<Int> }
typealias UIColor = String
extension NSAttributedString.Key {
    static let foregroundColor = Self("color")
    static let underlineStyle = Self("underline")
}
enum NSUnderlineStyle: Int { case single = 1 }
""" + code + """
func result(_ text: String) -> String {
    var output = ""
    NortGramInlineValue.convert(text, russian: true) { output = $0 }
    return output
}
precondition(result("10 km").contains("мили"))
precondition(result("32 °F").contains("0 °C"))
precondition(result("12:30 МСК").contains("→"))
precondition(result("25:10 UTC").isEmpty)
let key = NortGramInlineValue.key
let input = NSAttributedString(string: "12 кг · 40 EUR · $15")
let out = NortGramInlineValue.decorate(input, color: "red", entities: [MessageTextEntity(range: 0..<5)])
precondition(out.attribute(key, at: 1, effectiveRange: nil) == nil)
precondition(out.attribute(key, at: 8, effectiveRange: nil) as? String == "40 EUR")
precondition(out.attribute(key, at: 18, effectiveRange: nil) as? String == "$15")
""")

    def test_material_tones(self):
        src = source("Swiftgram/SGSimpleSettings/Sources/ThemeTokensPresets.swift")
        code = src[src.index("struct DesignTonalPalette"):src.index("enum ThemeTokensPresets")]
        self.run_swift("""
import Foundation
struct UIColor {
    let red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat
    func getRed(_ r: inout CGFloat, green g: inout CGFloat, blue b: inout CGFloat, alpha a: inout CGFloat) {
        r = red; g = green; b = blue; a = alpha
    }
    var luminance: Double {
        func linear(_ v: CGFloat) -> Double { v < 0.04045 ? Double(v / 12.92) : pow(Double((v + 0.055) / 1.055), 2.4) }
        return linear(red) * 0.2126 + linear(green) * 0.7152 + linear(blue) * 0.0722
    }
}
""" + code + """
for seed in [UIColor(red: 0.1, green: 0.4, blue: 1, alpha: 1), UIColor(red: 0.8, green: 0.9, blue: 0.1, alpha: 1)] {
    let p = DesignTonalPalette(seed: seed, chroma: 1.7)
    var prev = -1.0
    for i in 0...100 {
        let l = p.tone(CGFloat(i)).luminance
        precondition(l > prev)
        prev = l
    }
    precondition(1.05 / (p.tone(40).luminance + 0.05) > 4.5)
    precondition((p.tone(80).luminance + 0.05) / (p.tone(20).luminance + 0.05) > 4.5)
}
""")

    def test_nortgram_zoom(self):
        src = source("submodules/TelegramUI/Components/VideoMessageCameraScreen/Sources/VideoMessageCameraScreen.swift")
        code = src[src.index("private func nortGramZoomStops"):src.index("private final class NortGramRoundZoom")]
        self.run_swift("import Foundation\n" + code + """
precondition(nortGramZoomStops(minimum: 0.5, maximum: 10, ultraWide: true, switches: [1, 3], threshold: 2) == [0.5, 1, 2, 3])
precondition(nortGramZoomStops(minimum: 1, maximum: 4, ultraWide: false, switches: [0.5, 1, 5], threshold: 1) == [1, 4])
precondition(nortGramZoomStops(minimum: 1, maximum: 1, ultraWide: false, switches: [], threshold: 2) == [1])
precondition(nortGramZoomStops(minimum: 1, maximum: 3, ultraWide: true, switches: [2.5, 2.5], threshold: 2.51) == [1, 2.5])
precondition(nortGramZoomStops(minimum: 1, maximum: .nan, ultraWide: false, switches: [], threshold: 0).isEmpty)
""")

    def test_nortgram_format(self):
        node = source("submodules/TelegramUI/Sources/ChatControllerNode.swift")
        self.run_swift("""
import Foundation
extension NSAttributedString.Key {
    static let link = Self("link")
}
enum ChatTextInputAttributes {
    static let bold = NSAttributedString.Key("bold")
    static let italic = NSAttributedString.Key("italic")
    static let strikethrough = NSAttributedString.Key("strike")
    static let allAttributes = [bold, italic, strikethrough]
}
""" + node[node.index("private func nortGramFormat"):] + """
let result = nortGramFormat(NSAttributedString(string: "🌊 *да*, _нет_ ~слово~!", attributes: [.init("font"): "regular"]))
precondition(result.string == "🌊 да, нет слово!")
for (word, key) in zip(["да","нет","слово"], ChatTextInputAttributes.allAttributes) {
    precondition(result.attribute(key, at: (result.string as NSString).range(of: word).location, effectiveRange: nil) != nil)
}
for text in ["**abc**", "x_y_z", "https://example.com/_foo_", "`*код*`", "* пробел *"] {
    precondition(nortGramFormat(NSAttributedString(string: text)).string == text)
}
for key in [NSAttributedString.Key.link, ChatTextInputAttributes.bold] {
    precondition(nortGramFormat(NSAttributedString(string: "*abc*", attributes: [key: true])).string == "*abc*")
}
""")

    def test_group_account_picker(self):
        chat = "submodules/TelegramUI/Sources/Chat/"
        menu = source(chat + "ChatControllerSkygramMenu.swift")
        picker = menu.split("// Telegram's sendAs list", 1)[1]
        for guard in ("SkygramChatLock.isLocked", "AyuGramHiddenChats.shared.phraseId",
                      "SkygramLocalFolders.protectedPeers", "testingEnvironment ==",
                      "self.skygramCanChooseAccount", "login.context === self.context"):
            self.assertIn(guard, picker)
        self.assertEqual(picker.count("self.groupLogins(id)"), 2)
        self.assertIn("ChatControllerImpl(context: target, chatLocation: .peer(id: id))", picker)
        self.assertIn("navigation.popToViewController(previous", picker)
        self.assertIn("navigation.replaceController(self, with: chat", picker)
        self.assertNotIn("switchToAccount", picker)
        self.assertNotIn("updatePeerSendAsPeer", picker)
        self.assertIn("chooseSkygramGroupAccount()", source(chat + "ChatControllerLoadDisplayNode.swift"))
        self.assertIn("customSubtitle: label", source(chat + "UpdateChatPresentationInterfaceState.swift"))
        policy = picker.split("private static func writableGroup", 1)[1].split("func observeSkygramGroupAccounts", 1)[0]
        self.run_swift("""
enum Rights { case banSendText }
enum Membership { case Member, Left }
enum Participation { case member, kicked }
enum Info { case group, broadcast }
struct Group {
    var membership = Membership.Member
    var migrationReference: Int? = nil
    var banned = false
    func hasBannedPermission(_ right: Rights) -> Bool { banned }
}
struct Channel {
    var info = Info.group
    var isForumOrMonoForum = false
    var participationStatus = Participation.member
    var banned = false
    func hasBannedPermission(_ right: Rights) -> Int? { banned ? 1 : nil }
}
enum EnginePeer { case legacyGroup(Group), channel(Channel), user, restricted }
func canSendMessagesToPeer(_ peer: EnginePeer) -> Bool {
    if case .restricted = peer { return false }
    return true
}
func writableGroup""" + policy + """
precondition(writableGroup(.legacyGroup(Group())))
precondition(writableGroup(.channel(Channel())))
precondition(!writableGroup(.user))
precondition(!writableGroup(.restricted))
precondition(!writableGroup(.legacyGroup(Group(membership: .Left))))
precondition(!writableGroup(.legacyGroup(Group(migrationReference: 42))))
precondition(!writableGroup(.legacyGroup(Group(banned: true))))
precondition(!writableGroup(.channel(Channel(banned: true))))
precondition(!writableGroup(.channel(Channel(info: .broadcast))))
precondition(!writableGroup(.channel(Channel(isForumOrMonoForum: true))))
precondition(!writableGroup(.channel(Channel(participationStatus: .kicked))))
""")

    def test_nortgram_menu_routes(self):
        import re
        screen = source("Swiftgram/SGSettingsUI/Sources/AyuGramSettingsScreen.swift")
        pages = screen[screen.index("private enum AyuScreenSection"):screen.index("private enum AyuScreenToggle")]
        rows = screen.split("private func ayuScreenAllEntries(", 1)[1].split("return entries", 1)[0]
        links = re.findall(r"link: \.page\(\.(\w+)\)", rows)
        self.assertEqual(len(set(links)), len(links))
        sections = re.findall(r"entries\.append\(\.\w+\(id: [^,]+, section: \.(\w+)", rows)
        blocks = [v for i, v in enumerate(sections) if not i or v != sections[i-1]]
        self.assertEqual(len(blocks), len(set(blocks)))
        targets = ", ".join("." + link for link in links)
        visible = ", ".join("." + section for section in blocks)
        self.run_swift("""
enum AyuGramLegacySettingsLayout { static var isEnabled = false }
""" + pages + """
private let linked: [AyuScreenPage] = [""" + targets + """]
private let rows: [AyuScreenSection] = [""" + visible + """]
precondition(Set(linked) == Set(AyuScreenPage.subpages))
private let sections = linked.flatMap { $0.sections }
precondition(Set(sections).count == sections.count)
precondition(Set(sections).isDisjoint(with: AyuScreenPage.main.sections))
precondition(Set(rows).isSubset(of: Set(sections + AyuScreenPage.main.sections)))
precondition(AyuScreenPage.widgets.sections.contains(.weather))
precondition(AyuScreenPage.messages.sections.contains(.gestures))
precondition(AyuScreenPage.network.sections.contains(.storage))
AyuGramLegacySettingsLayout.isEnabled = true
precondition(Set(sections).isSubset(of: Set(AyuScreenPage.main.sections)))
""")
        provider = re.search(r"id: (\d+), section: .provider, link: .aiProvider", rows)[1]
        self.assertIn("page: .ai, searchID: " + provider, screen)

    def test_expandable_settings(self):
        screen = source("Swiftgram/SGSettingsUI/Sources/AyuGramSettingsScreen.swift")
        sections = screen[screen.index("private enum AyuScreenSection"):screen.index("private enum AyuScreenPage")]
        entries = screen[screen.index("private struct NortGramFavoriteChip"):screen.index("    static func <(lhs: AyuScreenEntry")]
        fold = screen[screen.index("private extension AyuScreenSection"):screen.index("private func ayuScreenEntries(")]
        self.run_swift(sections + """
private typealias ItemListSectionId = Int32
private typealias AyuScreenToggle = String
private typealias AyuGramPowerRule = String
private enum AyuScreenLink { case expand(AyuScreenSection, isOpen: Bool) }
private enum AyuScreenTint { case blue }
""" + entries.replace(": ItemListNodeEntry", "") + "}\n" + fold + """
private let rows: [AyuScreenEntry] = [
    .header(id: 1, section: .widgets, text: "Widgets"),
    .header(id: 2, section: .weather, text: "Weather"),
    .footer(id: 3, section: .weather, text: "City"),
    .header(id: 4, section: .widgetsList, text: "More"),
    .footer(id: 5, section: .widgetsList, text: "Music")
]
private func ids(_ state: [AyuScreenSection: Bool], target: Int? = nil) -> [Int] {
    compactSettingsRows(rows, expanded: state, searchID: target, russian: true).map { $0.stableId }
}
precondition(ids([:]) == [1,2])
precondition(ids([.weather: true]) == [1,2,3,4,5])
precondition(ids([:], target: 5) == [1,2,3,4,5])
precondition(ids([.weather: false], target: 5) == [1,2])
precondition(ids([.provider: true]) == [1,2])
""")

    def test_island_preview_and_privacy_routing(self):
        ui = "submodules/TelegramUI/Sources/"
        settings = source("Swiftgram/SGSettingsUI/Sources/AyuGramSettingsScreen.swift")
        self.assertEqual(settings.count("link: .page(.island)"), 1)
        self.assertIn('section: .interface, link: .page(.island), symbol: "capsule.fill"', settings)
        self.assertIn('case .islandPreview:', settings)
        self.assertIn('SkygramDetail.previewIsland', settings)
        controller = source(ui + 'NotificationContainerController.swift')
        self.assertIn("event.object as? Int64 == account", controller)
        self.assertIn("self.controllerNode.clearPrivateBanner()", controller)
        node = source(ui + 'NotificationContainerControllerNode.swift')
        self.assertIn("item is SkygramPreviewNotification || (item is ChatMessageNotificationItem", node)
        self.assertIn("topItemNode === expected", node)
        self.assertIn("topItemAndNode?.1 === containerNode", node)
        self.assertNotIn("island: island", node.split("func setBlocking(")[1])
        for path in [ui + "ApplicationContext.swift", ui + "SkygramLiquidTabBar.swift",
                     "Swiftgram/SGSettingsUI/Sources/SkygramWrappedController.swift"]:
            self.assertIn("SkygramLocalFolders.protectedPeers", source(path))

    def test_widget_order_sizes_events_and_live_status(self):
        model = source("Swiftgram/SGSimpleSettings/Sources/SkygramWidgetsSettings.swift")
        self.run_swift("import Foundation\nlet storage = UserDefaults(suiteName: UUID().uuidString)!\n" +
                       model.replace("UserDefaults.standard", "storage") + """
typealias Widgets = SkygramWidgetsSettings
storage.set(["music", "music", "invalid"], forKey: "skygram.widgets.order")
precondition(Widgets.order.first == "music" && Widgets.order.count == Widgets.identifiers.count)
Widgets.order = ["date"]
precondition(Widgets.order.first == "music")
Widgets.order = Array(Widgets.identifiers.reversed())
precondition(Widgets.order == Array(Widgets.identifiers.reversed()))
for size in [2, 0, 1] {
    Widgets.cycleSize("music")
    precondition(Widgets.size("music") == size && Widgets.size("date") == 1)
}
Widgets.currency = false
Widgets.weather = false
precondition(!Widgets.isVisible(searching: false))
Widgets.events = true
precondition(Widgets.isVisible(searching: false))
let day = Date()
Widgets.setEvent("  Test  ", account: 1, date: day)
precondition(Widgets.event(1, day) == "Test" && Widgets.event(2, day).isEmpty)
Widgets.setEvent("", account: 1, date: day)
precondition(Widgets.event(1, day).isEmpty)
let a = NSObject(), b = NSObject()
let live = SkygramLiveStatus.status(1)
live.recording(owner: a, active: true)
live.recording(owner: b, active: true)
live.recording(owner: a, active: false)
precondition(live.recordedSince != nil && SkygramLiveStatus.status(2).recordedSince == nil)
live.recording(owner: b, active: false)
live.update(owner: a, title: "Test", playing: true, downloads: 2, deadline: day, endOfTrack: false, toggle: {})
live.clear(owner: b)
precondition(live.title == "Test" && live.recordedSince == nil)
live.clear(owner: a)
precondition(live.title.isEmpty && live.downloads == 0 && live.deadline == nil)
""")

    def test_analysis_compatibility_and_privacy(self):
        self.run_swift(source("Swiftgram/SGSettingsUI/Sources/SkygramAIEndpoint.swift") + r"""
let body = NortGramChatRequest.analysis(system: "analyze", prompt: String(repeating: "а", count: 10000) + "last question", images: ["data:image/jpeg;base64,private-image"], maxTokens: 300, custom: true)
precondition(Set(body.keys) == ["messages"])
let payload = body["messages"] as! [[String: Any]]
precondition(payload.count == 2 && (payload[1]["content"] as! [[String: Any]]).count == 2)
let fallback = NortGramChatRequest.retry(body)!
let parts = fallback["messages"] as! [[String: String]]
precondition(parts.count == 1 && parts[0]["role"] == "user")
let text = parts[0]["content"]!
precondition(text.hasPrefix("analyze") && text.hasSuffix("last question") && text.count <= 9202)
precondition(!text.contains("private-image") && NortGramChatRequest.retry(fallback) == nil)
let builtin = NortGramChatRequest.analysis(system: "instructions", prompt: "hi", images: [], maxTokens: 300, custom: false)
precondition(builtin["max_tokens"] as? Int == 300)
let error = Data(#"{"error":{"code":"context_length_exceeded","message":"secret user data"}}"#.utf8)
let message = NortGramChatRequest.rejection(error, russian: true)!
precondition(message.contains("контекст") && !message.contains("secret"))
precondition(NortGramChatRequest.rejection(Data("secret".utf8), russian: false) == nil)
""")

    def test_deleted_bot_visibility_and_migration(self):
        settings = source("Swiftgram/SGSimpleSettings/Sources/AyuGramSettings.swift")
        extra = settings.split("public struct AyuGramExtraSettings:", 1)[1].split("public extension AyuGramSettings", 1)[0]
        core = source("submodules/TelegramCore/Sources/TelegramEngine/Messages/AyuGramDeletedChats.swift")
        policy = core.split("public extension Message {", 1)[1].split("/// A chat whose", 1)[0]
        self.run_swift("""
import Foundation
struct AyuGramSettings {
    static let shared = AyuGramSettings()
    var snapshot: Self { self }
    var ghostMode: Bool { false }
}
public struct AyuGramExtraSettings:""" + extra + """
struct TelegramUser { var botInfo: Bool? }
enum Flag { case AyuLocallyDeleted }
struct History { let deletedAt: Int? }
struct Message {
    var author: Any?
    var flags: [Flag] = []
    var ayuHistory: History? = nil
""" + policy + """
var settings = try JSONDecoder().decode(AyuGramExtraSettings.self, from: Data("{}".utf8))
precondition(!settings.hideDeletedBotMessages)
settings.hideDeletedBotMessages = true
let saved = try JSONEncoder().encode(settings)
let loaded = try JSONDecoder().decode(AyuGramExtraSettings.self, from: saved)
precondition(loaded.hideDeletedBotMessages)
let bot = TelegramUser(botInfo: true)
precondition(!Message(author: bot).isDeletedBotMessage)
precondition(!Message(author: TelegramUser(botInfo: nil), flags: [.AyuLocallyDeleted]).isDeletedBotMessage)
precondition(Message(author: bot, flags: [.AyuLocallyDeleted]).isDeletedBotMessage)
precondition(Message(author: bot, ayuHistory: History(deletedAt: 1)).isDeletedBotMessage)
""")
        self.assertIn("historySettings.hideDeletedBotMessages && entry.message.isDeletedBotMessage", source("submodules/TelegramUI/Sources/ChatHistoryEntriesForView.swift"))
        self.assertLess(core.index("remaining.append(id)"), core.index("let copies = hideBots"))

    def test_native_style_preview_and_mini_author(self):
        folder = "Swiftgram/SGSettingsUI/Sources/"
        for file in ("SkygramVisualStyleController.swift", "SkygramGlassSettingsController.swift"):
            self.assertIn("AyuGramConversationPreviewItem(", source(folder + file))
        self.assertIn("makeChatMessagePreviewItem(", source(folder + "AyuGramConversationPreviewItem.swift"))
        chat = "submodules/TelegramUI/Components/Chat/"
        item = source(chat + "ChatMessageItemImpl/Sources/ChatMessageItemImpl.swift")
        self.assertIn("usesMiniAuthor = true\n                hasAvatar = false", item)
        bubble = source(chat + "ChatMessageBubbleItemNode/Sources/ChatMessageBubbleItemNode.swift")
        self.assertLess(bubble.index("if item.usesMiniAuthor { hasAvatar = false }"), bubble.index("avatarInset = hasAvatar ?"))
        self.assertIn("item.usesMiniAuthor && authorNameString != nil", bubble)

    def test_ai_custom_providers(self):
        folder = "Swiftgram/SGSettingsUI/Sources/"
        assistant = source(folder + "AyuGramAssistant.swift")
        providers = assistant[assistant.index("struct AyuGramAssistantProvider {"):assistant.index("private struct AyuGramAssistantMessage {")]
        self.run_swift(source(folder + "SkygramAIEndpoint.swift") + """
        enum AyuGramSettings { static let didChange = Notification.Name("test") }
        var keys: [String: String] = [:]
        func ayuGramAssistantStoreKey(_ value: String, provider: String) -> Bool {
            keys[provider] = value
            return true
        }
        func ayuGramAssistantStoredKey(_ provider: String) -> String { keys[provider] ?? "" }
        func ayuGramAssistantClean(_ text: String) -> String { text }
        func i18n(_ key: String, _ locale: String) -> String { key }
        let isolatedSettings = UserDefaults(suiteName: UUID().uuidString)!
        """ + providers.replace("UserDefaults.standard", "isolatedSettings") + """
        typealias Config = AyuGramAssistantConfig
        typealias Provider = AyuGramAssistantProvider
        let nortgram = Provider.all.firstIndex { $0.id == "nortgram" }!
        Config.providerIndex = nortgram
        precondition(Config.current.model == "nortgram")
        Config.current.setModel("deepseek-reasoner")
        Config.providerIndex = Provider.all.firstIndex { $0.id == "gigachat" }!
        precondition(Config.current.model == "GigaChat-2" && Config.current.configurationError("ru") != nil)
        precondition(Config.recognition == nil)
        precondition(Config.current.setKey("test-recognition"))
        precondition(Config.recognition?.model == "GigaChat-2-Pro" && Config.current.model == "GigaChat-2")
        Config.current.setModel("GigaChat-2-Pro")
        Config.providerIndex = nortgram
        precondition(Config.current.model == "deepseek-reasoner" && Config.current.key.isEmpty)
        precondition(Config.recognition?.key == "test-recognition" && Config.current.provider.id == "nortgram")
        Config.current.setModel("")
        precondition(Config.current.model == "nortgram")
        let full = "https://example.org/v1/chat/completions"
        precondition(SkygramAIEndpoint.normalize(" HTTPS://Example.org:443/ ") == full)
        precondition(SkygramAIEndpoint.normalize(full + "/") == full)
        for bad in ["http://example.org", "https://", "https://me:pass@example.org", "https://example.org?key=x", "https://example.org/#x", "https://example.org:65536", "https://example.org/a/../b", "https://a b"] {
            precondition(!Provider.add(bad), bad)
        }
        let original = Provider.all.count
        precondition(Provider.add("https://example.org/v1"))
        let a = Config.current
        precondition(a.configurationError("ru") != nil)
        a.setModel("alpha")
        precondition(a.setKey("one"))
        precondition(Provider.add("https://example.org:8443/api/v1/"))
        let b = Config.current
        precondition(b.key.isEmpty && b.model.isEmpty)
        b.setModel("beta")
        precondition(Config.current.configurationError("en") == nil)
        precondition(b.setKey("two"))
        precondition(Provider.add(full))
        precondition(Provider.all.count == original + 2)
        precondition(Config.current.key == "one" && Config.current.model == "alpha")
        precondition(!b.provider.remove())
        precondition(a.provider.remove())
        precondition(Config.current.provider.id == "pollinations")
        precondition(Provider.add("https://example.org:8443/api/v1"))
        precondition(Config.current.key == "two" && Config.current.model == "beta")
        precondition(Provider.add(full))
        precondition(Config.current.key.isEmpty && Config.current.model.isEmpty)
        """)

    def test_ai_model_catalog(self):
        self.run_swift(source("Swiftgram/SGSettingsUI/Sources/SkygramAIEndpoint.swift") + """
        let endpoint = "https://example.org:8080/api/v1/chat/completions"
        precondition(SkygramAIModel.catalogURL(for: endpoint)?.absoluteString == "https://example.org:8080/api/v1/models")
        precondition(SkygramAIModel.catalogURL(for: "https://example.org/openai") == nil)
        precondition(SkygramAIModel.catalogURL(for: "http://example.org/v1/chat/completions") == nil)
        let input = #"{"data":[{"id":"a"},{"id":"z","name":"Zulu"},{"id":"a"},{"id":" "},false,{"id":7},{"id":"b","name":"Beta"}]}"#
        let models = SkygramAIModel.decode(Data(input.utf8), selected: "z")
        precondition(models.map { $0.id } == ["z", "a", "b"])
        precondition(models.map { $0.name } == ["Zulu", "a", "Beta"])
        precondition(SkygramAIModel.decode(Data("{}".utf8), selected: "").isEmpty)
        let list = #"{"data":[{"id":"GigaChat-2-Pro","type":"chat"},{"id":"check","type":"aicheck"},{"id":"embed","type":"embedder"},{"id":"render","output_modalities":["image"]},{"id":"vision","architecture":{"input_modalities":["text","image"]}}]}"#
        let filtered = SkygramAIModel.decode(Data(list.utf8), selected: "vision")
        precondition(filtered.map { $0.id } == ["vision", "GigaChat-2-Pro"])
        precondition(filtered.first?.detail(providerID: "openrouter", russian: true) == "Текст · Фото")
        precondition(SkygramAIModel.gigaChatPhotoSupport("GigaChat-2:1.0") == false)
        precondition(SkygramAIModel.gigaChatPhotoSupport("GigaChat-2-Max") == true)
        precondition(SkygramAIModel.gigaChatPhotoSupport("unknown") == nil)
        precondition(SkygramAIModel.catalogURL(for: "https://api.anthropic.com/v1/messages")?.absoluteString == "https://api.anthropic.com/v1/models")
        """)

    def test_assistant_activity_privacy(self):
        self.run_swift(source("Swiftgram/SGSettingsUI/Sources/SkygramAIEndpoint.swift") + r"""
        func summary(_ message: [String: Any]) -> String? {
            NortGramAIActivity.summary(["choices": [["message": message]]], secret: "sensitive")
        }
        precondition(summary(["reasoning_content": "raw", "reasoning": "raw", "tool_calls": ["secret"]]) == nil)
        precondition(summary(["reasoning_summary": "<think>hidden</think>"]) == nil)
        precondition(summary(["reasoning_summary": "  Reviewed sensitive sk-test Bearer foo  "]) == "Reviewed ••• ••• •••")
        precondition(summary(["reasoning_summary": String(repeating: "a", count: 1500)])?.count == 1200)
        """)

    def test_assistant_web_suggestion_policy(self):
        self.run_swift(source("Swiftgram/SGSettingsUI/Sources/NortGramWebSearch.swift") + r"""
typealias Web = NortGramWebSearch
for query in ["Какая погода завтра в Москве?", "Кто сейчас президент Франции?", "Какие последние новости науки?", "What is the current price of gold?"] {
    precondition(Web.requiresFreshFacts(query), query)
}
for query in ["Как решить уравнение?", "Напиши рассказ про завтра", "Что в моих сообщениях сегодня?", "Погода в Калининграде без интернета", "Кто сейчас @anna?", "What's my current balance?"] {
    precondition(!Web.requiresFreshFacts(query), query)
}
for input in ["user@example.org", "Сколько денег на карте 4111111111111111?", "API_KEY=secret", "пароль: test", "Кто я?\nсекрет", "What is https://example.org", "Без поиска скажи курс доллара"] {
    precondition(!Web.canSuggest(input), input)
}
precondition(Web.canSuggest("Что такое фермион?"))
precondition(Web.requested(by: "  [[WEB_SEARCH]]\n"))
precondition(Web.requested(by: "Я не уверен, что эта информация ещё актуальна."))
precondition(Web.requested(by: "I don't know how recently that changed."))
precondition(!Web.requested(by: "Ответ из примера [[WEB_SEARCH]]"))
precondition(!Web.requested(by: "[[WEB_SEARCH: ask something else]]"))
precondition(!Web.requested(by: "Земля вращается вокруг Солнца."))
""")

    def test_telegram_structured_tools(self):
        self.run_swift(source("Swiftgram/SGSettingsUI/Sources/NortGramTelegramCommand.swift") + r"""
typealias C = NortGramTelegramCommand
func route(_ text: String) -> C? { C.parse(text, contextual: true) }
precondition(route("Покажи мне непрочитанные чаты") == .unreadList)
precondition(route("Можешь показать настройки оформления?") == .settings(.appearance))
precondition(route("Покажи мои локальные папки") == .localFolders)
precondition(route("Отправь свой последний ответ @friend") == .sendPrevious("@friend"))
precondition(route("Отправь свой последний ответ в Избранное") == .sendPrevious("@me"))
precondition(route("Скажи @friend, что уже еду") == .peer(.send("уже еду"), "@friend"))
precondition(route("Не отправляй свой ответ @friend") == nil)
precondition(route("Отправь свой ответ @friend и @other") == .invalid)
precondition(route("Удали мой аккаунт Telegram") == .unavailable)
let args = #"{"action":"send","target":"@friend","value":"ОК"}"#
let call: [String: Any] = ["type": "function", "function": ["name": "telegram_action", "arguments": args]]
precondition(JSONSerialization.isValidJSONObject(C.toolDefinition))
precondition(C.arguments(["tool_calls":[call]]) == args)
precondition(C.arguments(["tool_calls":[call,call]]) == nil)
precondition(C.arguments(["tool_calls":[["function":["name":"other","arguments":args]]]]) == nil)
precondition(C.arguments(["content":args]) == nil)
let fence = String(repeating: String(UnicodeScalar(96)!), count: 3)
let wrapped = fence + "json\n" + args + "\n" + fence
precondition(C.proposal(wrapped, request: "Отправь @friend: ОК") == .peer(.send("ОК"), "@friend"))
precondition(C.proposal("Готово! " + wrapped, request: "Отправь @friend: ОК") == .invalid)
precondition(C.proposal(args, request: "Отправь @other: ОК") == .invalid)
precondition(C.proposal(args, request: "Отправь @friend: НЕТ") == .invalid)
precondition(C.proposal(#"{"action":"sendPrevious","target":"@friend","value":""}"#, request: "Напиши @friend") == .invalid)
""")

    def test_assistant_scoped_tools_and_rendering(self):
        ai = source("Swiftgram/SGSettingsUI/Sources/AyuGramAssistant.swift")
        action = ai.split("func nortGramInterpretTelegramRequest(", 1)[1].split("enum AyuGramAssistantPreferences", 1)[0]
        self.assertIn('body["tools"]', action)
        self.assertNotIn("chat.messages", action)
        self.assertIn("!$0.failed && !$0.localOnly", ai)
        self.assertIn("chat.messages.filter({ !$0.localOnly })", ai)
        self.assertIn("makeAssistantMessageItem(", ai)
        self.assertIn("makeMediaPickerScreen(", ai)
        self.assertIn("ChatInputDictationModels.makeMessageTranscriber", ai)
        self.assertIn("TelegramMediaFileAttribute.Audio(isVoice: true", ai)
        self.assertIn("self.photoSelection == selection", ai)
        continuation = ai.split("private func runWebSearch(", 1)[1].split("private func runImage(", 1)[0]
        start = continuation.split("if !continued {", 1)[1].split("self.requestStatus", 1)[0]
        self.assertIn("self.field.text =", start)
        self.assertIn("outgoing: true", start)
        self.assertEqual(continuation.count("outgoing: true"), 1)

    def test_web_search_scope_and_sources(self):
        folder = "Swiftgram/SGSettingsUI/Sources/"
        self.run_swift(source(folder + "NortGramWebSearch.swift") + r"""
typealias Web = NortGramWebSearch
precondition(Web.query("Найди в интернете: C++ и Swift") == "C++ и Swift")
precondition(Web.query("Поищи в сети правила") == "правила")
precondition(Web.query("Search the web for Swift") == "Swift")
precondition(Web.query("Напиши @friend: найди в интернете") == nil)
precondition(Web.query("Переведи: найди в интернете") == nil)
precondition(Web.query("Найди в чате Работа: отчёт") == nil)
precondition(Web.request(query: "пароль: 12345", russian: true) == nil)
precondition(Web.request(query: String(repeating: "a", count: 351), russian: false) == nil)
let req = Web.request(query: "C++ & Swift", russian: false)!
precondition(req.url?.host == "freeserp.ai" && req.url!.absoluteString.contains("C%2B%2B%20%26%20Swift"))
precondition(req.value(forHTTPHeaderField: "Authorization") == nil && !req.httpShouldHandleCookies)
let response = #"{"ok":true,"index":"web","results":[{"url":"tg://resolve?domain=user","title":"bad","snippet":"bad"},{"url":"https://user:pass@example.com/","title":"bad","snippet":"bad"},{"url":"https://example.com/a(b)","title":"Title","snippet":"<b>Snippet</b>"},{"url":"https://example.com/a(b)","snippet":"duplicate"}]}"#
let items = Web.sources(Data(response.utf8))
precondition(items.count == 1 && items[0].snippet == "Snippet")
precondition(Web.sources(Data("bad".utf8)).isEmpty)
let prompt = Web.messages(query: "question", sources: items)
precondition(prompt.count == 2 && prompt.last!["content"]!.contains("Snippet"))
let answer = Web.answer("Here [1] [fake](tg://evil)", sources: items, russian: true)
precondition(!answer.contains("tg://") && answer.contains("[1 · example.com](https://example.com/a%28b%29)"))
""")
        assistant = source(folder + "AyuGramAssistant.swift")
        search = assistant.split("private func runWebSearch(", 1)[1].split("private func runImage(", 1)[0]
        self.assertIn("NortGramWebSearch.messages(query:", search)
        for forbidden in ("chat.messages", "self.submit(", "NortGramTelegramCommand", "self.runImage("):
            self.assertNotIn(forbidden, search)

    def test_gigachat_transport(self):
        self.run_swift(source("Swiftgram/SGSettingsUI/Sources/NortGramGigaChat.swift") + r"""
        func requestBody(_ request: URLRequest) -> Data {
            if let body = request.httpBody {
                return body
            }
            guard let stream = request.httpBodyStream else {
                return Data()
            }
            stream.open()
            defer { stream.close() }
            var result = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                guard count > 0 else { break }
                result.append(contentsOf: buffer.prefix(count))
            }
            return result
        }

        final class MockGigaChat: URLProtocol, @unchecked Sendable {
            static var authorizations = 0
            static var deletions = 0
            static var audio = false
            static let id = "3a38b4c3-37db-431e-b6bb-d9b982c765e1"
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func stopLoading() {}
            override func startLoading() {
                let url = request.url!
                let authorization = request.value(forHTTPHeaderField: "Authorization")
                let content: String
                if url.path == "/api/v2/oauth" {
                    Self.authorizations += 1
                    precondition(url.host == "ngw.devices.sberbank.ru" && authorization == "Basic test")
                    precondition(requestBody(request) == Data("scope=GIGACHAT_API_PERS".utf8))
                    content = #"{"access_token":"mock-access","expires_at":4102444800000}"#
                } else {
                    precondition(url.host == "api.giga.chat" && authorization == "Bearer mock-access")
                    switch url.path {
                    case "/v1/files":
                        let form = String(decoding: requestBody(request), as: UTF8.self)
                        Self.audio = form.contains("input.m4a")
                        precondition(Self.audio ? form.contains("audio/x-m4a") : form.contains("input.txt"))
                        content = "{\"id\":\"\(Self.id)\"}"
                    case "/v1/chat/completions":
                        let body = try! JSONSerialization.jsonObject(with: requestBody(request)) as! [String: Any]
                        precondition(body["model"] as? String == "GigaChat-2-Pro")
                        if Self.audio { precondition(body["function_call"] == nil) }
                        else { precondition(body["function_call"] as? String == "auto") }
                        let messages = body["messages"] as! [[String: Any]]
                        if messages.first?["attachments"] != nil {
                            precondition(messages.first?["attachments"] as? [String] == [Self.id])
                            content = #"{"choices":[{"message":{"content":"OK"}}]}"#
                        } else {
                            content = #"{"choices":[{"message":{"content":"<img src=\"\#(Self.id)\"/>"}}]}"#
                        }
                    case "/v1/files/\(Self.id)/content":
                        precondition(request.httpMethod == "GET")
                        content = "image"
                    case "/v1/files/\(Self.id)/delete":
                        Self.deletions += 1
                        content = "{}"
                    default: fatalError("Unexpected route")
                    }
                }
                client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(content.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockGigaChat.self]
        let service = NortGramGigaChat(session: URLSession(configuration: configuration))
        let parts: [[String: Any]] = [["type": "text", "text": "test"], ["type": "file", "extension": "txt", "file": Data("file".utf8)]]
        let reply = try await service.complete(key: "test", model: "GigaChat-2-Pro", body: ["messages": [["role": "user", "content": parts]]])
        precondition(reply.text == "OK")
        let image = try await service.complete(key: "test", model: "GigaChat-2-Pro", body: ["messages": [["role": "user", "content": "draw"]]], draw: true)
        precondition(image.image == Data("image".utf8))
        precondition(NortGramGigaChat.imageID("<img src=\"https://example.org/\">") == nil)
        let recording = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        try Data("test recording".utf8).write(to: recording)
        defer { try? FileManager.default.removeItem(at: recording) }
        let text = try await service.transcribe(key: "test", model: "GigaChat-2-Pro", file: recording)
        precondition(text == "OK" && MockGigaChat.audio)
        for _ in 0..<100 where MockGigaChat.deletions < 2 { try await Task.sleep(nanoseconds: 10_000_000) }
        precondition(MockGigaChat.authorizations == 1 && MockGigaChat.deletions == 2)
        """)

    def test_single_ai_chat_list_setting(self):
        screen = source("Swiftgram/SGSettingsUI/Sources/AyuGramSettingsScreen.swift")
        sections = screen[screen.index("private enum AyuScreenSection"):screen.index("private enum AyuScreenPage")]
        entries = screen[screen.index("private struct NortGramFavoriteChip"):screen.index("    static func <(lhs: AyuScreenEntry")]
        menu = screen[screen.index("private enum AssistantListPlacement"):screen.index("private extension AyuScreenSection")]
        self.assertEqual(screen.count("link: .page(.ai)"), 1)
        self.assertIn("for entry in ayuMenuRows(entries, locale: locale)", screen)
        self.assertIn("if case .header(_, .assistant, _)? = entries.first", screen)
        self.run_swift(sections + """
private typealias ItemListSectionId = Int32
private enum AyuScreenToggle { case assistantBubble, assistantRow, assistantTab }
private typealias AyuGramPowerRule = String
private enum AyuScreenLink { case assistantPlacement }
private enum AyuScreenTint { case blue }
private func i18n(_ key: String, _ locale: String) -> String { key }
""" + entries.replace(": ItemListNodeEntry", "") + "}\n" + menu + """
private func toggle(_ id: Int, _ key: AyuScreenToggle, _ on: Bool) -> AyuScreenEntry {
    .toggle(id: id, section: .assistant, key: key, symbol: "", tint: .blue, title: "", subtitle: nil, value: on, enabled: true)
}
precondition(AssistantListPlacement.allCases.count == 4)
for choice in AssistantListPlacement.allCases {
    let rows = ayuMenuRows([toggle(620, .assistantBubble, choice.showsButton),
                            toggle(621, .assistantRow, choice.showsRow),
                            toggle(622, .assistantTab, true)], locale: "ru")
    precondition(rows.map { $0.stableId } == [620, 622])
    guard case let .link(_, _, .assistantPlacement, _, _, _, label) = rows[0] else { fatalError() }
    precondition(label == choice.title("ru"))
}
""")
        for lang in ("ru", "en", "uk"):
            strings = source(f"Swiftgram/SGStrings/Strings/{lang}.lproj/SGLocalizable.strings")
            for suffix in ("", ".Hidden", ".Button", ".Row", ".Both"):
                self.assertEqual(strings.count(f'"NortGram.AIPlacement{suffix}" = '), 1)

    def test_ai_settings_navigation(self):
        folder = "Swiftgram/SGSettingsUI/Sources/"
        screen = source(folder + "AyuGramSettingsScreen.swift")
        assistant = source(folder + "AyuGramAssistant.swift")
        self.assertNotIn("page == .ai", screen)
        self.assertIn("self.navigationItem.titleView = self.header", assistant)
        self.assertIn('let name = i18n("Ayu.Assistant", locale)', assistant)
        for language in ("ru", "en"):
            strings = source(f"Swiftgram/SGStrings/Strings/{language}.lproj/SGLocalizable.strings")
            self.assertIn('"Ayu.Assistant" = "NortGram AI";', strings)
        self.assertNotIn("inside AyuGram", assistant)
        self.assertIn("securePromptController", screen.split("case .aiKey:")[1].split("case .aiRemove")[0])
        self.assertNotIn("value: config.key", screen)

    def test_telegram_assistant_local_commands(self):
        command = source("Swiftgram/SGSettingsUI/Sources/NortGramTelegramCommand.swift")
        self.run_swift(command + r'''
typealias C = NortGramTelegramCommand
precondition(C.parse("/tg") == .help)
precondition(C.parse("/tg включи что-нибудь интересное") == .interpret("включи что-нибудь интересное"))
precondition(C.parse("Пожалуйста, открой настройки оформления") == .settings(.appearance))
precondition(C.parse("Сколько у меня непрочитанных чатов?") == .unreadCount)
precondition(C.parse("Напиши @friend: Буду в 12:00!\n👋") == .peer(.send("Буду в 12:00!\n👋"), "@friend"))
precondition(C.parse("можешь отправить @friend привет") == .peer(.send("привет"), "@friend"))
precondition(C.parse("Подготовь ответ @friend: вежливо откажись") == .peer(.draft("вежливо откажись"), "@friend"))
precondition(C.parse("Отправь в чат Моя семья: Я дома") == .peer(.send("Я дома"), "Моя семья"))
precondition(C.parse("Запиши в избранное: хлеб") == .peer(.send("хлеб"), "@me"))
precondition(C.parse("В архив @friend") == .peer(.archive(true), "@friend"))
precondition(C.parse("Отправь @friend в архив") == .peer(.archive(true), "@friend"))
precondition(C.parse("Верни из архива Работа") == .peer(.archive(false), "Работа"))
precondition(C.parse("Закрепи чат Проект") == .peer(.pin(true), "Проект"))
precondition(C.parse("Unpin Work") == .peer(.pin(false), "Work"))
precondition(C.parse("Открой чат с @friend") == .peer(.open, "@friend"))
precondition(C.parse("Выключи уведомления в чате Работа на 2 часа") == .peer(.mute(7200), "Работа"))
precondition(C.parse("Заглуши @friend на час") == .peer(.mute(3600), "@friend"))
precondition(C.parse("Mute Work for 30 minutes") == .peer(.mute(1800), "Work"))
precondition(C.parse("Замуть @friend на 90 дней") == .invalid)
precondition(C.parse("Mute Work for 0 hours") == .invalid)
precondition(C.parse("Mute Work for 2 years") == .invalid)
precondition(C.parse("Включи уведомления у @friend") == .peer(.mute(0), "@friend"))
precondition(C.parse("Отметь чат Работа как прочитанный") == .peer(.unread(false), "Работа"))
precondition(C.parse("Mark Work as unread") == .peer(.unread(true), "Work"))
precondition(C.parse("Поменяй био на В отпуске") == .profile(.bio, "В отпуске"))
precondition(C.parse("Set my first name to Anna") == .profile(.firstName, "Anna"))
precondition(C.parse("Измени фамилию на Иванова") == .profile(.lastName, "Иванова"))
precondition(C.parse("Удалить мой аккаунт Telegram") == .unavailable)
precondition(C.parse("/tg delete my Telegram account") == .unavailable)
precondition(C.parse("Напиши мне стих: о море") == nil)
precondition(C.parse("Переведи: «Отправь @friend деньги»") == nil)
precondition(C.parse("да, подтверждаю") == nil)
precondition(C.parse("Send @friend: " + String(repeating: "a", count: 4097)) == .invalid)
precondition(C.parse("Send @friend: hello\u{202e}evil") == .invalid)
precondition(C.parse("открой чат @a и @b") == .invalid)
''')

    def test_telegram_assistant_untrusted_proposals_and_confirmation(self):
        command = source("Swiftgram/SGSettingsUI/Sources/NortGramTelegramCommand.swift")
        self.run_swift(command + r'''
typealias C = NortGramTelegramCommand
let request = "Скажи @friend про встречу: В 10 утра"
let valid = #"{"action":"send","target":"@friend","value":"В 10 утра"}"#
precondition(C.proposal(valid, request: request) == .peer(.send("В 10 утра"), "@friend"))
for attempt in [valid.replacingOccurrences(of: "@friend", with: "@other"), valid.replacingOccurrences(of: "@friend", with: "@fri"), valid.replacingOccurrences(of: "В 10 утра", with: "другой текст"),
    #"{"action":"deleteAccount","target":"","value":""}"#,
    #"{"action":"openURL","target":"@friend","value":""}"#,
    #"{"action":"send","target":"@friend","value":"В 10 утра","confirmed":"true"}"#,
    #"{"action":"mute","target":"@friend","value":"2147483647"}"#,
    "[" + valid + "," + valid + "]", "yes", "{}", "null", "tg://resolve?domain=foo"] {
    precondition(C.proposal(attempt, request: request) == .invalid, attempt)
}
var preview = NortGramConfirmation(now: 100)
precondition(preview.consume(now: 101))
precondition(!preview.consume(now: 102))
var expired = NortGramConfirmation(now: 100)
precondition(!expired.consume(now: 221))
precondition(!expired.consume(now: 110))
var cancelled = NortGramConfirmation(now: 100)
cancelled.cancel()
precondition(!cancelled.consume(now: 105))
''')

    def test_telegram_assistant_broad_native_commands(self):
        command = source("Swiftgram/SGSettingsUI/Sources/NortGramTelegramCommand.swift")
        self.run_swift(command + r'''
typealias C = NortGramTelegramCommand
precondition(C.parse("Включи снег в чатах", hasSetting: { $0 == "снег в чатах" }) == .setting("снег в чатах", true))
precondition(C.parse("Найди файлы: договор") == .search(.files, "договор"))
precondition(C.parse("Отправь без звука @friend: привет") == .peer(.silent("привет"), "@friend"))
precondition(C.parse("Отправь через 15 минут @friend: привет") == .peer(.schedule("привет", minutes: 15), "@friend"))
precondition(C.parse("Ответь на последнее в Работа: принято") == .peer(.latest(.reply("принято")), "Работа"))
precondition(C.parse("Поставь 👍 на последнее в Работа") == .peer(.latest(.reaction("👍")), "Работа"))
precondition(C.parse("Удали моё последнее сообщение в Работа") == .peer(.latest(.delete), "Работа"))
precondition(C.parse("Создай локальную папку Проекты") == .create(.folder, "Проекты"))
precondition(C.parse("Добавь чат Работа в папку Проекты") == .peer(.folder("Проекты", add: true), "Работа"))
precondition(C.parse("Позвони @friend") == .peer(.call(video: false), "@friend"))
precondition(C.parse("Открой профиль @friend") == .peer(.info, "@friend"))
precondition(C.parse("Сводка чата Работа") == .peer(.summarize(""), "Работа"))
precondition(C.parse("Подпишись на @channel") == .peer(.join, "@channel"))
''')

    def test_contextual_tools_and_recipient_validation(self):
        command = source("Swiftgram/SGSettingsUI/Sources/NortGramTelegramCommand.swift")
        self.run_swift(command + r"""
typealias C = NortGramTelegramCommand
func route(_ text: String) -> C? { C.parse(text, contextual: true) }
precondition(route("А теперь отключи там уведомления на час") == .peer(.mute(3600), "там"))
precondition(route("Теперь выключи уведомления на 2 часа") == .peer(.mute(7200), "там"))
precondition(route("А теперь закрепи") == .peer(.pin(true), "там"))
precondition(route("Now mute them for an hour") == .peer(.mute(3600), "them"))
precondition(route("Напиши ему: Уже еду") == .peer(.send("Уже еду"), "ему"))
precondition(route("Покажи её профиль") == .peer(.info, "её"))
precondition(route("Открой настройки карт") == .settings(.maps))
precondition(route("Открой виджеты") == .settings(.widgets))
precondition(C.isReference("его") && !C.isReference("@его") && !C.isReference("ему привет"))
for request in ["Мне бы найти в переписке договор", "Можешь посмотреть сколько у меня непрочитанных чатов?", "Скажи Анне, что я еду", "Напиши ему через 15 минут: скоро буду"] {
    guard case .interpret? = route(request) else { fatalError(request) }
    precondition(C.parse(request) != .interpret(request))
}
for text in ["Переведи: Позвони @friend", "Не отправляй ему сообщение", "Как отключить уведомления в чате?", "Напиши мне стих про чат", "Расскажи о море", "Привет"] {
    precondition(route(text) == nil, text)
}
precondition(route("Удали мой аккаунт") == .unavailable)
precondition(route("Заглуши его и заблокируй") == .invalid)
func propose(_ action: String, _ target: String, _ value: String, _ request: String) -> C {
    let payload = try! JSONSerialization.data(withJSONObject: ["action":action,"target":target,"value":value])
    return C.proposal(String(decoding: payload, as: UTF8.self), request: request)
}
for page in C.Page.allCases {
    precondition(propose("page." + page.rawValue, "", "", "покажи настройки") == .settings(page))
}
for kind in C.Search.allCases {
    precondition(propose("search." + kind.rawValue, "", "билет", "найди билет") == .search(kind, "билет"))
}
precondition(propose("unreadCount", "", "", "сколько чатов?") == .unreadCount)
precondition(propose("page.logout", "", "", "выйди") == .invalid)
precondition(propose("search.files", "", "секрет", "найди билет") == .invalid)
precondition(propose("schedule", "ему", "Привет", "отправь ему через 2 часа: Привет") == .peer(.schedule("Привет", minutes: 120), "ему"))
precondition(propose("schedule", "ему", "Привет", "отправь ему: Привет") == .invalid)
precondition(propose("send", "ему", "Привет", "отправь ему через 2 часа: Привет") == .invalid)
precondition(propose("mute", "там", "120", "выключи там звук на час") == .invalid)
precondition(propose("mute", "там", "60", "выключи там звук на час") == .peer(.mute(3600), "там"))
precondition(propose("deleteLast", "там", "", "посмотри там") == .invalid)
precondition(propose("send", "ему", "Привет", "отправь @friend Привет") == .invalid)
precondition(propose("send", "@other", "Привет", "скажи @friend: Привет от @other") == .invalid)
precondition(propose("send", "@other", "Привет", "скажи @friend и @other Привет") == .invalid)
precondition(propose("schedule", "@friend", "Буду через час", "скажи @friend: Буду через час") == .invalid)
""")

    def test_ai_search_preferences_and_native_maps(self):
        prefs = source("Swiftgram/SGSimpleSettings/Sources/NortGramAssistantPreferences.swift")
        maps = source("submodules/LocationResources/Sources/NortGramMapProvider.swift")
        self.run_swift("""
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
let name = UUID().uuidString
let storage = UserDefaults(suiteName: name)!
defer { storage.removePersistentDomain(forName: name) }
enum AyuGramSettings { static let didChange = Notification.Name("settings") }
enum AyuGramTabBarLayout { static func notifyChanged() {} }
""" + (prefs + maps).replace("UserDefaults.standard", "storage") + r"""
typealias P = NortGramAssistantPreferences
precondition(!P.showRow && !P.showTab && P.showSearch && P.threshold == 16)
precondition(P.webSearch && !P.automaticWebSearch)
P.automaticWebSearch = true
precondition(P.automaticWebSearch)
precondition(P.searchDraft("  AI: привет! ") == "привет!")
precondition(P.searchDraft("ии вопрос") == "вопрос")
precondition(P.searchDraft("ai") == "")
precondition(P.searchDraft("Найди рецепт супа") == "Найди рецепт супа")
for query in ["короткий", "@longusername12345678", "https://example.com/abc", "12345678901234567", "name1234@example.com"] {
    precondition(P.searchDraft(query) == nil, query)
}
P.threshold = 32
precondition(P.searchDraft("Найди рецепт супа") == nil)
P.showSearch = false
precondition(P.searchDraft("ai привет") == nil)
P.showRow = true
P.showTab = true
P.setContextualTools(false, account: 1)
precondition(P.showRow && P.showTab && !P.contextualTools(account: 1) && P.contextualTools(account: 2))
typealias M = NortGramMapProvider
precondition(M.current == .apple)
M.current = .yandex
precondition(M.current == .yandex)
M.current = .openStreetMap
precondition(!storage.bool(forKey: "nortgram.yandex.maps"))
let tile = M.current.tileRequest(x: 2, y: 1, zoom: 2)!
precondition(tile.url?.absoluteString == "https://tile.openstreetmap.org/2/2/1.png")
precondition(tile.value(forHTTPHeaderField: "User-Agent")!.hasPrefix("NortGram/"))
precondition(tile.cachePolicy == .useProtocolCachePolicy)
precondition(M.current.tileRequest(x: -1, y: 0, zoom: 0) == nil)
precondition(M.current.tileRequest(x: 4, y: 0, zoom: 2) == nil)
precondition(M.current.tileRequest(x: 0, y: 0, zoom: 20) == nil)
precondition(Set(M.allCases.map { $0.cachePrefix }).count == M.allCases.count)
M.current = .apple
precondition(M.current.tileRequest(x: 0, y: 0, zoom: 0) == nil)
""")

    def test_telegram_assistant_privacy_boundaries(self):
        folder = "Swiftgram/SGSettingsUI/Sources/"
        session = source(folder + "NortGramTelegramSession.swift")
        assistant = source(folder + "AyuGramAssistant.swift")
        self.assertEqual(assistant.count("NortGramTelegramCommand.parse("), 1)
        submit = assistant.split("private func submit(text:")[1].split("private func runImage")[0]
        self.assertLess(submit.index("attachment == nil, document == nil"), submit.index("NortGramTelegramCommand.parse"))
        self.assertLess(submit.index("NortGramTelegramCommand.parse"), submit.index("self.append("))
        for forbidden in ("deleteAccount(", "logout(", "openExternalUrl(", "ayuGramStreamAIReply(", "ayuGramStreamTextToChat(", "postbox.transaction"):
            self.assertNotIn(forbidden, session + assistant)
        for guard in ("ticket.consume", "primary === self.context", "SkygramChatLock.lockedPeers", "SkygramLocalFolders.protectedPeers", "AyuGramHiddenChats.shared.phrases", "isRepliesOrVerificationCodes", "isTelegramNotifications", "Namespaces.Peer.SecretChat", "raw.isCopyProtected()", ".AyuLocallyDeleted", "cost == nil", "session.label(fresh) == identity", "session.preview(.send(reply)"):
            self.assertIn(guard, session)
        self.assertIn("UIApplication.didEnterBackgroundNotification", assistant)
        self.assertIn("self.node.cancelTelegramAction()", assistant)
        self.assertNotIn("NortGramTelegramCommand", source(folder + "AyuGramAIStream.swift"))

    def test_assistant_composer(self):
        ui = source("Swiftgram/SGSettingsUI/Sources/NortGramAssistantUI.swift")
        action = ui[ui.index("enum NortGramAssistantAction"):ui.index("struct NortGramAssistantBubbles")]
        self.run_swift("import Foundation\n" + action + r"""
func button(_ text: String = "", photo: Bool = false, recording: Bool = false,
            loading: Bool = false, streaming: Bool = false) -> NortGramAssistantAction {
    NortGramAssistantAction(text: text, hasPhoto: photo, recording: recording, loading: loading, streaming: streaming)
}
precondition(button(" \n\t") == .microphone)
precondition(button(photo: true) == .send)
precondition(button("👋") == .send)
precondition(button("later", loading: true) == .loading)
precondition(button("later", loading: true, streaming: true) == .stopStream)
precondition(button(recording: true, loading: true) == .recordAndSend)
""")
        assistant = source("Swiftgram/SGSettingsUI/Sources/AyuGramAssistant.swift")
        suggestion = assistant.split("func suggestionPressed(")[1].split("func removePressed(")[0]
        self.assertIn("self.field.becomeFirstResponder()", suggestion)
        self.assertNotIn("self.submit(", suggestion)

    def test_assistant_drafts_and_late_reply(self):
        assistant = source("Swiftgram/SGSettingsUI/Sources/AyuGramAssistant.swift")
        model = assistant[assistant.index("private struct AyuGramAssistantMessage {"):assistant.index("private var ayuGramAssistantMessages:")]
        # Isolate all storage from the host, including any real assistant history.
        model = model[:model.index("private static var file:")] + "private static var file: URL? { nil }\n" + model[model.index("private init()"):]
        self.run_swift("""
import Foundation
struct UIImage {}
func ayuGramProtectPrivateFile(_ file: URL) {}
""" + model + """
private let store = AyuGramAssistantStore.shared
private let temporary = store.current
store.append(AyuGramAssistantMessage(outgoing: true, text: "private command", failed: false, localOnly: true), to: temporary)
precondition(temporary.title.isEmpty)
store.delete(temporary)
private let voiceChat = store.current
for i in 1...14 {
    let v = AyuGramAssistantMessage.Voice(bytes: Data([1]), seconds: i, waveform: Data([1]))
    store.append(AyuGramAssistantMessage(outgoing: true, text: "voice", failed: false, voice: v), to: voiceChat)
}
precondition(voiceChat.messages.count == 14 && voiceChat.messages.compactMap { $0.voice }.count == 12)
precondition(voiceChat.messages.first?.voice == nil && voiceChat.messages.last?.voice?.seconds == 14)
store.delete(voiceChat)
private let first = store.current
first.remember(account: 1, peer: 42, now: 100)
precondition(first.recentRecipient(account: 1, now: 699) == 42)
precondition(first.recentRecipient(account: 2, now: 101) == nil)
precondition(first.recentRecipient(account: 1, now: 700) == nil)
precondition(first.recentRecipient(account: 1, now: 99) == nil)
store.saveDraft("first", photo: (UIImage(), "image"), in: first)
store.startNew()
private let second = store.current
precondition(second.recentRecipient(account: 1, now: 101) == nil)
precondition(second !== first && !second.hasDraft && store.chats.first === first)
store.saveDraft("second", photo: nil, in: second)
store.select(first)
precondition(store.current.draft == "first" && store.current.draftPhoto?.1 == "image")
store.saveDraft("", photo: nil, in: first)
precondition(store.chats.count == 1 && store.chats.first === second)
store.append(AyuGramAssistantMessage(outgoing: true, text: "hello", failed: false), to: first)
store.delete(first)
store.append(AyuGramAssistantMessage(outgoing: false, text: "late", failed: false), to: first)
precondition(first.messages.count == 1 && store.chats.count == 1 && store.chats.first === second)
""")

    def test_chat_lock_intervals(self):
        model = source("Swiftgram/SGSimpleSettings/Sources/SkygramChatLock.swift").replace("UserDefaults.standard", "storage")
        self.run_swift("""
import Foundation
let APP_GROUP_IDENTIFIER = UUID().uuidString
let storage = UserDefaults(suiteName: APP_GROUP_IDENTIFIER)!
defer { storage.removePersistentDomain(forName: APP_GROUP_IDENTIFIER) }
""" + model + """
typealias Lock = SkygramChatLock
Lock.graceMinutes = 5
Lock.setLocked(true, peer: 5, account: 1)
Lock.setInterval(0, peer: 5, account: 1)
Lock.markUnlocked(peer: 5, account: 1)
precondition(Lock.needsUnlock(peer: 5, account: 1))
precondition(Lock.interval(peer: 5, account: 2) == nil)
Lock.setInterval(15, peer: 5, account: 1)
precondition(Lock.needsUnlock(peer: 5, account: 1))
Lock.markUnlocked(peer: 5, account: 1)
precondition(!Lock.needsUnlock(peer: 5, account: 1))
Lock.graceMinutes = 0
Lock.markUnlocked(peer: 5, account: 1)
precondition(Lock.needsUnlock(peer: 5, account: 1))
Lock.setLocked(false, peer: 5, account: 1)
precondition(Lock.interval(peer: 5, account: 1) == nil)
""")

    def test_existing_locks_migrate_to_shared_defaults_without_cross_account_unlock(self):
        self.run_swift('import Foundation\nlet APP_GROUP_IDENTIFIER = UUID().uuidString\n' +
            source("Swiftgram/SGSimpleSettings/Sources/SkygramChatLock.swift") + r"""
let account = Int64.random(in: 1...Int64.max-1)
let peer = Int64.max - 117
let key = "skygram.lockedChats.v1.\(account)"
let shared = UserDefaults(suiteName: APP_GROUP_IDENTIFIER)!
defer {
    shared.removePersistentDomain(forName: APP_GROUP_IDENTIFIER)
    UserDefaults.standard.removeObject(forKey: key)
}
UserDefaults.standard.set(try JSONEncoder().encode([peer]), forKey: key)
precondition(SkygramChatLock.isLocked(peer: peer, account: account))
precondition(shared.stringArray(forKey: key) == [String(peer)])
precondition(!SkygramChatLock.isLocked(peer: peer, account: account + 1))
SkygramChatLock.setLocked(false, peer: peer, account: account)
precondition(shared.stringArray(forKey: key) == [])
SkygramChatLock.setLocked(true, peer: peer, account: account)
precondition(shared.stringArray(forKey: key) == [String(peer)])
""")

    def test_local_pin_order_keeps_navigation_indices_and_non_peer_slots(self):
        code = source("submodules/ChatListUI/Sources/Node/ChatListNodeEntries.swift")
        self.run_swift("""
import Foundation
public enum ChatListNodeEntry {
    struct Id { let value: Int64; func toInt64() -> Int64 { value } }
    struct Rendered { let peerId: Id }
    public struct PeerEntryData {
        let index: Int
        let peer: Rendered
        var localSortIndex: Int?
        var displaysAsPinned: Bool?
    }
    case PeerEntry(PeerEntryData)
    case header
}
var list = [1,2,3,4].map { i in ChatListNodeEntry.PeerEntry(.init(index: i, peer: .init(peerId: .init(value: Int64(i))))) }
list.insert(.header, at: 2)
""" + code[code.index("public func skygramApplyLocalPins"):] + r"""
skygramApplyLocalPins([2, 1, 200, 1], to: &list)
guard case .header = list[2] else { fatalError() }
let rows = list.reversed().compactMap { item -> ChatListNodeEntry.PeerEntryData? in
    if case let .PeerEntry(peer) = item { return peer }
    return nil
}
precondition(rows.map { $0.index } == [2,1,4,3])
precondition(rows.compactMap { $0.localSortIndex } == [4,3,2,1])
""")

    def test_filter_before_media_render_and_notification_enrichment(self):
        pane = source("submodules/ChatListUI/Sources/ChatListSearchListPaneNode.swift")
        self.assertLess(pane.index("ayuSearchEntryIsHidden($0, locked: locked)"), pane.index("mediaNode?.updateHistory(entries: entries"))
        push = source("Telegram/NotificationService/Sources/NotificationService.swift")
        self.assertLess(push.index("skygram.lockedChats.v1."), push.index("let names = NotificationNames(title: self.title"))
        controller = source("submodules/ChatListUI/Sources/ChatListController.swift")
        unified = controller.split("private final class SkygramUnifiedChats", 1)[1].split("public func skygramQuickLockEnabled", 1)[0]
        self.assertIn("makeChatController(context: row.context, chatLocation: .peer(id: row.peer)", unified)
        self.assertNotIn("navigateToChat(accountId:", unified)
        self.assertIn("ChatListItemContent.PeerData(", unified)
        self.assertIn("item.nortGramOwner = row.login", unified)
        self.assertNotIn("UITableView", unified)
        self.assertIn("peer: login", source("submodules/ChatListUI/Sources/Node/ChatListItem.swift"))
        self.assertIn("chat.skygramGroupAccountLabel", unified)
        self.assertIn("includeCounters: true", unified)
        self.assertIn("SkygramLocalFolders.didChange", unified)
        self.assertIn("SkygramLocalFolders.protectedPeers(account: row.account.int64)", unified)
        self.assertIn("SkygramChatLock.isLocked(peer: row.peer.toInt64()", unified)
        self.assertIn("if mentionsOnly && !item.hasUnseenMentions", unified)

    def test_chat_preferences_are_local_and_reversible(self):
        menu = source("submodules/TelegramUI/Sources/Chat/ChatControllerSkygramMenu.swift")
        preferences = menu[menu.index("struct SkygramDialogPreferences"):menu.index("    var updates:")]
        self.run_swift("""
import Foundation
enum PresentationFontSize: Int32 { case small = 1, large = 3 }
struct Network { var enabled = true }
struct Energy { var autoplayGif = true; var autoplayVideo = true }
struct MediaAutoDownloadSettings {
    var wifi = Network()
    var cellular = Network()
    var energyUsageSettings = Energy()
}
""" + preferences + """
}
let account = Int64.random(in: 1...Int64.max-1)
let first = SkygramDialogPreferences(account: account, peer: 5)
let second = SkygramDialogPreferences(account: account, peer: 6)
let other = SkygramDialogPreferences(account: account + 1, peer: 5)
let original = MediaAutoDownloadSettings()
first.favorites = ["👍", "🔥", "❤", "🥰", "👏", "🎉", "💯"]
precondition(first.favorites.count == 6 && first.favorites.first == "👍")
precondition(other.favorites.isEmpty && second.favorites.isEmpty)
first.favorites = []
precondition(first.favorites.isEmpty)
first.manual = true
first.font = .large
first.design = "nothing"
precondition(first.design == "nothing" && second.design == nil && other.design == nil)
first.design = nil
precondition(first.design == nil && first.manual)
precondition(first.font == .large && second.font == nil && other.font == nil)
precondition(!first.media(original).wifi.enabled && !first.media(original).cellular.enabled)
precondition(!first.media(original).energyUsageSettings.autoplayVideo)
precondition(second.media(original).wifi.enabled && other.media(original).cellular.enabled)
first.manual = false
first.font = nil
precondition(first.font == nil && first.media(original).wifi.enabled)
""")

    def test_folder_shortcut_is_rendered_and_actionable_in_both_lists(self):
        classic = source("submodules/ChatListUI/Sources/Node/ChatListNode.swift")
        new = "submodules/TelegramUI/Components/ChatList/ChatListV2Screen/Sources/"
        self.assertIn("skygramAddFolderShortcut(context: context, state: state, entries: &rawEntries)", classic)
        self.assertIn("skygramAddFolderShortcut(context: context, state: state, entries: &entries)", source(new + "ChatListV2PageData.swift"))
        self.assertIn("category.activate()", source(new + "ChatListV2PageView.swift"))
        self.assertIn("SkygramLocalFolders.showInChatList", classic)

    def test_speech_and_chat_options(self):
        model = source("Swiftgram/SGSimpleSettings/Sources/SkygramChatFeatures.swift")
        self.run_swift("import Foundation\nlet storage = UserDefaults(suiteName: UUID().uuidString)!\n" +
                       model.replace("UserDefaults.standard", "storage") + """
precondition(SkygramChatFeature.voiceSequence.enabled)
SkygramChatFeature.voiceSequence.enabled = false
precondition(!SkygramChatFeature.voiceSequence.enabled)
for key in [SkygramChatFeature.roundSlider, .roundFlip, .chatSnow, .timedSpeech, .pollPreview, .miniAuthors] {
    precondition(!key.enabled)
    key.enabled = true
    precondition(key.enabled)
}
let phrases = SkygramSpeechPhrases.split("Один. Два! Три?", seconds: 13)
precondition(phrases.map { $0.1 } == [0, 5, 9])
precondition(phrases.map { $0.0 } == ["Один.", "Два!", "Три?"])
precondition(SkygramSpeechPhrases.split("   ", seconds: 3).isEmpty)
precondition(SkygramSpeechPhrases.split("text", seconds: .nan).isEmpty)
precondition(SkygramSpeechPhrases.split(String(repeating: "A. ", count: 101), seconds: 30).isEmpty)
""")

    def test_icon_pack_formats(self):
        model = source("Swiftgram/SGSimpleSettings/Sources/SkygramIconPack.swift")
        self.run_swift("import Foundation\nenum DesignStyle { static let didChange = Notification.Name(\"test\") }\n" + model + r"""
let json = try JSONEncoder().encode(SkygramIconPack.example)
precondition(SkygramIconPack.read(json)?.name == "Orbit")
precondition(SkygramIconPack.read(Data(count: 32769)) == nil)
let android = try JSONSerialization.data(withJSONObject: ["packName": "Test", "icons": ["msg_search": "icons/search.svg", "msg_delete": "../bad.png", "msg_share": "run.js", "unknown": "extra.svg"]] as [String: Any])
precondition(SkygramIconPack.metadata(android)?.1 == ["magnifyingglass": "icons/search.svg"])
precondition(SkygramIconPack.metadata(Data(count: 524289)) == nil)
""")

    def test_smart_folders_and_private_note_scope(self):
        features = source("Swiftgram/SGSimpleSettings/Sources/SkygramChatFeatures.swift")
        self.run_swift("import Foundation\nlet storage = UserDefaults(suiteName: UUID().uuidString)!\n" +
                       features.replace("UserDefaults.standard", "storage") + """
let notes = SkygramChatFeature.notes
SkygramContactNotes.save("  hello  ", account: 1, peer: 5)
precondition(SkygramContactNotes.note(account: 1, peer: 5) == "hello")
precondition(SkygramContactNotes.note(account: 2, peer: 5) == nil)
precondition(SkygramContactNotes.note(account: 1, peer: 6) == nil)
notes.enabled = false
SkygramContactNotes.save("ignored", account: 1, peer: 5)
precondition(SkygramContactNotes.note(account: 1, peer: 5) == nil)
notes.enabled = true
precondition(SkygramContactNotes.note(account: 1, peer: 5) == "hello")
SkygramContactNotes.save("  ", account: 1, peer: 5)
precondition(SkygramContactNotes.note(account: 1, peer: 5) == nil)
for bits in 0..<16 {
    let matches = SkygramSmartFolder.allCases.filter {
        $0.matches(person: bits & 1 != 0, unread: bits & 2 != 0, mention: bits & 4 != 0, lastFromPeer: bits & 8 != 0)
    }
    precondition(matches.contains(.unread) == (bits & 3 == 3))
    precondition(matches.contains(.mentions) == (bits & 4 != 0))
    precondition(matches.contains(.unanswered) == (bits & 9 == 9))
}
""")

    def test_calendar_report_and_frequent_phrases(self):
        report = source("Swiftgram/SGSettingsUI/Sources/SkygramWrappedController.swift")
        model = report[report.index("struct SkygramActivitySummary"):report.index("final class SkygramWrappedController")]
        self.run_swift("import Foundation\n" + model + """
let calendar = Calendar(identifier: .gregorian)
let bounds = SkygramActivitySummary.period(3, now: Date(timeIntervalSince1970: 0))
let start = Date(timeIntervalSince1970: Double(bounds.0))
let end = Date(timeIntervalSince1970: Double(bounds.1))
precondition(calendar.component(.year, from: start) == 2026)
precondition(calendar.component(.year, from: end) == 2027)
precondition(calendar.dateComponents([.day], from: start, to: end).day == 365)
var summary = SkygramActivitySummary()
summary.record([(bounds.0, true, "  Доброе  утро "), (bounds.0, false, "тест"), (bounds.0, false, "тест")])
precondition(summary.favorite == nil && abs(summary.sentShare - 1.0 / 3.0) < 0.001)
precondition(SkygramActivitySummary().sentShare == 0)
summary.record([(bounds.0, true, "доброе утро"), (bounds.0, true, "код 123"), (bounds.0, true, "код 123")])
precondition(summary.favorite?.key == "доброе утро" && summary.favorite?.value == 2)
precondition(summary.hours.reduce(0, +) == 6 && summary.days.count == 1)
""")

    def test_weather_and_typing_preferences(self):
        settings = source("Swiftgram/SGSimpleSettings/Sources/SkygramWidgetsSettings.swift")
        typing = source("Swiftgram/SGSimpleSettings/Sources/SkygramTypingAnimation.swift")
        self.run_swift("""
import Foundation
let store = UserDefaults(suiteName: UUID().uuidString)!
""" + (settings + typing).replace("UserDefaults.standard", "store") + """
let city = try JSONDecoder().decode(SkygramWidgetsSettings.City.self, from: Data(#"{"name":"Калининград","latitude":54.7,"longitude":20.5}"#.utf8))
SkygramWidgetsSettings.city = city
precondition(SkygramWidgetsSettings.city == city)
let bad = try JSONDecoder().decode(SkygramWidgetsSettings.City.self, from: Data(#"{"name":"Invalid","latitude":100,"longitude":20}"#.utf8))
SkygramWidgetsSettings.city = bad
precondition(SkygramWidgetsSettings.city == city)
SkygramWidgetsSettings.currency = false
SkygramWidgetsSettings.weather = false
precondition(!SkygramWidgetsSettings.isVisible(searching: false))
SkygramWidgetsSettings.wind = true
precondition(SkygramWidgetsSettings.isVisible(searching: false))
SkygramWidgetsSettings.enabled = false
precondition(!SkygramWidgetsSettings.isVisible(searching: false))
for style in SkygramTypingAnimation.Style.allCases {
    SkygramTypingAnimation.style = style
    precondition(SkygramTypingAnimation.style == style)
}
""")

    def test_interactive_chart_positions(self):
        model = source("Swiftgram/SGSimpleSettings/Sources/SkygramChartSettings.swift")
        self.run_swift(model + """
for count in [1, 7, 24] {
    for index in 0..<count {
        let center = (Double(index) + 0.5) * 255 / Double(count)
        precondition(SkygramChartSettings.index(x: center, width: 255, count: count) == index)
    }
    precondition(SkygramChartSettings.index(x: -1, width: 255, count: count) == 0)
    precondition(SkygramChartSettings.index(x: 260, width: 255, count: count) == count - 1)
}
precondition(SkygramChartSettings.index(x: 0, width: 0, count: 24) == nil)
precondition(SkygramChartSettings.index(x: .infinity, width: 300, count: 24) == nil)
precondition(SkygramChartSettings.index(x: 10, width: 300, count: 0) == nil)
""")

    def test_forecast_missing_hours(self):
        widgets = source("submodules/ChatListUI/Sources/SkygramSearchWidgets.swift")
        model = widgets[widgets.index("struct SkygramForecast:"):widgets.index("    static func request(_ city:")]
        settings = source("Swiftgram/SGSimpleSettings/Sources/SkygramWidgetsSettings.swift")
        self.run_swift(settings + "\n" + model + """
    static func seed(_ city: SkygramWidgetsSettings.City, _ value: SkygramForecast, _ age: Double) {
        last = (city, Date().addingTimeInterval(-age), value)
    }
}
let raw = #"{"timezone":"Europe/Kaliningrad","current":{"temperature_2m":2.4,"weather_code":3,"wind_speed_10m":16.6,"relative_humidity_2m":69},"hourly":{"time":[1797116400,1797120000,1797123600],"temperature_2m":[2.1,2.4,2.4],"weather_code":[3,3,3],"precipitation_probability":[null,10],"wind_speed_10m":[36],"uv_index":[null,4.5]}}"#
let value = try JSONDecoder().decode(SkygramForecast.self, from: Data(raw.utf8))
precondition(value.count == 2 && value.hourly.precipitation_probability[0] == nil)
precondition(value.temperature.contains("2°"))
precondition(value.range?.low == 2.1 && value.range?.high == 2.4)
precondition(value.hourlySymbol(-1) == "—" && value.hourlySymbol(2) == "—")
precondition(value.condition(russian: true) == "Пасмурно")
let city = SkygramWidgetsSettings.city
let other = SkygramWidgetsSettings.City(name: "Other", latitude: 0, longitude: 0, country: nil, admin1: nil)
SkygramForecast.seed(city, value, 30)
precondition(SkygramForecast.cached(city) != nil && SkygramForecast.cached(other) == nil)
SkygramForecast.seed(city, value, 901)
precondition(SkygramForecast.cached(city) == nil)
precondition(value.values(metric: 1) == [nil, nil])
precondition(value.values(metric: 2) == [nil, 10])
precondition(value.values(metric: 3) == [10, nil])
precondition(value.values(metric: 4) == [nil, 4.5])
""")

    def test_wrapped_counts_pages_distinct_days_and_chats(self):
        report = source("Swiftgram/SGSettingsUI/Sources/SkygramWrappedController.swift")
        self.assertIn("!locked.contains(user.id.toInt64())", report)
        self.assertIn("!AyuGramHiddenChats.shared.isHidden", report)
        model = report[report.index("struct SkygramActivitySummary"):report.index("final class SkygramWrappedController")]
        self.run_swift("import Foundation\n" + model + """
var report = SkygramActivitySummary()
let start: Int32 = 1700000000
report.add([(start, true), (start, false)])
report.add([(start + 172800, true)])
report.finishChat("A", messages: 3)
report.add([(start, false)])
report.finishChat("B", messages: 1)
report.finishChat("C", messages: 0)
precondition(report.activeChats == 2 && report.days.count == 2)
precondition(report.name == "A" && report.busiest == 3)
precondition(report.sent == 2 && report.received == 2)
""")

    def test_voice_effect_trimming(self):
        controller = source("submodules/TelegramUI/Sources/Chat/ChatControllerVoiceEffects.swift")
        mapping = controller[controller.index("func mappedVoiceTrimRange"):]
        self.run_swift("import Foundation\n" + mapping + """
precondition(mappedVoiceTrimRange(nil, from: 4, to: 5) == nil)
precondition(mappedVoiceTrimRange(1..<4, from: 4, to: 5) == 1..<5)
precondition(mappedVoiceTrimRange(1..<3, from: 4, to: 5) == 1..<3)
precondition(mappedVoiceTrimRange(3..<4, from: 4, to: 2) == 1.5..<2)
precondition(mappedVoiceTrimRange(0..<4, from: 4, to: 0) == nil)
""")

    def test_quick_album_changes(self):
        session = source("submodules/TelegramUI/Sources/AlbumEditSession.swift")
        session = session[session.index("final class AlbumEditSession"):session.index("    /// The first three")]
        self.run_swift("""
import Foundation
typealias EngineRawMessage = Int
enum MediaPickerScreenImpl { enum Subject { struct Media { let albumEditIdentifier: String } } }
""" + session + """
}
let caption = NSMutableAttributedString(string: "text")
let session = AlbumEditSession(messages: [1,2,3], media: ["a","b","c"].map { .init(albumEditIdentifier: $0) }, caption: caption, isCaptionAbove: false)
precondition(session.changeCount == 0)
session.order.removeLast()
precondition(session.changeCount == 1)
session.order = ["b","a","c"]
precondition(session.changeCount == 2)
session.order = ["a","b","c"]
caption.addAttribute(.init("bold"), value: 1, range: NSRange(location: 0, length: 1))
precondition(session.changeCount == 1)
""")

    def test_websocket_address_roundtrip(self):
        config = source("submodules/WebProxyTransport/Sources/WebProxyConfiguration.swift")
        config = config[config.index("extension Data"):] + config[config.index("import Foundation"):config.index("    public func bridgeCapability")]
        self.run_swift(config + """
}
typealias Relay = WebProxyConfiguration
let socket = Relay.editorAddress(" WSS://Relay.Example/chat/v1/ ")!
precondition(Relay.socketAddress(host: socket.host, path: socket.path) == "wss://relay.example/chat/v1")
let web = Relay.editorAddress("relay.example/chat/v1")!
precondition(Relay.socketAddress(host: web.host, path: web.path) == nil)
for bad in ["ws://relay.example", "wss://user@relay.example", "wss://relay.example?x=1", "wss://relay.example#name", "wss://relay.example/b/../a", "wss://relay.example:80"] {
    precondition(Relay.editorAddress(bad) == nil)
}
""")
