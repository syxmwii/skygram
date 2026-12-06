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
precondition(SkygramVisualStyle.accent == 2)
SkygramVisualStyle.select(.nothing)
precondition(SkygramVisualStyle.accent == 0)
SkygramVisualStyle.selectAccent(1)
SkygramVisualStyle.select(.material)
precondition(SkygramVisualStyle.accent == 2)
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
