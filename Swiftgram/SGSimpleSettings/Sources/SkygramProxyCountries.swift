import Foundation

/// Country of a proxy host. Looked up once per host and cached for later launches.
public enum SkygramProxyCountries {
    private static let key = "skygram.proxy.countries.v1"
    private static let lock = NSLock()
    private static var resolved: [String: String] = [:]
    private static var requested: Set<String> = []

    public static func cached(host: String) -> String? {
        lock.lock()
        if let value = resolved[host.lowercased()] {
            lock.unlock()
            return value
        }
        lock.unlock()
        if let data = UserDefaults.standard.data(forKey: key), let stored = try? JSONDecoder().decode([String: String].self, from: data) {
            lock.lock()
            for (storedHost, country) in stored where resolved[storedHost] == nil {
                resolved[storedHost] = country
            }
            let value = resolved[host.lowercased()]
            lock.unlock()
            return value
        }
        return nil
    }

    /// Fires background lookups; call it freely, hosts already queued are skipped.
    public static func resolve(hosts: [String]) {
        for host in hosts {
            let normalized = host.lowercased()
            guard !normalized.isEmpty else {
                continue
            }
            lock.lock()
            let skip = resolved[normalized] != nil || requested.contains(normalized)
            if !skip {
                requested.insert(normalized)
            }
            lock.unlock()
            if skip {
                continue
            }
            if cached(host: normalized) != nil {
                continue
            }
            guard let url = URL(string: "https://ipwho.is/" + (normalized.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? normalized)) else {
                continue
            }
            URLSession.shared.dataTask(with: url) { data, _, _ in
                defer {
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(name: didChange, object: nil)
                    }
                }
                guard let data, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], (object["success"] as? Bool) == true, let country = object["country"] as? String, !country.isEmpty else {
                    return
                }
                lock.lock()
                resolved[normalized] = country
                let snapshot = resolved
                lock.unlock()
                if let encoded = try? JSONEncoder().encode(snapshot) {
                    UserDefaults.standard.set(encoded, forKey: key)
                }
            }.resume()
        }
    }

    public static let didChange = Notification.Name("Skygram.ProxyCountries.didChange")
}
