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

    def test_island_observes_and_controls_the_active_source(self):
        component = self.read(COMPONENT / 'MediaPlaybackHeaderPanelComponent.swift')
        self.assertNotIn('stream == nil, AyuGramSettings.shared.extra.musicIsland', component)
        for token in ('stream.seekStream(seconds)', 'stream.streamStatus', 'stream.loadStreamCover',
                      'previousStream !== stream', 'self.panel?.close?()'):
            self.assertIn(token, component)
        source = self.read(SOURCES / 'SkygramMusicPanelSource.swift')
        self.assertIn('service?.seek(seconds)', source)
        self.assertIn('track.skygramCoverURL', source)

    def test_music_uses_telegram_controls(self):
        music = self.read(SOURCES / 'SkygramMusicController.swift')
        settings = self.read(SOURCES / 'SkygramMusicSettings.swift')
        for component in ('SearchBarNode(', 'SkygramSectionTabs(', 'fieldStyle: skygramMusicGlass ? .glass : .modern', 'makeContextController(',
                          'ActionSheetController(', 'UndoOverlayController(', 'promptController('):
            self.assertIn(component, music)
        for legacy in ('SegmentedControlNode(', 'UIAlertController(', 'UISearchBar(', 'UISegmentedControl(', 'presentNative('):
            self.assertNotIn(legacy, music + settings)
        self.assertIn('ItemListSwitchItem(', settings)
        self.assertIn('password ? .password', settings)
        self.assertIn('form.service.rememberQueue = enabled', settings)
        self.assertIn('form.service.continueQueue = enabled', settings)
        self.assertIn('if let snapshot = service.savedQueue', settings)
        self.assertIn('self.service.restoreQueue()', music)
        self.assertIn('service.clearHistoryWithUndo()', music)
        self.assertIn('guard case .undo = action', music)
        self.assertIn('if service.hasSession { openSettings() } else { showLogin() }', music)

    def test_music_library_and_navigation(self):
        music = self.read(SOURCES / 'SkygramMusicController.swift')
        for component in ('ListViewImpl()', 'MusicTrackItem: ListViewItem', 'MusicTrackNode: ListViewItemNode',
                          'ItemListDisclosureItem(', 'ItemListSectionHeaderItem(', 'override func longTapped()',
                          'screen.collection = list', 'screen.selectedPlaylistId = id', 'push(screen)',
                          'override func visibleForSelection', 'row.hitsFavorite('):
            self.assertIn(component, music)
        for legacy in ('UITableView', 'collectionPages', 'trackLongPressed', 'SkygramMusicWaveCell'):
            self.assertNotIn(legacy, music)

    def test_track_controls_and_empty_states_use_telegram_components(self):
        music = self.read(SOURCES / 'SkygramMusicController.swift')
        row = music.split('private final class SkygramMusicTrackView:', 1)[1].split('private func musicReusablePrefix', 1)[0]
        for component in ('ListActionItemComponent(', 'MultilineTextComponent(', 'PlainButtonComponent(',
                          'AccessibilityAreaNode()', 'action: favoriteAction', 'content.findTaggedView(tag: favoriteTag)'):
            self.assertIn(component, row)
        for legacy in ('UILabel(', 'UIImageView(', 'UIButton(', 'HighlightableButton('):
            self.assertNotIn(legacy, row)
        self.assertIn('EmptyStateIndicatorComponent(', music)
        self.assertIn('CounterControllerTitleView(theme:', music)
        self.assertNotIn('accountPill', music)
        self.assertNotIn('UILabel(', music)
        self.assertNotIn('SkygramMusicEmptyView', music)
        self.assertIn('self.updateQuery(self.searchBar.text)', music)
        self.assertIn('self.changeSearchSource()', music)
        build = self.read(SOURCES.parent / 'BUILD')
        for component in ('ListActionItemComponent', 'EmptyStateIndicatorComponent'):
            self.assertIn('//submodules/TelegramUI/Components/' + component, build)

    def test_search_and_local_chats_use_item_lists(self):
        settings = self.read(ROOT / 'Swiftgram/SGSettingsUI/Sources/AyuGramSettingsScreen.swift')
        search = settings.split('private func skygramSearchSettings(', 1)[1].split('private func ayuGramSettingsScreen(', 1)[0]
        self.assertIn('skygramSearchList(', search)
        self.assertNotIn('promptController(', search)
        self.assertNotIn('ActionSheetButtonItem(', search)
        shared = self.read(ROOT / 'submodules/PresentationDataUtils/Sources/SkygramSearchList.swift')
        self.assertIn('query.get()', shared)
        self.assertIn('iconPeer: row.peer', shared)
        menus = self.read(ROOT / 'submodules/ChatListUI/Sources/ChatContextMenus.swift')
        self.assertIn('visibilityChanges: [AyuGramHiddenChats.didChangeNotification, SkygramChatLock.didChange, SkygramLocalFolders.didChange]', menus)
        self.assertIn('protectedFolder ? [] : SkygramLocalFolders.protectedPeers(account: account)', menus)
        self.assertIn('let locked = SkygramChatLock.lockedPeers(account: account)', menus)
        self.assertIn('guard let navigation, visibilityFilter()(id.toInt64())', menus)
        self.assertIn('protectedFolder: folder.isProtected', menus)

    def test_panel_clears_when_playback_stops(self):
        source = self.read(SOURCES / 'SkygramVMusicService.swift')
        close = source.index('func closePanel()')
        body = source[close:source.index('\n    }', close)]
        self.assertIn('cancelContinuation()', body)
        self.assertIn('saveQueuePosition()', body)
        self.assertIn('index = nil', body)
        self.assertIn('player.replaceCurrentItem(with: nil)', body)


if __name__ == '__main__':
    unittest.main()
