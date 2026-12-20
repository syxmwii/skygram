import Foundation
import Security

public enum NortGramProfileService {
    public static let base = "https://vmusic.space:8444"

    // Separate opt-in credentials. No Telegram, AyuGram or administrator
    // credentials are ever passed to the cosmetics service.
    private static func query(_ id: Int64) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "NortGram.Cosmetics.v1",
         kSecAttrAccount as String: String(id)]
    }

    private static func code(_ id: Int64) -> String? {
        var q = query(id)
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let bytes = item as? Data else { return nil }
        return String(data: bytes, encoding: .utf8)
    }

    public static func forget(_ id: Int64) {
        SecItemDelete(query(id) as CFDictionary)
    }

    public static func connect(_ id: Int64, code: String, completion: @escaping (Bool) -> Void) {
        guard id > 0, code.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil,
              var request = request(id, path: "/profile/verify/status", method: "GET") else {
            completion(false)
            return
        }
        request.setValue("Bearer " + code, forHTTPHeaderField: "Authorization")
        session.dataTask(with: request) { data, response, _ in
            var saved = false
            if (response as? HTTPURLResponse)?.statusCode == 200,
               let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               json["verified"] as? Bool == true {
                let key = query(id)
                let attributes: [String: Any] = [kSecValueData as String: Data(code.utf8), kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
                let status = SecItemUpdate(key as CFDictionary, attributes as CFDictionary)
                saved = status == errSecSuccess || (status == errSecItemNotFound && SecItemAdd(key.merging(attributes) { _, rhs in rhs } as CFDictionary, nil) == errSecSuccess)
            }
            let result = saved
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    public static let session = URLSession(configuration: .ephemeral, delegate: RedirectGuard(), delegateQueue: nil)

    public static func request(_ id: Int64, path: String, method: String) -> URLRequest? {
        guard id > 0, path.hasPrefix("/"), let url = URL(string: base + path), url.host == "vmusic.space", url.port == 8444 else { return nil }
        var result = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        result.httpMethod = method
        result.setValue(String(id), forHTTPHeaderField: "X-NortGram-Account")
        if let token = code(id) { result.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        result.setValue("application/json", forHTTPHeaderField: "Accept")
        return result
    }

    // Serialize heartbeats per account. A rapid opt-out must win over the
    // preceding PUT even when the network completes that PUT late.
    private static var inFlight = Set<Int64>()
    private static var requested: [Int64: Bool] = [:]
    private static let membershipPrefix = "ng.member.device."

    public static func membership(_ id: Int64, enabled: Bool, force: Bool = false) {
        guard id > 0 else { return }
        if !Thread.isMainThread {
            DispatchQueue.main.async { membership(id, enabled: enabled, force: force) }
            return
        }
        let defaults = UserDefaults.standard
        if !enabled {
            guard defaults.bool(forKey: "ng.member.hasRegistrations") || defaults.string(forKey: membershipPrefix + String(id)) != nil else { return }
            // The switch is shared by all accounts on this installation.
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(membershipPrefix) {
                guard let enrolled = Int64(key.dropFirst(membershipPrefix.count)), enrolled > 0 else { continue }
                sendMembership(enrolled, enabled: false, force: true)
            }
        } else {
            sendMembership(id, enabled: true, force: force)
        }
    }

    private static func sendMembership(_ id: Int64, enabled: Bool, force: Bool) {
        guard let url = URL(string: base + "/member") else { return }
        let key = membershipPrefix + String(id)
        let defaults = UserDefaults.standard
        let now = Date().timeIntervalSince1970
        if inFlight.contains(id) {
            requested[id] = enabled
            return
        }
        if enabled && !force && (0..<86400).contains(now - defaults.double(forKey: key + ".sent")) { return }
        let device: String
        if let saved = defaults.string(forKey: key) {
            device = saved
        } else {
            guard enabled else { return }
            device = (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()
            defaults.set(device, forKey: key)
        }
        defaults.set(true, forKey: "ng.member.hasRegistrations")
        inFlight.insert(id)
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = enabled ? "PUT" : "DELETE"
        request.setValue(String(id), forHTTPHeaderField: "X-NortGram-Account")
        request.setValue(device, forHTTPHeaderField: "X-NortGram-Device")
        session.dataTask(with: request) { _, response, _ in
            DispatchQueue.main.async {
                inFlight.remove(id)
                let defaults = UserDefaults.standard
                if (response as? HTTPURLResponse)?.statusCode == 200 {
                    if enabled {
                        defaults.set(now, forKey: key + ".sent")
                    } else {
                        defaults.removeObject(forKey: key)
                        defaults.removeObject(forKey: key + ".sent")
                        if !defaults.dictionaryRepresentation().keys.contains(where: { $0.hasPrefix(membershipPrefix) }) {
                            defaults.removeObject(forKey: "ng.member.hasRegistrations")
                        }
                    }
                    NortGramBadges.invalidate(id)
                }
                if let next = requested.removeValue(forKey: id), next != enabled {
                    sendMembership(id, enabled: next, force: true)
                }
            }
        }.resume()
    }
}
