import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import ayugram_style_checks as checks

ROOT = Path(__file__).resolve().parents[2]
FILES = [checks.SPEC_FILE, checks.THEME_FILE, checks.STYLE_FILE, checks.CONTROLLER_FILE]
FILES += [checks.PRESENTATION / name for name in checks.STYLES.values()]


class StyleChecksTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.source = Path(directory.name)
        for relative in FILES:
            target = self.source / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / relative, target)

    def edit(self, relative, old, new):
        target = self.source / relative
        text = target.read_text(encoding='utf-8')
        self.assertIn(old, text, 'The fixture no longer contains ' + old)
        target.write_text(text.replace(old, new, 1), encoding='utf-8')

    def test_real_tree_passes(self):
        self.assertIsNone(checks.check_style_specs(ROOT))

    def test_copy_passes(self):
        self.assertIsNone(checks.check_style_specs(self.source))

    def test_missing_token_fails(self):
        self.edit(checks.PRESENTATION / 'SkygramStyleIMessage.swift', '            incomingFill: ', '            incoming: ')
        with self.assertRaisesRegex(AssertionError, 'leaves incomingFill without a token'):
            checks.check_style_specs(self.source)

    def test_low_contrast_fails(self):
        self.edit(checks.PRESENTATION / 'SkygramStyleNothing.swift', 'foreground: UIColor(rgb: dark ? 0xf5f5f5 : 0x111111)', 'foreground: UIColor(rgb: dark ? 0xf5f5f5 : 0xededed)')
        with self.assertRaisesRegex(AssertionError, 'foreground/background is .* in the light theme'):
            checks.check_style_specs(self.source)

    def test_dynamic_tokens_are_skipped_but_capped(self):
        imessage = checks.PRESENTATION / 'SkygramStyleIMessage.swift'
        self.edit(imessage, 'incomingFill: dark ? UIColor(rgb: 0x2c2c2e) : UIColor(rgb: 0xe9e9eb),', 'incomingFill: themeColor(dark: dark),')
        self.edit(imessage, 'raised: dark ? UIColor(rgb: 0x2c2c2e) : UIColor(rgb: 0xffffff),', 'raised: darkened(dark: dark),')
        self.assertIsNone(checks.check_palettes(self.source))
        self.edit(imessage, 'outgoingFill: outgoingFill,', 'outgoingFill: darkened(dark: dark),')
        with self.assertRaisesRegex(AssertionError, 'computes .*raised, outgoingFill, outgoingText, incomingFill'):
            checks.check_palettes(self.source)

    def test_style_reading_the_launch_snapshot_fails(self):
        self.edit(checks.PRESENTATION / 'SkygramStyleNothing.swift', 'static func make(dark: Bool, accent: Int)', 'static func make(dark: Bool = SkygramVisualStyle.atLaunch == .nothing, accent: Int)')
        with self.assertRaisesRegex(AssertionError, 'reads the selected style'):
            checks.check_style_specs(self.source)

    def test_uncovered_style_case_fails(self):
        self.edit(checks.STYLE_FILE, 'case skygram, material, nothing, classic, iMessage', 'case skygram, material, nothing, classic, iMessage, glass')
        with self.assertRaisesRegex(AssertionError, 'does not cover glass'):
            checks.check_style_specs(self.source)

    def test_tail_less_imessage_fails(self):
        self.edit(checks.PRESENTATION / 'SkygramStyleIMessage.swift', 'bubbleTails: true', 'bubbleTails: false')
        with self.assertRaisesRegex(AssertionError, 'iMessage bubbles keep their tails'):
            checks.check_style_specs(self.source)

    def test_preview_literals_fail(self):
        self.edit(checks.CONTROLLER_FILE, 'let spec = SkygramStyleSpecs.spec(', 'let isMaterial = style == .material\n        let spec = SkygramStyleSpecs.spec(')
        self.edit(checks.CONTROLLER_FILE, 'let background = isCustom ?', 'let background = isMaterial ? UIColor.white : isCustom ?')
        with self.assertRaisesRegex(AssertionError, 'isMaterial'):
            checks.check_style_specs(self.source)

    def test_theme_without_spec_fails(self):
        target = self.source / checks.THEME_FILE
        target.write_text(target.read_text(encoding='utf-8').replace('SkygramStyleSpecs.current(dark:', 'SkygramStyleSpecs.current(isDark:'), encoding='utf-8')
        with self.assertRaisesRegex(AssertionError, 'selected style'):
            checks.check_style_specs(self.source)


if __name__ == '__main__':
    unittest.main()
