import Foundation
import UIKit
import AVFoundation
import Display
import AccountContext
import SwiftSignalKit
import UniversalMediaPlayer
import MusicAlbumArtResources
import GlobalControlPanelsContext
import MediaPlaybackHeaderPanelComponent

private struct StreamItem: SharedMediaPlaylistItem, SharedMediaPlaylistItemId {
    let track: SkygramVMusicTrack
    var stableId: AnyHashable { "vmusic:" + track.key }
    var id: SharedMediaPlaylistItemId { self }
    var playbackData: SharedMediaPlaybackData? { nil }
    var displayData: SharedMediaPlaybackDisplayData? {
        // Telegram resolves the cover by title and performer; a miss falls back to its placeholder.
        let albumArt = SharedMediaPlaybackAlbumArt(
            thumbnailResource: ExternalMusicAlbumArtResource(file: nil, title: track.title, performer: track.artist, isThumbnail: true),
            fullSizeResource: ExternalMusicAlbumArtResource(file: nil, title: track.title, performer: track.artist, isThumbnail: false)
        )
        return .music(title: track.title, performer: track.artist, albumArt: albumArt, long: false, caption: nil)
    }

    func isEqual(to other: SharedMediaPlaylistItemId) -> Bool {
        (other as? StreamItem)?.stableId == stableId
    }
}

/// Supply Telegram's own accessory panel with stream metadata and transport controls.
/// The playlist location is retained by the global panel, so the service must be weak.
final class SkygramMusicPanelSource: StreamPanelLocation {
    private weak var service: SkygramVMusicService?
    private let status = ValuePromise<MediaPlayerStatus>()
    private var version = 0
    private(set) weak var playback: GlobalControlPanelsContext.MediaPlayback?

    init(service: SkygramVMusicService) {
        self.service = service
    }

    func isEqual(to other: SharedMediaPlaylistLocation) -> Bool {
        (other as? SkygramMusicPanelSource) === self
    }

    func update(context: AccountContext, visible: Bool) {
        guard let service, let track = service.current, let index = service.index, visible else {
            if playback != nil {
                playback = nil
                GlobalControlPanelsContext.setStream(nil, accountId: context.account.id.int64)
            }
            return
        }
        let position = service.player.currentTime().seconds
        let duration = service.player.currentItem?.duration.seconds ?? 0
        let playing = service.isPlaying
        status.set(MediaPlayerStatus(generationTimestamp: CACurrentMediaTime(),
            duration: duration.isFinite && duration > 0 ? duration : max(0, track.length),
            dimensions: .zero, timestamp: position.isFinite ? position : 0, baseRate: 1,
            seekId: service.panelSeekId, status: service.isLoading || service.player.timeControlStatus == .waitingToPlayAtSpecifiedRate
                ? .buffering(initial: true, whilePlaying: true, progress: 0, display: true)
                : (playing ? .playing : .paused), soundEnabled: true))
        let item = StreamItem(track: track)
        let previous = service.queue[..<index].last(where: { $0.streamId != nil }).map(StreamItem.init)
        let next = service.queue.dropFirst(index + 1).first(where: { $0.streamId != nil }).map(StreamItem.init)
        if let playback, arePlaylistItemsEqual(playback.item, item),
           arePlaylistItemsEqual(playback.previousItem, previous), arePlaylistItemsEqual(playback.nextItem, next) {
            return
        }
        // Telegram assigns nonnegative versions to its own playlist updates.
        version -= 1
        let updated = GlobalControlPanelsContext.MediaPlayback(version: version, item: item,
            previousItem: previous, nextItem: next, playbackOrder: .regular, kind: .music,
            playlistLocation: self, account: context.account)
        playback = updated
        GlobalControlPanelsContext.setStream(updated, accountId: context.account.id.int64)
    }

    var streamStatus: Signal<MediaPlayerStatus, NoError> { status.get() }

    func seekStream(_ seconds: Double) {
        guard seconds.isFinite, seconds >= 0 else { return }
        service?.seek(seconds)
    }

    func loadStreamCover(_ completion: @escaping (UIImage) -> Void) -> Disposable? {
        guard let track = service?.current, let url = track.skygramCoverURL else { return nil }
        let task = URLSession.shared.dataTask(with: url) { data, response, _ in
            guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode),
                  let data, data.count <= 2 * 1024 * 1024, let image = UIImage(data: data) else { return }
            DispatchQueue.main.async { completion(image) }
        }
        task.resume()
        return ActionDisposable { task.cancel() }
    }

    func bind(panel: MediaNavigationAccessoryPanel, controller: @escaping () -> ViewController?) {
        panel.containerNode.headerNode.playbackStatus = status.get() |> deliverOnMainQueue
        panel.togglePlayPause = { [weak service] in service?.toggle() }
        panel.playPrevious = { [weak service] in service?.previous() }
        panel.playNext = { [weak service] in service?.next() }
        panel.close = { [weak service] in service?.closePanel() }
        panel.tapAction = { [weak service] in
            guard let service, service.current != nil, let host = controller() else { return }
            let player = AyuMusicPlayerController.vmusic(context: service.context, service: service, parentNavigationController: host.navigationController as? NavigationController)
            player.navigationPresentation = .flatModal
            host.push(player)
        }
    }
}
