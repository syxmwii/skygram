"""Regression checks for component switches and tab style migration."""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


class StyleSurfacesTests(unittest.TestCase):
    def test_selectable_surfaces_have_consumers(self):
        settings = read("Swiftgram/SGSettingsUI/Sources/SkygramVisualStyleController.swift")
        options = settings.split("private func styledSurface(", 1)[1].split("default:", 1)[0]
        consumers = {
            "title": "TelegramUI/Components/ChatTitleView/Sources/ChatTitleComponent.swift",
            "menu": "TelegramUI/Components/ContextControllerImpl/Sources/ContextControllerActionsStackNode.swift",
            "reaction": "Components/ReactionButtonListComponent/Sources/ReactionButtonListComponent.swift",
            "motion": "TabBarUI/Sources/TabBarNode.swift",
            "navigation": "TelegramUI/Sources/ChatHistoryNavigationButtonNode.swift",
        }
        self.assertCountEqual(re.findall(r"return \.(\w+)", options) + ["motion"], consumers)
        self.assertIn("surface.enabled = false", settings)
        self.assertIn("surface?.enabled = true", settings)
        self.assertIn("SkygramStyledSurface.motion.enabled = value", settings)
        for option, path in consumers.items():
            with self.subTest(option=option):
                self.assertIn("SkygramStyledSurface." + option, read("submodules/" + path))

    def test_tab_morph_respects_reduced_motion_and_preserves_underline(self):
        bridge = read("submodules/TelegramPresentationData/Sources/SkygramStyleSpec.swift")
        self.assertIn("tokens.style == .nothing ? .underline", bridge)
        bar = read("submodules/TabBarUI/Sources/TabBarNode.swift")
        pop = bar.split("private func animateSkygramSelectionPop", 1)[1].split("private func skygramSelection", 1)[0]
        self.assertLess(pop.index("!UIAccessibility.isReduceMotionEnabled"), pop.index("CASpringAnimation"))
        self.assertIn("SkygramStyledSurface.motion.enabled", pop)
