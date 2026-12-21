import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext
import MtProtoKit
import SGSimpleSettings

/// Foreground-only rotation for the public feed. It never replaces an independently selected proxy.
final class SkygramAutoProxyManager {
    private struct Cache: Codable { let date: Date; let candidates: [SkygramProxyCandidate] }
    private let cacheKey = "skygram.autoProxy.cache.v1"
    private let context: AccountContext
    private let settingsDisposable = MetaDisposable()
    private let networkDisposable = MetaDisposable()
    private let foregroundDisposable = MetaDisposable()
    private let probeDisposable = MetaDisposable()
    private let updateDisposable = MetaDisposable()
    private var observer: NSObjectProtocol?
    private var refreshObserver: NSObjectProtocol?
    private var timer: Foundation.Timer?
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()
    private var request: URLSessionDataTask?
    private var requestGeneration = 0
    private var probe: ProxyServersStatuses?
    private var statuses: [ProxyServerSettings: ProxyServerStatus] = [:]
    private var candidates: [ProxyServerSettings] = []
    private var settings: ProxySettings?
    private var connection: ConnectionStatus = .waitingForNetwork
    private var foreground = false
    private static var owned: ProxyServerSettings? {
        return SkygramAutoProxySettings.lastOwnedServer.flatMap { try? JSONDecoder().decode(ProxyServerSettings.self, from: $0) }
    }
    private var pending: ProxyServerSettings?
    private var lastFetch = Date.distantPast
    private var lastProbe = Date.distantPast
    private var lastChange = Date.distantPast
    private var connectionStateSince = Date()
    private var failedServers: [ProxyServerSettings: Date] = [:]

    init(context: AccountContext) {
        self.context = context
        if let data = UserDefaults.standard.data(forKey: cacheKey), let cache = try? JSONDecoder().decode(Cache.self, from: data), Date().timeIntervalSince(cache.date) < 86400 {
            self.candidates = Self.servers(cache.candidates)
        }
        self.observer = NotificationCenter.default.addObserver(forName: SkygramAutoProxySettings.didChange, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.stopWork()
            self.failedServers.removeAll()
            if SkygramAutoProxySettings.enabled { self.lastFetch = .distantPast; self.tick() }
            else { self.stopWork() }
        }
        self.refreshObserver = NotificationCenter.default.addObserver(forName: SkygramAutoProxySettings.refreshRequested, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.lastFetch = .distantPast
            self.tick()
        }
        self.settingsDisposable.set((context.sharedContext.accountManager.sharedData(keys: [SharedDataKeys.proxySettings])
        |> deliverOnMainQueue).start(next: { [weak self] view in
            guard let self else { return }
            self.settings = view.entries[SharedDataKeys.proxySettings]?.get(ProxySettings.self) ?? .defaultSettings
            if SkygramAutoProxySettings.enabled, let settings = self.settings, !settings.enabled,
               SkygramAutoProxySettings.proxyUseDisabled || (settings.activeServer != nil && settings.activeServer == Self.owned) {
                SkygramAutoProxySettings.enabled = false
                return
            }
            self.tick()
        }))
        self.networkDisposable.set((context.account.network.connectionStatus |> deliverOnMainQueue).start(next: { [weak self] status in
            if let self, self.connection != status {
                if case .waitingForNetwork = self.connection { self.lastFetch = .distantPast }
                self.connectionStateSince = Date()
            }
            self?.connection = status
            self?.tick()
        }))
        self.foregroundDisposable.set((context.sharedContext.applicationBindings.applicationInForeground |> deliverOnMainQueue).start(next: { [weak self] active in
            self?.foreground = active
            if active { self?.tick() } else { self?.stopWork() }
        }))
        self.timer = Foundation.Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true, block: { [weak self] _ in self?.tick() })
    }

    deinit {
        self.timer?.invalidate()
        if let observer = self.observer { NotificationCenter.default.removeObserver(observer) }
        if let refreshObserver = self.refreshObserver { NotificationCenter.default.removeObserver(refreshObserver) }
        self.stopWork()
        self.session.invalidateAndCancel()
        self.settingsDisposable.dispose()
        self.networkDisposable.dispose()
        self.foregroundDisposable.dispose()
        self.updateDisposable.dispose()
    }

    private static func servers(_ candidates: [SkygramProxyCandidate]) -> [ProxyServerSettings] {
        return candidates.prefix(SkygramProxyFeed.maximumCandidates).compactMap { candidate in
            guard let secret = MTProxySecret.parse(candidate.secret) else { return nil }
            return ProxyServerSettings(host: candidate.host, port: candidate.port, connection: .mtp(secret: secret.serialize()))
        }
    }

    private func stopWork() {
        self.requestGeneration += 1
        self.request?.cancel()
        self.request = nil
        self.probeDisposable.set(nil)
        self.probe = nil
        self.statuses = [:]
    }

    private func tick() {
        guard foreground, SkygramAutoProxySettings.enabled else { return }
        if SkygramAutoProxySettings.savedWebSocketsOnly {
            self.evaluate()
            return
        }
        if Date().timeIntervalSince(lastFetch) >= 900 { fetch() }
        if !candidates.isEmpty && (probe == nil || Date().timeIntervalSince(lastProbe) >= 120) { startProbe() }
        evaluate()
    }

    private func fetch() {
        guard request == nil else { return }
        lastFetch = Date()
        var request = URLRequest(url: SkygramProxyFeed.channelURL)
        request.timeoutInterval = 15.0
        request.cachePolicy = .reloadIgnoringLocalCacheData
        self.requestGeneration += 1
        let generation = self.requestGeneration
        self.request = self.session.dataTask(with: request) { [weak self] data, response, _ in
            DispatchQueue.main.async {
                guard let self, self.requestGeneration == generation else { return }
                self.request = nil
                guard self.foreground, SkygramAutoProxySettings.enabled,
                      let response = response as? HTTPURLResponse, (200 ... 299).contains(response.statusCode),
                      let data, data.count <= 2_000_000, let html = String(data: data, encoding: .utf8) else {
                    // Retry a failed source after two minutes; a successful fetch is kept for fifteen.
                    self.lastFetch = Date().addingTimeInterval(-780)
                    return
                }
                let parsed = SkygramProxyFeed.parse(html)
                let servers = Self.servers(parsed)
                guard !servers.isEmpty else { self.lastFetch = Date().addingTimeInterval(-780); return }
                if let encoded = try? JSONEncoder().encode(Cache(date: Date(), candidates: parsed)) { UserDefaults.standard.set(encoded, forKey: self.cacheKey) }
                if servers != self.candidates { self.candidates = servers; self.startProbe() }
            }
        }
        self.request?.resume()
    }

    private func startProbe() {
        guard foreground, SkygramAutoProxySettings.enabled, !candidates.isEmpty else { return }
        lastProbe = Date()
        statuses = [:]
        probeDisposable.set(nil)
        let probe = ProxyServersStatuses(network: context.account.network, servers: .single(candidates))
        self.probe = probe
        probeDisposable.set((probe.statuses() |> deliverOnMainQueue).start(next: { [weak self] statuses in
            self?.statuses = statuses
            self?.evaluate()
        }))
    }

    private func evaluate() {
        guard foreground, SkygramAutoProxySettings.enabled, !SkygramAutoProxySettings.proxyUseDisabled, let settings, pending == nil else { return }
        let owned = Self.owned
        let manualProxySelected = settings.activeServer != nil && settings.activeServer != owned
        let managedProxyActive = settings.enabled && settings.activeServer != nil && settings.activeServer == owned
        let networkAvailable: Bool
        let connecting: Bool
        switch connection {
        case .waitingForNetwork: networkAvailable = false; connecting = false
        case .connecting: networkAvailable = true; connecting = true
        case .updating, .online: networkAvailable = true; connecting = false
        }
        let healthy = networkAvailable && !connecting
        if healthy {
            self.failedServers.removeAll()
        }
        // A managed proxy that has been stuck in "connecting" for a while is treated as failed:
        // the next probe candidate takes its place instead of waiting for a manual tap.
        let stuckConnecting = managedProxyActive && connecting && Date().timeIntervalSince(connectionStateSince) >= 8.0
        if !stuckConnecting {
            let graceElapsed = Date().timeIntervalSince(lastChange) >= 15
            guard SkygramAutoProxyPolicy.maySwitch(enabled: SkygramAutoProxySettings.enabled, foreground: foreground, networkAvailable: networkAvailable, manualProxyActive: manualProxySelected, managedProxyActive: managedProxyActive, managedConnectionHealthy: healthy, graceElapsed: graceElapsed) else { return }
        }
        if stuckConnecting, let activeServer = settings.activeServer {
            self.failedServers[activeServer] = Date()
        }
        let socketsOnly = SkygramAutoProxySettings.savedWebSocketsOnly
        let pool = socketsOnly ? settings.servers.filter { $0.webProxyAddress?.hasPrefix("wss://") == true } : candidates
        guard let next = pool.first(where: { candidate in
            if candidate == settings.activeServer { return false }
            if let failedAt = self.failedServers[candidate], Date().timeIntervalSince(failedAt) < 180.0 { return false }
            // Telegram does not ping WEB relays. The connection watchdog above
            // rotates only the explicitly saved endpoints on handshake failure.
            if socketsOnly { return true }
            if case .available = statuses[candidate] { return true }
            return false
        }), let encoded = try? JSONEncoder().encode(next) else { return }
        let expectedEnabled = settings.enabled
        let expectedServer = settings.activeServer
        pending = next
        lastChange = Date()
        updateDisposable.set((updateProxySettingsInteractively(accountManager: context.sharedContext.accountManager, { current in
            guard SkygramAutoProxySettings.enabled, !SkygramAutoProxySettings.proxyUseDisabled,
                  socketsOnly == SkygramAutoProxySettings.savedWebSocketsOnly,
                  !socketsOnly || current.servers.contains(next),
                  current.enabled == expectedEnabled, current.activeServer == expectedServer,
                  current.activeServer == nil || current.activeServer == Self.owned else { return current }
            var updated = current
            if !updated.servers.contains(next) { updated.servers.append(next) }
            updated.activeServer = next
            updated.enabled = true
            SkygramAutoProxySettings.lastOwnedServer = encoded
            return updated
        }) |> deliverOnMainQueue).start(next: { [weak self] _ in
            self?.pending = nil
        }))
    }
}
