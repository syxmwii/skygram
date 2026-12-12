"""Exercise portable preference and registration models without building the iOS app."""
from pathlib import Path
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

    def test_music_upload_is_account_local(self):
        source = (ROOT / 'Swiftgram/SGSimpleSettings/Sources/SkygramMusicPreferences.swift').read_text()
        self.run_swift(source, """
enum AyuGramSettings { static let didChange = Notification.Name("test.preferences") }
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
let folders = SkygramLocalFolders.folders(account: 1)
precondition(folders.count == 2 && folders[0].name == "Work")
SkygramLocalFolders.toggle(peer: 6, id: folders[0].id, account: 1)
SkygramLocalFolders.setColor(9, id: folders[0].id, account: 1)
SkygramLocalFolders.moveFirst(id: folders[1].id, account: 1)
let updated = SkygramLocalFolders.folders(account: 1)
precondition(updated[0].name == "Friends" && updated[1].peers == [6, 5] && updated[1].color == 5)
precondition(SkygramLocalFolders.folders(account: 2).isEmpty)
SkygramLocalFolders.remove(id: folders[0].id, account: 1)
precondition(SkygramLocalFolders.folders(account: 1).count == 1)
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
SkygramStreakStore.record(account: account, peer: peer, messages: observations)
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
