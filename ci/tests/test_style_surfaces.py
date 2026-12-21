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

    def test_global_theme_reaches_native_telegram_surfaces(self):
        theme = read("submodules/TelegramPresentationData/Sources/SkygramVisualTheme.swift")
        self.assertIn("private func skygramApplyGlobalSurfaces", theme)
        helper = theme.split("private func skygramApplyGlobalSurfaces", 1)[1].split("private func skygramMaterialTheme", 1)[0]
        for surface in ("theme.intro", "theme.passcode", "theme.list.freeInputField", "theme.chatList", "theme.chat.serviceMessage", "theme.chat.message.freeform", "theme.actionSheet", "theme.contextMenu", "theme.rootController", "theme.inAppNotification", "theme.chart"):
            with self.subTest(surface=surface):
                self.assertIn(surface, helper)
        self.assertNotIn("UIColor(sgRGB:", theme)
        # Apply roles per palette. Reapplying navigation colours after mixing loses the other choices.
        mixer = theme.split("func skygramVisualTheme(", 1)[1].split("public func skygramDialogAppearance", 1)[0]
        self.assertNotIn("skygramApplyGlobalSurfaces(", mixer)
        self.assertEqual(theme.count("return skygramApplyGlobalSurfaces(result"), 2)

    def test_imessage_attachment_plus_starts_with_native_glass_media_list(self):
        source = read("submodules/TelegramUI/Sources/ChatControllerOpenAttachmentMenu.swift")
        composer = read("submodules/TelegramUI/Sources/Chat/ChatControllerLoadDisplayNode.swift")
        self.assertIn("showTypeList: SkygramDesignPart.composer.style == .iMessage", composer)
        self.assertIn("showTypeList: Bool = false", source)
        self.assertIn("self.presentAttachmentTypeList(choices, sourceView: sourceView)", source)
        self.assertIn("openPicker(choices, allButtons, selected, dataSettings)", source)
        self.assertIn("actionsOnTop: true", source)
        self.assertIn("case .gallery: (title, symbol) = (strings.Attachment_Gallery", source)
        self.assertIn("forceGlass: showTypeList", source)
        self.assertIn("style: .glass", source)
        controller = read("submodules/AttachmentUI/Sources/AttachmentController.swift")
        self.assertIn("forceGlass: Bool = false", controller)
        self.assertIn("AyuLegacyUI.isEnabled && !forceGlass", controller)

    def test_chat_snow_follows_settings_and_survives_wallpaper_replacement(self):
        node = read("submodules/TelegramUI/Sources/ChatControllerNode.swift")
        snow = node.split("private func updateSnow()", 1)[1].split("private var isInFocus", 1)[0]
        self.assertIn("let host = self.historyNodeContainer.layer", snow)
        self.assertIn("host.insertSublayer(layer, at: 0)", snow)
        self.assertNotIn("backgroundNode.layer", snow)
        self.assertNotIn("SkygramStyledSurface.motion", snow)
        self.assertIn("SkygramChatFeature.chatSnow.enabled", snow)
        self.assertIn("snowLayer?.removeFromSuperlayer()", snow)
        self.assertIn("if snowLayer?.frame == bounds { return }", snow)
        layout = node.split("transition.updateBounds(node: self.historyNodeContainer, bounds: contentBounds)", 1)[1]
        self.assertIn("self.updateSnow()", layout.split("if let pendingSwitchToChatLocation", 1)[0])
        observers = node.split("for name in [AyuGramSettings.didChange,", 1)[1].split("self.contentContainerNode.contentNode.addSubnode(self.messageTransitionNode)", 1)[0]
        for trigger in ("reduceMotionStatusDidChangeNotification", "NSProcessInfoPowerStateDidChange", "thermalStateDidChangeNotification", "applicationInForeground", "$0.reduceMotion"):
            self.assertIn(trigger, observers)
        self.assertIn("self?.updateSnow()", observers)
        self.assertIn("self.snowVisibilityDisposable?.dispose()", node)
