import Foundation

/// Validated public MTProxy links from a channel's public web page.
public struct SkygramProxyCandidate: Hashable, Codable {
    public let host: String
    public let port: Int32
    public let secret: String
}

public enum SkygramProxyFeed {
    public static let channelURL = URL(string: "https://t.me/s/proxynet")!
    public static let maximumCandidates = 8

    public static func parse(_ html: String) -> [SkygramProxyCandidate] {
        guard html.utf8.count <= 2_000_000,
              let expression = try? NSRegularExpression(pattern: #"(?:tg://proxy\?|https://t\.me/proxy\?)[^\s\"'<>]+"#, options: [.caseInsensitive]) else { return [] }
        let source = html.replacingOccurrences(of: "&amp;", with: "&")
        let ns = source as NSString
        let matches = expression.matches(in: source, range: NSRange(location: 0, length: ns.length))
        var result: [SkygramProxyCandidate] = []
        var seen = Set<SkygramProxyCandidate>()
        // Channel pages show older messages first; prefer the most recently posted links.
        for match in matches.reversed() {
            guard let url = URLComponents(string: ns.substring(with: match.range)),
                  (url.scheme?.lowercased() == "tg" && url.host?.lowercased() == "proxy") || (url.scheme?.lowercased() == "https" && url.host?.lowercased() == "t.me" && url.path.lowercased() == "/proxy") else { continue }
            let items = url.queryItems ?? []
            func single(_ name: String) -> String? {
                let values = items.filter { $0.name.lowercased() == name }.compactMap { $0.value }
                return values.count == 1 ? values[0] : nil
            }
            guard let rawHost = single("server"), let portString = single("port"), let port = Int32(portString), (1 ... 65535).contains(port),
                  let rawSecret = single("secret") else { continue }
            let host = rawHost.lowercased()
            let secret = rawSecret.lowercased()
            guard host.count <= 253, host.contains("."), !host.hasSuffix(".local"), !host.hasSuffix(".localhost"),
                  host.range(of: #"^[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?$"#, options: .regularExpression) != nil,
                  host.rangeOfCharacter(from: .letters) != nil,
                  secret.count >= 32, secret.count <= 512, secret.count.isMultiple(of: 2),
                  secret.range(of: #"^[0-9a-f]+$"#, options: .regularExpression) != nil else { continue }
            let candidate = SkygramProxyCandidate(host: host, port: port, secret: secret)
            if seen.insert(candidate).inserted {
                result.append(candidate)
                if result.count == maximumCandidates { break }
            }
        }
        return result
    }
}

public enum SkygramAutoProxySettings {
    private static let key = "skygram.autoProxy.enabled"
    private static let proxyUseDisabledKey = "skygram.autoProxy.proxyUseDisabled"
    private static let ownedKey = "skygram.autoProxy.lastOwned.v1"
    public static let didChange = Notification.Name("Skygram.AutoProxy.didChange")
    public static let refreshRequested = Notification.Name("Skygram.AutoProxy.refreshRequested")
    public static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set {
            if newValue { proxyUseDisabled = false }
            UserDefaults.standard.set(newValue, forKey: key)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    public static var savedWebSocketsOnly: Bool {
        get { UserDefaults.standard.bool(forKey: "nortgram.proxy.savedWebSockets") }
        set {
            UserDefaults.standard.set(newValue, forKey: "nortgram.proxy.savedWebSockets")
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    public static var proxyUseDisabled: Bool {
        get { UserDefaults.standard.bool(forKey: proxyUseDisabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: proxyUseDisabledKey) }
    }

    public static var lastOwnedServer: Data? {
        get { UserDefaults.standard.data(forKey: ownedKey) }
        set { UserDefaults.standard.set(newValue, forKey: ownedKey) }
    }

    /// Asks the foreground rotation to re-read the public feed now.
    public static func requestRefresh() {
        NotificationCenter.default.post(name: refreshRequested, object: nil)
    }
}

public enum SkygramAutoProxyPolicy {
    /// A manual proxy, an offline device, or a connection that is still settling must never be replaced.
    public static func maySwitch(enabled: Bool, foreground: Bool, networkAvailable: Bool, manualProxyActive: Bool, managedProxyActive: Bool, managedConnectionHealthy: Bool, graceElapsed: Bool) -> Bool {
        guard enabled, foreground, networkAvailable, !manualProxyActive else { return false }
        return !managedProxyActive || (!managedConnectionHealthy && graceElapsed)
    }
}
