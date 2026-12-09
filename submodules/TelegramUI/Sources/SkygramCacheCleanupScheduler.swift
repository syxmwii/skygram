import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext
import SGSimpleSettings

/// Runs the background media cache sweep described by `SkygramCacheCleanupSettings` once the app is in the foreground.
final class SkygramCacheCleanupScheduler {
    private let context: AccountContext
    private let cleanupDisposable = MetaDisposable()
    private let foregroundDisposable = MetaDisposable()
    private var observer: NSObjectProtocol?
    private var running = false

    init(context: AccountContext) {
        self.context = context
        self.foregroundDisposable.set((context.sharedContext.applicationBindings.applicationInForeground
        |> deliverOnMainQueue).start(next: { [weak self] active in
            guard active else {
                return
            }
            self?.runIfNeeded()
        }))
        self.observer = NotificationCenter.default.addObserver(forName: SkygramCacheCleanupSettings.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.runIfNeeded()
        }
    }

    deinit {
        self.cleanupDisposable.dispose()
        self.foregroundDisposable.dispose()
        if let observer = self.observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private static func storageCategory(_ category: SkygramCacheCleanupCategory) -> StorageUsageStats.CategoryKey {
        switch category {
        case .photos:
            return .photos
        case .videos:
            return .videos
        case .files:
            return .files
        case .music:
            return .music
        case .stickers:
            return .stickers
        case .avatars:
            return .avatars
        case .stories:
            return .stories
        case .misc:
            return .misc
        }
    }

    private func runIfNeeded() {
        guard !self.running, SkygramCacheCleanupSettings.shouldRun() else {
            return
        }
        let categories = SkygramCacheCleanupSettings.categories.map(Self.storageCategory)
        guard !categories.isEmpty else {
            return
        }
        self.running = true
        self.cleanupDisposable.set((self.context.engine.resources.clearStorage(peerId: nil, categories: categories, includeMessages: [], excludeMessages: [])
        |> deliverOnMainQueue).start(completed: { [weak self] in
            SkygramCacheCleanupSettings.markRun()
            self?.running = false
        }))
    }
}
