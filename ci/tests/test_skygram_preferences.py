"""Exercise portable preference and registration models without building the iOS app."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SWIFT = shutil.which('swift')


@unittest.skipUnless(SWIFT, 'Swift interpreter is unavailable')
class SkygramPreferenceTests(unittest.TestCase):
    def run_swift(self, source, checks):
        with tempfile.TemporaryDirectory() as temporary:
            script = Path(temporary) / 'check.swift'
            script.write_text(source + '\n' + checks, encoding='utf-8')
            subprocess.run([SWIFT, str(script)], check=True, capture_output=True, text=True, timeout=30)

    def test_nortgram_first_setup_after_login_only(self):
        source = (ROOT / 'Swiftgram/SGSimpleSettings/Sources/NortGramSetupState.swift').read_text()
        self.run_swift(source, '''
let suite = "ng-first-setup-" + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
func observe(_ accounts: Bool, _ login: Bool) {
    NortGramSetupState.observe(hasAccounts: accounts, loggingIn: login, defaults: defaults)
}
func pending() -> Bool { NortGramSetupState.isPending(defaults: UserDefaults(suiteName: suite)!) }
observe(false, false) // Bootstrap without a completed snapshot.
precondition(!pending())
observe(false, true)
observe(true, false)
precondition(pending())
NortGramSetupState.didPresent(defaults: defaults)
observe(true, true) // Add a second account.
observe(false, true) // Log out and back in.
precondition(!pending())
defaults.removePersistentDomain(forName: suite)
observe(true, false) // Upgrade with a signed-in account.
observe(false, true)
precondition(!pending())
''')

    def test_nortgram_formatting_and_menu_options(self):
        features = (ROOT / 'Swiftgram/SGSimpleSettings/Sources/SkygramChatFeatures.swift').read_text()
        model = features[features.index('public enum NortGramSendStyle'):].replace('UserDefaults.standard', 'defaults')
        source = (ROOT / 'submodules/TelegramUI/Sources/ChatControllerNode.swift').read_text()
        helper = source[source.index('private func nortGramStyledEntities'):source.index('// Single markers supplement')]
        self.run_swift('''import Foundation
let suite = "ng-send-" + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
enum MessageTextEntityType { case Bold, Italic, Underline, Code, Strikethrough, Url, CustomEmoji }
struct MessageTextEntity: Equatable {
    let range: Range<Int>
    let type: MessageTextEntityType
}
''' + model + helper, '''
precondition(NortGramSendStyle.current == .plain)
NortGramSendStyle.current = .bold
NortGramSendStyle.replies = false
precondition(NortGramSendStyle.current == .bold && NortGramSendStyle.messages && !NortGramSendStyle.replies)
let protected = [MessageTextEntity(range: 2..<4, type: .CustomEmoji), MessageTextEntity(range: 5..<9, type: .Url), MessageTextEntity(range: 9..<12, type: .Code)]
precondition(nortGramStyledEntities(15, protected, .plain) == protected)
let styled = nortGramStyledEntities(15, protected, .bold)
precondition(styled.filter { $0.type != .Bold } == protected)
precondition(styled.filter { $0.type == .Bold }.map { $0.range } == [0..<2, 4..<5, 12..<15])
let len = "🙃🎵".utf16.count
precondition(nortGramStyledEntities(len, [], .italic) == [MessageTextEntity(range: 0..<4, type: .Italic)])
let crowded = (0..<99).map { MessageTextEntity(range: ($0*2)..<($0*2+1), type:.Url) }
precondition(nortGramStyledEntities(200, crowded, .bold) == crowded)
for item in NortGramMenuOption.allCases {
    precondition(item.visible)
    item.visible = false
    precondition(!item.visible)
}
defaults.removePersistentDomain(forName: suite)
''')

    def test_subscription_wrappers_preserve_escaped_tokens(self):
        source = (ROOT / 'submodules/SettingsUI/Sources/Data and Storage/SkygramXray.swift').read_text()
        helper = source[source.index('    private static func subscriptionURL'):source.index('    static func show(context:')]
        self.run_swift('import Foundation\nenum Import {\n' + helper.replace('private static', 'static') + '}', '''
let raw = "https://example.org/a%2Fb?key=123%2B456"
for link in [raw, "happ://add/" + raw, "incy://import/https%3A%2F%2Fexample.org%2Fa%252Fb%3Fkey%3D123%252B456"] {
    precondition(Import.subscriptionURL(link)?.absoluteString == raw)
}
for link in ["", "http://example.org", "https://user:pass@example.org", "happ://add/file:///tmp/s", "garbage"] {
    precondition(Import.subscriptionURL(link) == nil)
}
''')

    def test_nortgram_badge_order_expiry_and_opt_in(self):
        badge = (ROOT / 'Swiftgram/SGSimpleSettings/Sources/NortGramBadges.swift').read_text()
        self.run_swift('''#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
enum SkygramChatFeature {
    static var nortBadges = Toggle()
    struct Toggle { var enabled = false }
}
''' + badge, '''
NortGramBadges.record(["support":0,"member":0,"admin":0,"developer":1,"premium":0], id: 21)
precondition(NortGramBadges.icons(21).isEmpty)
SkygramChatFeature.nortBadges.enabled = true
precondition(NortGramBadges.icons(21) == " 🛡🟢💎")
precondition(NortGramBadges.suffix(21, ru: true).contains("Админ"))
precondition(NortGramBadges.icons(22).isEmpty)
NortGramBadges.record(["supporter":0,"member":0], id: 22)
precondition(NortGramBadges.activeRoles(22) == ["supporter", "member"])
precondition(NortGramBadges.suffix(22, ru: true).contains("Саппортер"))
precondition(NortGramBadges.assetName(for: "supporter") == "NortGramBadgeSupporter")
precondition(NortGramBadges.label("supporter", ru: false) == "💗 Supporter")
NortGramBadges.invalidate(21)
precondition(NortGramBadges.icons(21).isEmpty)
''')

    def test_liquid_tab_bar(self):
        layout = (ROOT / 'Swiftgram/SGSimpleSettings/Sources/AyuGramTabBarLayout.swift').read_text()
        layout = layout.split('    public static var settings:')[0].replace('import ObjectiveC', '') + '}'
        liquid = (ROOT / 'submodules/TelegramUI/Sources/SkygramLiquidTabBar.swift').read_text()
        model = liquid[liquid.index('private struct SkygramPillGeometry'):]
        self.run_swift(layout + '\n' + model, """
var setting = try JSONDecoder().decode(AyuGramTabBarLayoutSettings.self, from: Data("{}".utf8))
precondition(!setting.liquidTabBar && !setting.statusMenu && setting.isDefault)
precondition(setting.compactHeight == 54 && setting.glassOpacity == 100)
precondition(!setting.avatarLeading && setting.showQuickLock && setting.showQuickNotifications)
let invalid = try JSONDecoder().decode(AyuGramTabBarLayoutSettings.self, from: Data(#"{"compactHeight":-50,"glassOpacity":500}"#.utf8))
precondition(invalid.compactHeight == 44 && invalid.glassOpacity == 100)
setting.avatarLeading = true
setting.showQuickLock = false
setting.glassOpacity = 58
setting.statusMenu = true
precondition(!setting.isDefault)
setting.liquidTabBar = true
let restored = try JSONDecoder().decode(AyuGramTabBarLayoutSettings.self, from: JSONEncoder().encode(setting))
precondition(restored.liquidTabBar && restored.statusMenu && !restored.isDefault)
precondition(restored.avatarLeading && !restored.showQuickLock && restored.glassOpacity == 58)
for width: CGFloat in [150, 179, 180, 240, 390, 1024] {
    for name: CGFloat in [0, 40, 1000] {
        for enabled in [true, false] {
            let pill = SkygramPillGeometry(available: width, nameWidth: name, search: enabled)
            precondition(pill.width <= width && pill.profileWidth >= 44 && pill.nameWidth >= 0)
            precondition(pill.searchWidth == (enabled && width >= 180 ? 46 : 0))
            precondition(pill.nameWidth + 56 <= pill.profileWidth)
        }
    }
}
private var scroll = SkygramBarScroll()
precondition(scroll.update(y: -5, collapsed: false) == nil)
precondition(scroll.update(y: -33, collapsed: false) == true)
precondition(scroll.update(y: -100, collapsed: true) == nil)
precondition(scroll.update(y: -95, collapsed: true) == nil)
precondition(scroll.update(y: -75, collapsed: true) == false)
precondition(scroll.update(y: -80, collapsed: false) == nil)
""")
        self.assertIn("isReduceMotionEnabled", liquid)
        self.assertIn("removeGestureRecognizer(pan)", liquid)
        self.assertIn("beginFromCurrentState", liquid)

    def test_panel_reset_and_preview(self):
        ui = ROOT / 'Swiftgram/SGSettingsUI/Sources'
        panels = (ui / 'AyuGramPanelsController.swift').read_text()
        preview = (ui / 'AyuGramPanelsPreviewItem.swift').read_text()
        reset = panels.split('}, reset: {', 1)[1]
        for setting in ('tabBarSearchEnabled', 'classicTabHighlight', 'showTabNames'):
            self.assertIn(setting + ' = true', reset)
        self.assertIn('AyuGramTabBarLayout.reset()', reset)
        self.assertIn('CallListSettings.defaultSettings', reset)
        self.assertIn('layout.liquidTabBar && !simple.hideTabBar', panels)
        self.assertIn('value: layout.liquidTabBar, enabled: true', panels)
        self.assertIn('if item.compactHint == nil { collapsed = false }', preview)
        self.assertIn('UIAccessibility.isReduceMotionEnabled', preview)
        self.assertNotIn('AyuGramTabBarLayout.update', preview)

    def test_wrapped_job_outlives_screen_and_clears_on_privacy_changes(self):
        source = (ROOT / 'Swiftgram/SGSettingsUI/Sources/SkygramWrappedController.swift').read_text()
        screen, worker = source.split('private final class WrappedJob:')
        self.assertIn('attach(current)', screen)
        self.assertNotIn('work.dispose()', screen)
        self.assertIn('Self.jobs[key] = self', worker)
        self.assertIn('context.account.id.int64', worker)
        self.assertIn('single.map', worker)
        self.assertIn('AyuGramHiddenChats.didChangeNotification', worker)
        self.assertIn('SkygramChatLock.didChange', worker)
        self.assertIn('UIApplication.shared.endBackgroundTask(task)', worker)
        for method in ('func cancel()', 'func finish()'):
            self.assertIn('endBackground()', worker.split(method, 1)[1].split('\n    }', 1)[0])

    def test_business_visibility_controls_are_independent(self):
        source = (ROOT / 'Swiftgram/SGSimpleSettings/Sources/SkygramChatFeatures.swift').read_text()
        self.run_swift(source, """
let panel = SkygramChatFeature.businessPanel
let label = SkygramChatFeature.businessAttribution
let keys = [panel, label].map { "skygram.features." + $0.rawValue }
keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
precondition(panel.enabled && label.enabled)
panel.enabled = false
precondition(!panel.enabled && label.enabled)
label.enabled = false
panel.enabled = true
precondition(panel.enabled && !label.enabled)
keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
""")

    def test_music_style_is_independent_of_tab_bar(self):
        ui = ROOT / 'submodules/TelegramUI/Sources'
        music = (ui / 'SkygramMusicController.swift').read_text()
        self.assertNotIn('AyuGramTabBarLayout.settings.liquidTabBar', music)
        self.assertIn('downloading: service.isDownloading(track)', music)
        for name in ('SkygramMusicController.swift', 'SkygramMusicSettings.swift'):
            text = (ui / name).read_text()
            self.assertIn('skygramMusicPresentation', text)
            self.assertIn('skygramMusicGlass ? .glass : .legacy', text)

    def test_music_download_badge(self):
        music = (ROOT / 'submodules/TelegramUI/Sources/SkygramMusicController.swift').read_text()
        model = music[music.index('private enum MusicDownloadBadge'):music.index('private final class SkygramMusicArtworkView')]
        self.run_swift(model, """
for cached in [false, true] {
    for busy in [false, true] {
        precondition(MusicDownloadBadge(enabled: false, downloading: busy, cached: cached) == .hidden)
        let expected: MusicDownloadBadge = cached ? .saved : (busy ? .saving : .hidden)
        precondition(MusicDownloadBadge(enabled: true, downloading: busy, cached: cached) == expected)
    }
}
""")

    def test_favorite_settings(self):
        source = (ROOT / 'Swiftgram/SGSettingsUI/Sources/AyuGramSettingsScreen.swift').read_text()
        model = source[source.index('private enum AyuScreenToggle'):source.index('private enum AyuScreenLink')]
        self.run_swift("""import Foundation
enum SkygramStyledSurface: String, Codable { case title }
enum SkygramChatFeature: String, Codable { case notes }
""" + model, """
private var settings = SkygramFavoriteSettings(account: -812735)
settings.clear()
settings = SkygramFavoriteSettings(account: -812735)
settings.set(.streaks, pinned: true)
settings.set(.styledSurface(.title), pinned: true)
settings.set(.chatFeature(.notes), pinned: true)
settings.set(.streaks, pinned: true)
precondition(SkygramFavoriteSettings(account: -812735).keys == [.streaks, .chatFeature(.notes), .styledSurface(.title)])
precondition(SkygramFavoriteSettings(account: -812736).keys.isEmpty)
settings.set(.chatFeature(.notes), pinned: false)
precondition(SkygramFavoriteSettings(account: -812735).keys == [.streaks, .styledSurface(.title)])
settings.clear()
precondition(SkygramFavoriteSettings(account: -812735).keys.isEmpty)
""")

    def test_settings_row_order(self):
        for file, function in [('AyuGramSettingsScreen', 'ayuScreenAllEntries'),
                               ('AyuGramPanelsController', 'ayuPanelsEntries')]:
            source = (ROOT / 'Swiftgram/SGSettingsUI/Sources' / (file + '.swift')).read_text()
            body = source.split('private func ' + function + '(', 1)[1].split('return entries', 1)[0]
            ids = [int(value) for value in re.findall(r'entries\.append\(\.\w+\(id: (\d+)', body)]
            self.assertGreater(len(ids), 10)
            self.assertEqual(ids, sorted(set(ids)), file)

    def test_settings_search_tokens_and_scroll_position(self):
        source = (ROOT / 'Swiftgram/SGSettingsUI/Sources/SkygramSearchRow.swift').read_text()
        self.run_swift("""
import Foundation
struct ListViewScrollToItem {
    enum Position { case top(Double) }
    enum Curve { case Default(duration: Double?) }
    enum Direction { case Down }
    let index: Int
    let position: Position
    let animated: Bool
    let curve: Curve
    let directionHint: Direction
}
""" + source[source.index("func skygramSearchScroll"):], """
precondition(skygramSearchMatches(" FPS  камера ", "Камера · Частота кадров FPS"))
precondition(skygramSearchMatches("стекло", "Стёкло"))
precondition(!skygramSearchMatches("fps микрофон", "Камера · FPS"))
precondition(!skygramSearchMatches("   ", "loop"))
precondition(skygramSearchScroll(94, ids: [90, 91, 94, 95])?.index == 2)
precondition(skygramSearchScroll(91, ids: [90, 94]) == nil)
precondition(skygramSearchScroll(nil, ids: []) == nil)
""")

    def test_style_schedule(self):
        source = (ROOT / 'Swiftgram/SGSimpleSettings/Sources/SkygramSchedule.swift').read_text()
        self.run_swift(source, """
public enum DesignStyle: String { case classic, nothing }
var cal = Calendar(identifier: .gregorian)
cal.timeZone = TimeZone(secondsFromGMT: 0)!
func at(_ hour: Int) -> Date { Date(timeIntervalSince1970: Double(hour * 3600)) }
var schedule = SkygramSchedule()
precondition(schedule.style(at: at(8), calendar: cal) == nil)
precondition(schedule.nextChange(after: at(0), calendar: cal) == nil)
schedule.enabled = true
precondition(schedule.style(at: at(8), calendar: cal) == .classic)
precondition(schedule.style(at: at(21), calendar: cal) == .nothing)
precondition(schedule.nextChange(after: at(8), calendar: cal) == at(21))
precondition(schedule.nextChange(after: at(21), calendar: cal) == at(32))
schedule.dayHour = 22
schedule.nightHour = 6
for hour in 0..<24 {
    precondition(schedule.style(at: at(hour), calendar: cal) == (hour >= 22 || hour < 6 ? .classic : .nothing))
}
for hour in [-1, 6, 24] {
    schedule.dayHour = hour
    precondition(!schedule.valid && schedule.nextChange(after: at(0), calendar: cal) == nil)
}
""")

    def test_recording_input_preference_is_scoped_to_automatic_recording(self):
        source = (ROOT / 'submodules/TelegramAudio/Sources/ManagedAudioSessionTypes.swift').read_text()
        self.run_swift(source, """
for video in [false, true] {
    let recorder = ManagedAudioSessionType.record(speaker: false, video: video, withOthers: true)
    precondition(recorder.prefersDeviceMic(outputMode: .system, enabled: true, respectSystem: false))
    precondition(recorder.prefersDeviceMic(outputMode: .speakerIfNoHeadphones, enabled: true, respectSystem: false))
    precondition(!recorder.prefersDeviceMic(outputMode: .system, enabled: false, respectSystem: false))
    precondition(!recorder.prefersDeviceMic(outputMode: .system, enabled: true, respectSystem: true))
    precondition(!recorder.prefersDeviceMic(outputMode: .custom(.headphones), enabled: true, respectSystem: false))
}
for other in [ManagedAudioSessionType.voiceCall, .videoCall, .play(mixWithOthers: true), .ambient] {
    precondition(!other.prefersDeviceMic(outputMode: .system, enabled: true, respectSystem: false))
}
""")

    def test_music_upload_is_account_local(self):
        source = (ROOT / 'Swiftgram/SGSimpleSettings/Sources/SkygramMusicPreferences.swift').read_text()
        self.run_swift(source, """
enum AyuGramSettings { static let didChange = Notification.Name("test.preferences") }
enum AyuGramTabBarLayout { static func notifyChanged() {} }
precondition(SkygramMusicPreferences.showTab)
SkygramMusicPreferences.showTab = false
precondition(!SkygramMusicPreferences.showTab)
SkygramMusicPreferences.showTab = true
SkygramMusicPreferences.setUploadsLikes(false, account: 121)
precondition(!SkygramMusicPreferences.uploadsLikes(account: 121))
precondition(SkygramMusicPreferences.uploadsLikes(account: 122))
SkygramMusicPreferences.setUploadsLikes(true, account: 121)
precondition(SkygramMusicPreferences.uploadsLikes(account: 121))
""")

    def test_optional_chat_actions_and_widgets(self):
        models = ROOT / 'Swiftgram/SGSimpleSettings/Sources'
        source = '\n'.join((models / name).read_text() for name in (
            'SkygramSwipeActions.swift', 'SkygramSnippets.swift', 'SkygramWidgetsSettings.swift'))
        self.run_swift(source, """
SkygramSwipeSettings.up = .select
SkygramSwipeSettings.right = .reply
SkygramSwipeSettings.down = .contextMenu
precondition(SkygramSwipeSettings.action(verticalOffset: 0) == .reply)
precondition(SkygramSwipeSettings.action(verticalOffset: 36) == .reply)
precondition(SkygramSwipeSettings.action(verticalOffset: 37) == .contextMenu)
var slot = 0
for (y, expected) in [(-37, -1), (-35, -1), (-28, 0), (37, 1), (31, 1), (28, 0), (-45, -1), (50, 1), (0, 0)] {
    slot = SkygramSwipeSettings.slot(verticalOffset: Double(y), previous: slot)
    precondition(slot == expected)
}
precondition(Set(SkygramSwipeAction.allCases.map { $0.symbol }).count == SkygramSwipeAction.allCases.count)
SkygramSwipeSettings.enabled = false
precondition(SkygramSwipeSettings.action(verticalOffset: -80) == .reply)
SkygramSwipeSettings.enabled = true
precondition(SkygramSwipeSettings.action(verticalOffset: -80) == .select)
SkygramSnippets.setQuickReply("saved", account: 1, peer: 5)
SkygramSnippets.enabled = false
precondition(SkygramSnippets.expansion(for: "/quick", account: 1, peer: 5) == nil)
SkygramSnippets.enabled = true
precondition(SkygramSnippets.expansion(for: "/quick", account: 1, peer: 5) == "saved")
for flags in 0..<32 {
    SkygramWidgetsSettings.enabled = flags & 1 != 0
    SkygramWidgetsSettings.weather = flags & 2 != 0
    SkygramWidgetsSettings.currency = flags & 4 != 0
    SkygramWidgetsSettings.hideInSearch = flags & 8 != 0
    let visible = flags & 1 != 0 && flags & 6 != 0 && flags & 24 != 24
    precondition(SkygramWidgetsSettings.isVisible(searching: flags & 16 != 0) == visible)
}
""")

    def test_chat_export_escapes_html_and_keeps_attachment_names_in_json(self):
        source = (ROOT / 'Swiftgram/SGSimpleSettings/Sources/SkygramChatExportFormats.swift').read_text()
        self.run_swift(source, '''
let message = SkygramExportMessage(id: 5, timestamp: 0, author: "<Alice>", text: "<script>alert(1)</script> & hello", mediaFile: "file #1.jpg", mediaOmitted: false)
let html = SkygramChatExportFormats.html(title: "<chat>", messages: [message])
precondition(!html.contains("<script>") && html.contains("&lt;script&gt;"))
precondition(html.contains("file%20%231.jpg") && html.contains("&lt;Alice&gt;"))
let data = try SkygramChatExportFormats.json(title: "<chat>", messages: [message])
let decoded = try JSONSerialization.jsonObject(with: data) as! [String: Any]
let messages = decoded["messages"] as! [[String: Any]]
precondition(messages[0]["mediaFile"] as? String == "file #1.jpg")
precondition(messages[0]["text"] as? String == "<script>alert(1)</script> & hello")
''')

    def test_snippets_only_expand_exact_valid_commands(self):
        source = (ROOT / 'Swiftgram/SGSimpleSettings/Sources/SkygramSnippets.swift').read_text()
        source = source.replace('UserDefaults.standard', 'defaults')
        source = source.replace('import Foundation', '''import Foundation
let suite = "skygram.snippets.test." + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
''', 1)
        self.run_swift(source, '''
precondition(SkygramSnippets.set(command: "/Hello", text: "Hi there!"))
precondition(SkygramSnippets.expansion(for: "/hello") == "Hi there!")
precondition(SkygramSnippets.expansion(for: "/HELLO") == "Hi there!")
precondition(SkygramSnippets.expansion(for: "/hello world") == nil)
precondition(SkygramSnippets.expansion(for: "//hello") == nil)
precondition(!SkygramSnippets.set(command: "not valid", text: "x"))
precondition(!SkygramSnippets.set(command: "test", text: " "))
SkygramSnippets.setQuickReply("Chat only", account: 1, peer: 2)
precondition(SkygramSnippets.expansion(for: "/quick", account: 1, peer: 2) == "Chat only")
precondition(SkygramSnippets.expansion(for: "/quick", account: 1, peer: 3) == nil)
precondition(SkygramSnippets.suggestions(prefix: "", account: 1, peer: 2).first?.0 == "/quick")
precondition(SkygramSnippets.suggestions(prefix: "HE", account: 1, peer: 2).first?.1 == "Hi there!")
precondition(SkygramSnippets.suggestions(prefix: "q", account: 1, peer: 3).isEmpty)
SkygramSnippets.suggestionsEnabled = false
precondition(SkygramSnippets.suggestions(prefix: "", account: 1, peer: 2).isEmpty)
precondition(SkygramSnippets.expansion(for: "/hello") == "Hi there!")
precondition(SkygramSnippets.expansion(for: "/quick", account: 2, peer: 2) == nil)
SkygramSnippets.setQuickReply("", account: 1, peer: 2)
precondition(SkygramSnippets.quickReply(account: 1, peer: 2) == nil)
SkygramSnippets.remove(command: "/hello")
precondition(SkygramSnippets.expansion(for: "/hello") == nil)
defaults.removePersistentDomain(forName: suite)
''')

    def test_local_folders_and_pins_are_scoped_and_ordered(self):
        source = (ROOT / 'Swiftgram/SGSimpleSettings/Sources/SkygramLocalPins.swift').read_text() + '\n' + (ROOT / 'Swiftgram/SGSimpleSettings/Sources/SkygramLocalFolders.swift').read_text()
        source = source.replace('UserDefaults.standard', 'defaults')
        source = source.replace('import Foundation', '''import Foundation
let suite = "skygram.folders.test." + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
''', 1)
        self.run_swift(source, '''
SkygramLocalPins.setPinned(true, account: 1, peer: 5)
SkygramLocalPins.setPinned(true, account: 1, peer: 6)
SkygramLocalPins.setPinned(true, account: 1, peer: 5)
precondition(SkygramLocalPins.peers(account: 1) == [5, 6])
precondition(SkygramLocalPins.peers(account: 2).isEmpty)
SkygramLocalPins.setPinned(false, account: 1, peer: 5)
precondition(SkygramLocalPins.peers(account: 1) == [6])
precondition(SkygramLocalFolders.create(name: " Work ", account: 1, peer: 5))
precondition(SkygramLocalFolders.create(name: "Friends", account: 1, peer: 6))
precondition(!SkygramLocalFolders.create(name: "  ", account: 1, peer: 0))
precondition(SkygramLocalFolders.showAsTabs)
SkygramLocalFolders.showAsTabs = false
precondition(SkygramLocalFolders.tabFolders(account: 1).isEmpty)
SkygramLocalFolders.showAsTabs = true
let tabs = SkygramLocalFolders.tabFolders(account: 1)
precondition(tabs.count == 2 && tabs[0].0 < -1 && tabs[1].0 != tabs[0].0)
precondition(SkygramLocalFolders.create(name: "Private", account: 3, peer: 5, code: "123"))
precondition(SkygramLocalFolders.tabFolders(account: 3).isEmpty)
let folders = SkygramLocalFolders.folders(account: 1)
precondition(folders.count == 2 && folders[0].name == "Work")
SkygramLocalFolders.toggle(peer: 6, id: folders[0].id, account: 1)
SkygramLocalFolders.setColor(9, id: folders[0].id, account: 1)
SkygramLocalFolders.moveFirst(id: folders[1].id, account: 1)
precondition(SkygramLocalFolders.tabFolders(account: 1).first?.0 == tabs[1].0)
let updated = SkygramLocalFolders.folders(account: 1)
precondition(updated[0].name == "Friends" && updated[1].peers == [6, 5] && updated[1].color == 5)
precondition(SkygramLocalFolders.folders(account: 2).isEmpty)
SkygramLocalFolders.remove(id: folders[0].id, account: 1)
precondition(SkygramLocalFolders.folders(account: 1).count == 1)
precondition(SkygramLocalFolders.create(name: "Empty", account: 1, peer: 0))
let newFolder = SkygramLocalFolders.folders(account: 1)[1]
precondition(newFolder.peers.isEmpty)
SkygramLocalFolders.updateSelection([7, 7, 9], replacing: [], id: newFolder.id, account: 1)
SkygramLocalFolders.updateSelection([8], replacing: [7], id: newFolder.id, account: 1)
precondition(SkygramLocalFolders.folders(account: 1)[1].peers == [9, 8])
SkygramLocalFolders.rename(" Renamed ", id: newFolder.id, account: 1)
SkygramLocalFolders.move(id: newFolder.id, by: -1, account: 1)
precondition(SkygramLocalFolders.folders(account: 1).first?.name == "Renamed")
defaults.removePersistentDomain(forName: suite)
''')

    def test_streak_requires_both_people_and_three_consecutive_local_days(self):
        source = (ROOT / 'Swiftgram/SGSimpleSettings/Sources/SkygramStreak.swift').read_text()
        self.run_swift(source, '''
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
let start = calendar.date(from: DateComponents(year: 2026, month: 3, day: 27, hour: 12))!
func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: start)! }
var streak = SkygramStreak()
for index in 0 ..< 3 {
    streak.record(date: day(index), outgoing: true, calendar: calendar)
    streak.record(date: day(index), outgoing: false, calendar: calendar)
}
precondition(streak.count(now: day(2), calendar: calendar) == 1)
precondition(streak.count(now: day(3), calendar: calendar) == 1)
streak.record(date: day(3), outgoing: true, calendar: calendar)
precondition(streak.count(now: day(3), calendar: calendar) == 1)
streak.record(date: day(3), outgoing: false, calendar: calendar)
precondition(streak.count(now: day(3), calendar: calendar) == 2)
precondition(streak.week(now: day(3), calendar: calendar).map { $0.state } == [0, 0, 0, 3, 3, 3, 3])
streak.record(date: day(4), outgoing: false, calendar: calendar)
precondition(streak.week(now: day(4), calendar: calendar).last?.state == 2)
precondition(streak.count(now: day(5), calendar: calendar) == 0)
let restored = try JSONDecoder().decode(SkygramStreak.self, from: JSONEncoder().encode(streak))
precondition(restored == streak)
let now = Date()
let account = Int64.random(in: 1 ..< Int64.max)
let peer: Int64 = 123
var observations: [(date: Date, outgoing: Bool)] = []
for offset in 0 ..< 3 {
    let date = calendar.date(byAdding: .day, value: -offset, to: now)!
    observations.append((date, true))
    observations.append((date, false))
}
precondition(SkygramStreakStore.suffix(account: account, peer: peer).isEmpty)
SkygramStreakStore.record(account: account, peer: peer, messages: observations)
precondition(SkygramStreakStore.suffix(account: account, peer: peer) == " 🔥1")
precondition(SkygramStreakStore.count(account: account, peer: peer) == 1)
precondition(SkygramStreakStore.count(account: account, peer: peer + 1) == 0)
precondition(SkygramStreakStore.count(account: account + 1, peer: peer) == 0)
UserDefaults.standard.removeObject(forKey: "skygram.streak.v1.\\(account).\\(peer)")
''')

    def test_registration_estimate_boundaries(self):
        source = (ROOT / 'Swiftgram/SGSimpleSettings/Sources/SkygramRegistrationEstimate.swift').read_text()
        self.run_swift(source, '''
precondition(SkygramRegistrationEstimate.month(for: 0) == nil)
precondition(SkygramRegistrationEstimate.month(for: 2_500_000_000) == nil)
precondition(SkygramRegistrationEstimate.month(for: 7_900_000_000) == nil)
let first = SkygramRegistrationEstimate.month(for: 1)!
precondition(first.year == 2013 && first.month == 8)
let modern = SkygramRegistrationEstimate.month(for: 5_000_000_000)!
precondition(modern.year == 2021 && modern.month == 12)
''')

    def test_public_proxy_feed_rejects_bad_links_and_keeps_recent_unique(self):
        source = (ROOT / 'Swiftgram/SGSimpleSettings/Sources/SkygramProxyFeed.swift').read_text()
        self.run_swift(source, '''
let secret = String(repeating: "a", count: 32)
let good = "tg://proxy?server=one.example.com&amp;port=443&amp;secret=" + secret
let latest = "https://t.me/proxy?server=two.example.com&port=8443&secret=" + secret
let invalid = "tg://proxy?server=localhost&port=443&secret=" + secret
let duplicateParameter = "tg://proxy?server=evil.example&server=good.example&port=443&secret=" + secret
let result = SkygramProxyFeed.parse([good, invalid, duplicateParameter, good, latest].joined(separator: " "))
precondition(result.count == 2 && result[0].host == "two.example.com" && result[1].host == "one.example.com")
precondition(SkygramProxyFeed.parse("tg://proxy?server=127.0.0.1&port=443&secret=" + secret).isEmpty)
precondition(SkygramProxyFeed.parse("tg://proxy?server=proxy.example&port=0&secret=" + secret).isEmpty)
precondition(SkygramProxyFeed.parse("tg://proxy?server=proxy.example&port=443&secret=garbage").isEmpty)
let many = (0 ..< 20).map { "tg://proxy?server=p\\($0).example.com&port=443&secret=" + secret }.joined(separator: " ")
let limited = SkygramProxyFeed.parse(many)
precondition(limited.count == 8 && limited[0].host == "p19.example.com" && limited[7].host == "p12.example.com")
func allows(_ enabled: Bool = true, _ foreground: Bool = true, _ network: Bool = true, _ manual: Bool = false, _ managed: Bool = false, _ healthy: Bool = false, _ grace: Bool = true) -> Bool {
    SkygramAutoProxyPolicy.maySwitch(enabled: enabled, foreground: foreground, networkAvailable: network, manualProxyActive: manual, managedProxyActive: managed, managedConnectionHealthy: healthy, graceElapsed: grace)
}
precondition(allows())
precondition(!allows(true, true, true, true))
precondition(!allows(true, true, false))
precondition(!allows(true, true, true, false, true, true))
precondition(!allows(true, true, true, false, true, false, false))
precondition(allows(true, true, true, false, true, false, true))
''')

    def test_visual_style_persistence_and_restart_snapshot(self):
        source = (ROOT / 'Swiftgram/SGSimpleSettings/Sources/SkygramVisualStyle.swift').read_text()
        source += '\n' + (ROOT / 'Swiftgram/SGSimpleSettings/Sources/DesignStyle.swift').read_text()
        source = source.replace('UserDefaults.standard', 'defaults')
        source = source.replace('import Foundation', '''import Foundation
let suite = "skygram.style.test." + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
struct Extra { var disableLiquidGlass = false }
final class AyuGramSettings {
    static let shared = AyuGramSettings()
    var extra = Extra()
    func updateExtra(_ apply: (inout Extra) -> Void) { apply(&extra) }
}''', 1)
        self.run_swift(source, '''
precondition(SkygramVisualStyle.selected == .skygram)
precondition(SkygramVisualStyle.atLaunch == .skygram)
precondition(SkygramVisualStyle.bubbleShape == .style && SkygramVisualStyle.bubbleShapeAtLaunch == .style)
SkygramVisualStyle.selectBubbleShape(.square)
precondition(SkygramVisualStyle.bubbleShape == .square && SkygramVisualStyle.bubbleShapeAtLaunch == .style)
SkygramVisualStyle.select(.material)
precondition(SkygramVisualStyle.selected == .material && !AyuGramSettings.shared.extra.disableLiquidGlass)
precondition(SkygramVisualStyle.atLaunch == .skygram)
SkygramVisualStyle.selectAccent(9)
precondition(SkygramVisualStyle.accent == 7)
SkygramDetail.wallpaperAccent.enabled = true
SkygramVisualStyle.updateWallpaperAccent(3)
precondition(SkygramVisualStyle.accent == 3)
SkygramVisualStyle.updateWallpaperAccent(nil)
precondition(SkygramVisualStyle.accent == 7)
SkygramVisualStyle.updateWallpaperAccent(4)
SkygramDetail.wallpaperAccent.enabled = false
precondition(SkygramVisualStyle.accent == 7)
SkygramDetail.typingTravel.amount = -10
SkygramDetail.playerSpeed.amount = 140
precondition(SkygramDetail.typingTravel.strength == 0 && SkygramDetail.playerSpeed.durationFactor == 0.5)
SkygramDetail.resetMotion()
precondition(SkygramDetail.typingTravel.strength == 1 && SkygramDetail.playerSpeed.durationFactor == 1)
SkygramVisualStyle.setMaterialBrightness(20)
SkygramVisualStyle.setMaterialSaturation(80)
precondition(SkygramVisualStyle.materialBrightness == 20 && SkygramVisualStyle.materialSaturation == 80)
precondition(SkygramVisualStyle.materialBrightnessAtLaunch == 50 && SkygramVisualStyle.materialSaturationAtLaunch == 50)
SkygramVisualStyle.select(.nothing)
precondition(SkygramVisualStyle.accent == 0)
SkygramVisualStyle.selectAccent(1)
SkygramVisualStyle.select(.material)
precondition(SkygramVisualStyle.accent == 7)
precondition(SkygramVisualStyle.accentAtLaunch == 0)
SkygramVisualStyle.select(.classic)
precondition(SkygramVisualStyle.selected == .classic && AyuGramSettings.shared.extra.disableLiquidGlass)
precondition(!SkygramDesignPart.enabled)
SkygramDesignPart.enabled = true
SkygramDesignPart.tabBar.selection = .nothing
SkygramDesignPart.chatList.selection = .materialExpressive
SkygramDesignPart.messages.selection = .iMessage
SkygramDesignPart.profile.selection = .classic
SkygramDesignPart.music.selection = .nothing
SkygramDesignPart.player.selection = .materialExpressive
precondition(SkygramDesignPart.composer.style == .iMessage)
SkygramDesignPart.composer.selection = .nothing
SkygramDesignPart.chatTitle.selection = .iMessage
SkygramDesignPart.menu.selection = .materialExpressive
SkygramDesignPart.reactions.selection = .nothing
SkygramDesignPart.navigation.selection = .classic
SkygramDesignPart.chatCardRoundness = 150
precondition(SkygramDesignPart.chatCardRoundness == 100)
SkygramDesignPart.composerRoundness = 150
precondition(SkygramDesignPart.composerRoundness == 100)
SkygramVisualStyle.selectAccent(6, for: .material)
precondition(SkygramVisualStyle.accent(for: .material) == 6)
precondition(DesignStyle.current == .classic)
for base in DesignStyle.allCases {
    DesignStyle.select(base)
    precondition(SkygramDesignPart.menu.style == .materialExpressive)
    precondition(SkygramDesignPart.reactions.style == .nothing && SkygramDesignPart.navigation.style == .classic)
    precondition(SkygramDesignPart.tabBar.style == .nothing)
    precondition(SkygramDesignPart.chatList.style == .materialExpressive)
    precondition(SkygramDesignPart.messages.style == .iMessage)
    precondition(SkygramDesignPart.profile.style == .classic)
    precondition(SkygramDesignPart.music.style == .nothing && SkygramDesignPart.player.style == .materialExpressive)
    precondition(SkygramDesignPart.composer.style == .nothing && SkygramDesignPart.chatTitle.style == .iMessage)
    SkygramDesignPart.enabled = false
    precondition(SkygramDesignPart.composerRoundness == nil)
    precondition(SkygramDesignPart.allCases.allSatisfy { $0.style == base })
    SkygramDesignPart.enabled = true
}
SkygramDesignPart.tabBar.selection = nil
precondition(SkygramDesignPart.tabBar.style == DesignStyle.current)
defaults.set("invalid", forKey: "skygram.designMix.messages")
precondition(SkygramDesignPart.messages.style == DesignStyle.current)
SkygramDesignPart.reset()
precondition(SkygramDesignPart.composerRoundness == nil)
precondition(SkygramDesignPart.allCases.allSatisfy { $0.selection == nil && $0.style == DesignStyle.current })
defaults.removePersistentDomain(forName: suite)
''')

    def test_video_settings_decode_legacy_and_roundtrip(self):
        source = (ROOT / 'Swiftgram/SGSimpleSettings/Sources/AyuGramVideoSettings.swift').read_text()
        source = source.split('public final class AyuGramVideoSettingsStore', 1)[0]
        self.run_swift(source, '''
let decoder = JSONDecoder()
let old = try decoder.decode(AyuGramVideoSettings.self, from: Data("{}".utf8))
precondition(old.cameraJPEGQuality == 93 && !old.roundUltraWide && old.standardCameraSettings)
precondition(!old.askRoundCamera)
precondition(SkygramRoundCameraChoice.consume() == nil)
var priority = old
priority.rememberRoundCamera = true
priority.lastRoundCameraBack = true
precondition(!priority.initialRoundCameraBack(choice: false, defaultBack: false))
precondition(priority.initialRoundCameraBack(choice: nil, defaultBack: false))
priority.rememberRoundCamera = false
precondition(!priority.initialRoundCameraBack(choice: nil, defaultBack: false))
SkygramRoundCameraChoice.nextIsBack = false
precondition(SkygramRoundCameraChoice.consume() == false)
precondition(SkygramRoundCameraChoice.consume() == nil)
var changed = old
changed.cameraJPEGQuality = 75
changed.roundUltraWide = true
changed.standardCameraSettings = false
changed.backVideoWidth = 3840
changed.backVideoFPS = 60
let restored = try decoder.decode(AyuGramVideoSettings.self, from: JSONEncoder().encode(changed))
precondition(restored.cameraJPEGQuality == 75 && restored.roundUltraWide)
precondition(!restored.standardCameraSettings && restored.backVideoWidth == 3840 && restored.backVideoFPS == 60)
''')
