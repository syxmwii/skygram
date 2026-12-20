"""Portable checks for the NortGram UI and profile integration."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


class NortGramIntegrationTests(unittest.TestCase):
    def test_interactive_pop_does_not_wait_for_render(self):
        navigation = read("submodules/Display/Source/Navigation/NavigationContainer.swift")
        pop = navigation.split("func interactivePopBegan(", 1)[1].split("func interactivePopChanged(", 1)[0]
        self.assertIn("!AyuGramRenderGate.isSuspended", pop)
        self.assertIn("recursivelyEnsureDisplaySynchronously(false)", pop)
        self.assertNotIn("recursivelyEnsureDisplaySynchronously(true)", pop)

    def test_proxy_policy_attached_before_and_after_login(self):
        account = read("submodules/TelegramCore/Sources/Account/Account.swift")
        self.assertEqual(account.count("effectiveProxySignal(accountManager).start"), 2)
        self.assertIn("disabled ? nil :", account)
        network = read("submodules/TelegramCore/Sources/Network/Network.swift")
        self.assertIn("SkygramProxyConditions.shouldBypassProxy ? nil :", network)

    def test_settings_sections_have_one_parent(self):
        settings = read("Swiftgram/SGSettingsUI/Sources/AyuGramSettingsScreen.swift")
        pages = settings.split("var sections: [AyuScreenSection] {", 1)[1].split("var titleKey:", 1)[0]
        sections = {}
        for page, children in re.findall(r"case \.(\w+):\s+return \[([^\]]+)\]", pages):
            for section in re.findall(r"\.(\w+)", children):
                self.assertNotIn(section, sections)
                sections[section] = page
        for section, page in {"history":"privacy", "business":"appearance", "proxy":"proxy",
                              "localFolders":"local", "simulation":"local"}.items():
            self.assertEqual(sections.get(section), page)
        toggles = [line for line in settings.splitlines() if "entries.append(.toggle(" in line]
        self.assertFalse(any("key: .disableLiquidGlass," in line for line in toggles))

    @unittest.skipUnless(shutil.which("swift"), "Swift unavailable")
    def test_outline_migration_and_profile_badge(self):
        effects = read("Swiftgram/SGSimpleSettings/Sources/AyuGramEffectsSettings.swift").split("public extension AyuGramSettings", 1)[0]
        badges = read("Swiftgram/SGSimpleSettings/Sources/NortGramBadges.swift")
        program = """
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
enum AyuLegacyUILaunch { static let isEnabled = false }
enum SkygramChatFeature {
    static var nortBadges = Toggle()
    struct Toggle { var enabled = false }
}
""" + effects + badges + """
let decoder = JSONDecoder()
var old = try decoder.decode(AyuGramEffectsSettings.self, from: Data("{}".utf8))
precondition(!old.bubbleOutline)
old.bubbleOutline = true
let updated = try decoder.decode(AyuGramEffectsSettings.self, from: JSONEncoder().encode(old))
precondition(updated.bubbleOutline)
precondition(NortGramBadges.profileKind(8) == nil)
precondition(NortGramBadges.profileKind(8, ownProfile: true) == "ng.member")
SkygramChatFeature.nortBadges.enabled = true
NortGramBadges.record(["member": 0, "developer": 0], id: 8)
precondition(NortGramBadges.profileKind(8) == "ng.developer")
for role in NortGramBadges.roles where role != "none" {
    let path = "Swiftgram/SGSettingsUI/Images.xcassets/" + NortGramBadges.assetName(for: role) + ".imageset/Contents.json"
    precondition(FileManager.default.fileExists(atPath: path))
    precondition(NortGramBadges.explanation("ng." + role, ru: true) != nil)
}
"""
        with tempfile.TemporaryDirectory() as tmp:
            script = Path(tmp) / "main.swift"
            script.write_text(program)
            subprocess.run(["swift", str(script)], cwd=ROOT, timeout=30, check=True)
