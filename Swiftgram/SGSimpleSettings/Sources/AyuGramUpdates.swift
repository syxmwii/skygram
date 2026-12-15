import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct AyuGramUpdateInfo: Equatable {
    public let build: Int
    public let version: String
    public let url: String
    /// Direct IPA links by variant ("standard", "custom"), used to install the update.
    public var ipa: [String: String] = [:]
}

/// Release notices for custom NortGram builds.
public final class AyuGramUpdates {
    public static let shared = AyuGramUpdates()
    public static let didChange = Notification.Name("AyuGram.Updates.didChange")
    public static let manifestURL = URL(string: "https://nortgram-badges.skytutorial.workers.dev/v1/updates/custom")!
    public static let channelURL = "https://t.me/NortGram"
    public static let developerId: Int64 = 1272887902
    /// Id of the chat list notice that announces an update.
    public static let noticeId = "nortgram-update-"
    private let lock = NSLock()
    private var available: AyuGramUpdateInfo?
    private let ignoredKey = "nortgram.updates.ignoredBuild"
    private var lastCheck: Date?

    public init() {}

    public var availableUpdate: AyuGramUpdateInfo? {
        lock.lock(); defer { lock.unlock() }
        return available
    }

    public var currentBuild: Int {
        return Int((Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "") ?? 0
    }

    public func isIgnored(_ info: AyuGramUpdateInfo) -> Bool {
        return UserDefaults.standard.integer(forKey: ignoredKey) >= info.build
    }

    public func ignore(_ info: AyuGramUpdateInfo) {
        UserDefaults.standard.set(info.build, forKey: ignoredKey)
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    /// Opens the NortGram channel without fetching an update manifest.
    public static func customPost(completion: @escaping (String) -> Void) {
        DispatchQueue.main.async { completion(Self.channelURL) }
    }

    /// Parses a supplied manifest; only https links are accepted.
    public static func parse(_ data: Data, currentBuild: Int) -> AyuGramUpdateInfo? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let build = (object["build"] as? Int) ?? (object["build"] as? String).flatMap(Int.init),
              build > currentBuild,
              let url = object["url"] as? String, url.hasPrefix("https://") else { return nil }
        let version = (object["version"] as? String) ?? String(build)
        var info = AyuGramUpdateInfo(build: build, version: version, url: url)
        if let ipa = object["ipa"] as? [String: String] {
            info.ipa = ipa.filter { $0.value.hasPrefix("https://") }
        }
        return info
    }

    public static func nortGramUpdate(_ data: Data, currentBuild: Int) -> AyuGramUpdateInfo? {
        guard let info = parse(data, currentBuild: currentBuild), info.url == channelURL else { return nil }
        return AyuGramUpdateInfo(build: info.build, version: info.version, url: channelURL)
    }

    public func checkIfNeeded() {
        lock.lock()
        let now = Date()
        if let lastCheck, now.timeIntervalSince(lastCheck) >= 0, now.timeIntervalSince(lastCheck) < 1800 {
            lock.unlock()
            return
        }
        lastCheck = now
        lock.unlock()
        let build = currentBuild
        let request = URLRequest(url: Self.manifestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10.0)
        URLSession.shared.dataTask(with: request) { data, response, _ in
            guard (response as? HTTPURLResponse)?.statusCode == 200, let data,
                  let info = Self.nortGramUpdate(data, currentBuild: build) else { return }
            DispatchQueue.main.async {
                self.lock.lock()
                let previous = self.available
                self.available = info
                self.lock.unlock()
                if previous != info {
                    NotificationCenter.default.post(name: Self.didChange, object: self)
                }
            }
        }.resume()
    }
}
