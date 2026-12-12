"""Keep V.Music on Telegram's own media panel instead of a separate mini player."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
SOURCES = ROOT / 'submodules/TelegramUI/Sources'
COMPONENT = ROOT / 'submodules/TelegramUI/Components/MediaPlaybackHeaderPanelComponent/Sources'


class NativeMusicPanelTests(unittest.TestCase):
    def read(self, path):
        return path.read_text(encoding='utf-8')

    def test_custom_mini_player_is_gone(self):
        self.assertFalse((SOURCES / 'SkygramMusicMiniPlayer.swift').exists())
        self.assertNotIn('SkygramMusicMiniPlayer', self.read(SOURCES / 'TelegramRootController.swift'))
        self.assertNotIn('miniPlayer', self.read(SOURCES / 'SkygramMusicController.swift'))

    def test_stream_uses_the_shared_panel(self):
        source = self.read(SOURCES / 'SkygramMusicPanelSource.swift')
        self.assertIn('StreamPanelLocation', source)
        self.assertIn('GlobalControlPanelsContext.setStream', source)
        self.assertIn('stream.bind(panel:', self.read(COMPONENT / 'MediaPlaybackHeaderPanelComponent.swift'))

    def test_panel_clears_when_playback_stops(self):
        source = self.read(SOURCES / 'SkygramVMusicService.swift')
        close = source.index('func closePanel()')
        body = source[close:close + 400]
        self.assertIn('index = nil', body)
        self.assertIn('player.replaceCurrentItem(with: nil)', body)


if __name__ == '__main__':
    unittest.main()
