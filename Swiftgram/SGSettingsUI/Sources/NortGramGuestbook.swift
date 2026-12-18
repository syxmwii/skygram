import Foundation
import Security
import AccountContext
import SGSimpleSettings
import TelegramCore

public struct NortGramGuestbookPage: Decodable {
    public struct Entry: Decodable {
        public let id: String
        public let created: Double
        public let text: String
        public let author: String?
        public let guest: String?
        public let mine: Bool
    }
    public let enabled: Bool
    public let entries: [Entry]
    public let cursor: String?
}

/// The admin key is never used for profile or guest requests. Each anonymous
/// author has a random local secret, separate for every account and book.
public final class NortGramGuestbook {
    public enum Action {
        case load(String?)
        case publish(String, signed: Bool)
        case setEnabled(Bool, code: String?)
        case delete(String, code: String?)
    }

    private let context: AccountContext
    private let owner: String
    private let account: String
    private let profileStore: NortGramAdminKey
    private let guestStore: NortGramAdminKey
    private var invalidCode: String?
    private let session = URLSession(configuration: .ephemeral, delegate: NortGramNoRedirect(), delegateQueue: nil)

    public init(context: AccountContext, peerId: EnginePeer.Id) {
        self.context = context
        let owner = String(peerId.id._internalGetInt64Value())
        self.owner = owner
        self.account = String(context.account.peerId.id._internalGetInt64Value())
        let prefix = "book.\(context.account.id.int64).\(context.account.peerId.toInt64())"
        self.profileStore = NortGramAdminKey(account: prefix + ".profile")
        self.guestStore = NortGramAdminKey(account: prefix + ".guest." + owner)
    }

    deinit { self.session.invalidateAndCancel() }

    public var hasProfile: Bool { self.code != nil }
    private var code: String? {
        let saved = self.profileStore.read() ?? nortGramMarketAuthorization(self.context)
        guard let saved, saved != self.invalidCode, saved.utf8.count == 64, saved.allSatisfy({ $0.isHexDigit }) else { return nil }
        return saved
    }

    public var discovery: Bool {
        get { UserDefaults.standard.bool(forKey: "nortgram.guestbooks.show." + self.account) }
        set { UserDefaults.standard.set(newValue, forKey: "nortgram.guestbooks.show." + self.account) }
    }

    public func perform(_ action: Action, completion: @escaping (Int, NortGramGuestbookPage?) -> Void) {
        guard !self.context.account.testingEnvironment,
              var components = URLComponents(string: NortGramBadges.base + "guestbooks/" + self.owner) else {
            completion(403, nil)
            return
        }
        var method = "GET"
        var body: [String: Any]?
        var candidate: String?
        let savedCode = self.code
        var guest = self.guestStore.read()
        switch action {
        case let .load(cursor):
            if let cursor, !cursor.isEmpty { components.queryItems = [URLQueryItem(name: "cursor", value: cursor)] }
        case let .setEnabled(value, code):
            guard self.account == self.owner else { completion(403, nil); return }
            method = "PUT"
            candidate = code
            body = ["enabled": value]
        case let .publish(text, signed):
            // Never change attribution between the disclosure and submission.
            guard signed == (savedCode != nil) else { completion(403, nil); return }
            method = "POST"
            body = ["text": text]
            if !signed, guest == nil {
                var bytes = [UInt8](repeating: 0, count: 32)
                guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { completion(-1, nil); return }
                let value = bytes.map { String(format: "%02x", $0) }.joined()
                guard self.guestStore.write(value) else { completion(-1, nil); return }
                guest = value
            }
        case let .delete(id, code):
            candidate = code
            guard id.range(of: #"^[0-9]{13}-[0-9a-f]{32}$"#, options: .regularExpression) != nil else { completion(400, nil); return }
            method = "DELETE"
            components.path += "/" + id
        }
        guard let url = components.url else { completion(400, nil); return }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.httpMethod = method
        if let body {
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let credential = candidate ?? savedCode
        if let profile = credential {
            guard profile.utf8.count == 64, profile.allSatisfy({ $0.isHexDigit }) else { completion(403, nil); return }
            request.setValue("Bearer " + profile, forHTTPHeaderField: "Authorization")
            request.setValue(self.account, forHTTPHeaderField: "X-NortGram-Account")
        }
        if let guest { request.setValue(guest, forHTTPHeaderField: "X-NortGram-Guest") }
        let submittedCode = candidate
        self.session.dataTask(with: request) { [weak self] data, response, error in
            let result = data.flatMap { try? JSONDecoder().decode(NortGramGuestbookPage.self, from: $0) }
            let status = error == nil && response?.url == url ? (response as? HTTPURLResponse)?.statusCode ?? 0 : 0
            let reason = status == 403 ? data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] }?["error"] : nil
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if reason == "unverified", submittedCode == nil, let credential {
                    self.invalidCode = credential
                    // Retry reads only. A failed signed post must never be
                    // silently republished anonymously, or vice versa.
                    if case .load = action {
                        self.perform(action, completion: completion)
                        return
                    }
                }
                guard status == 200, let result else {
                    completion(status == 200 ? 0 : status, nil)
                    return
                }
                if let submittedCode, !self.profileStore.write(submittedCode) { completion(-1, result); return }
                if submittedCode != nil { self.invalidCode = nil }
                completion(status, result)
            }
        }.resume()
    }
}
