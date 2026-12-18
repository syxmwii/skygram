#if canImport(Security)
import Security
#endif
import Foundation

enum SkygramAIEndpoint {
    static func normalize(_ input: String) -> String? {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.count <= 512, !raw.contains("\\"), !raw.contains("%"),
              raw.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              var parts = URLComponents(string: raw), parts.scheme?.lowercased() == "https",
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.port.map({ (1...65535).contains($0) }) ?? true else { return nil }
        parts.scheme = "https"
        parts.host = host
        if parts.port == 443 { parts.port = nil }
        var path = parts.path
        while path.hasSuffix("/") { path.removeLast() }
        guard !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else { return nil }
        if path.isEmpty { path = "/v1" }
        if !path.hasSuffix("/chat/completions") { path += "/chat/completions" }
        parts.path = path
        guard let url = parts.url, url.host != nil, !url.absoluteString.contains("%") else { return nil }
        return url.absoluteString
    }
}

struct SkygramAIModel: Equatable {
    let id: String
    let name: String
    var inputs: [String] = []

    static func gigaChatPhotoSupport(_ id: String) -> Bool? {
        switch id.lowercased().split(separator: ":").first {
        case "gigachat-2", "gigachat": return false
        case "gigachat-2-pro", "gigachat-2-max", "gigachat-pro", "gigachat-max": return true
        default: return nil
        }
    }

    func detail(providerID: String, russian: Bool) -> String {
        var parts = name == id ? [] : [id]
        if inputs.contains("text") { parts.append(russian ? "Текст" : "Text") }
        if inputs.contains("image") { parts.append(russian ? "Фото" : "Photos") }
        if inputs.contains("file") { parts.append(russian ? "Документы" : "Documents") }
        if providerID == "gigachat" && inputs.isEmpty {
            switch Self.gigaChatPhotoSupport(id) {
            case true: parts.append(russian ? "Фото · Документы · Рисование" : "Photos · Documents · Drawing")
            case false: parts.append(russian ? "Документы · Рисование" : "Documents · Drawing")
            case nil: parts.append(russian ? "Возможности зависят от доступа" : "Capabilities depend on access")
            }
        }
        if id == "deepseek-reasoner" { parts.append(russian ? "Рассуждения" : "Reasoning") }
        return parts.joined(separator: " · ")
    }

    static func catalogURL(for endpoint: String) -> URL? {
        if endpoint == "https://api.anthropic.com/v1/messages" { return URL(string: "https://api.anthropic.com/v1/models") }
        let suffix = "/chat/completions"
        guard endpoint.hasSuffix(suffix), SkygramAIEndpoint.normalize(endpoint) == endpoint else { return nil }
        return URL(string: String(endpoint.dropLast(suffix.count)) + "/models")
    }

    static func decode(_ data: Data, selected: String) -> [SkygramAIModel] {
        guard data.count <= 8 * 1024 * 1024,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = object["data"] as? [Any] else { return [] }
        var seen = Set<String>()
        var models: [SkygramAIModel] = []
        for case let entry as [String: Any] in entries {
            let type = entry["type"] as? String ?? ""
            if ["embedder", "embedding", "aicheck", "reranker"].contains(type) { continue }
            let architecture = entry["architecture"] as? [String: Any]
            let outputs = (entry["output_modalities"] ?? architecture?["output_modalities"]) as? [String] ?? []
            if !outputs.isEmpty && !outputs.contains("text") { continue }
            let inputs = (entry["input_modalities"] ?? architecture?["input_modalities"]) as? [String] ?? []
            guard let id = (entry["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !id.isEmpty, id.count <= 200, id.rangeOfCharacter(from: .controlCharacters) == nil,
                  seen.insert(id).inserted else { continue }
            let name = ((entry["name"] ?? entry["display_name"]) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let valid = !name.isEmpty && name.count <= 200 && name.rangeOfCharacter(from: .controlCharacters) == nil
            models.append(SkygramAIModel(id: id, name: valid ? name : id, inputs: inputs))
        }
        return models.sorted { lhs, rhs in
            if lhs.id == selected || rhs.id == selected { return lhs.id == selected && rhs.id != selected }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
}

enum NortGramAIActivity {
    // Only the explicit user-facing summary is eligible. Never include raw
    // reasoning tokens, tool arguments, provider errors or hidden thinking blocks.
    static func summary(_ response: [String: Any], secret: String) -> String? {
        guard let message = (response["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any],
              let raw = message["reasoning_summary"] as? String else { return nil }
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.lowercased().contains("<think") else { return nil }
        if !secret.isEmpty { value = value.replacingOccurrences(of: secret, with: "•••") }
        value = value.replacingOccurrences(of: #"(?i)(?:bearer\s+|sk-|eyJ)[a-z0-9._+/=-]+"#, with: "•••", options: .regularExpression)
        return String(value.prefix(1200))
    }
}

enum NortGramChatRequest {
    // Third-party models disagree on sampling and token-limit fields. Keep these
    // optional parameters out of custom requests, just like the connection test.
    static func analysis(system: String, prompt: String, images: [String], maxTokens: Int, custom: Bool) -> [String: Any] {
        var user: Any = prompt
        if !images.isEmpty {
            var parts: [[String: Any]] = [["type": "text", "text": prompt]]
            for image in images.prefix(4) {
                parts.append(["type": "image_url", "image_url": ["url": image]])
            }
            user = parts
        }
        let messages: [[String: Any]] = [["role": "system", "content": system], ["role": "user", "content": user]]
        if custom { return ["messages": messages] }
        return ["messages": messages, "max_tokens": maxTokens, "temperature": 0.8]
    }

    static func retry(_ body: [String: Any]) -> [String: Any]? {
        guard let messages = body["messages"] as? [[String: Any]], messages.count >= 2 else { return nil }
        let text = messages.compactMap { part -> String? in
            if let text = part["content"] as? String { return text }
            return (part["content"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined(separator: "\n")
        }
        guard let first = text.first, let last = text.last, text.count > 1, !last.isEmpty else { return nil }
        // Keep the task instructions, the newest lines of the dialog and the question.
        let instruction = String(first.prefix(3200))
        let recent = String(text.dropFirst().joined(separator: "\n\n").suffix(6000))
        let plain = instruction + "\n\n" + recent
        return ["messages": [["role": "user", "content": plain]]]
    }

    static func rejection(_ data: Data?, russian: Bool) -> String? {
        // Never echo provider text, which may contain the key or fragments of a private chat.
        guard let data, data.count < 65536,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let error = root["error"] as? [String: Any] ?? root
        let detail = ["code", "param", "message", "error"].compactMap { error[$0] as? String }.joined(separator: " ").lowercased()
        if ["context_length", "context length", "too many tokens", "too long", "token limit"].contains(where: detail.contains) {
            return russian ? "Переписка не помещается в контекст модели. Выберите модель с большим контекстом." : "This conversation exceeds the model’s context. Choose a larger context window."
        }
        if detail.contains("model") && ["not found", "invalid", "unknown", "does not exist", "not available"].contains(where: detail.contains) {
            return russian ? "Проверьте ID модели и доступ к ней в разделе «Поиск и ИИ»." : "Check the model ID and access in Search and AI."
        }
        return nil
    }
}

/// A named AI connection. Metadata is kept in UserDefaults, while the secret is
/// always kept in the Keychain. This lets users keep separate work and personal
/// API accounts without putting credentials in settings backups or chat drafts.
struct NortGramAIConnection: Equatable {
    let id: String
    let providerID: String
    var name: String
    var createdAt: Double
}

enum NortGramAIConnections {
    private static let metadataKey = "nortgram.ai.connections.v1"
    private static let selectedKey = "nortgram.ai.selectedConnection.v1"
    private static let keychainService = "nortgram.ai.connection"

    private static var metadata: [[String: Any]] {
        guard let data = UserDefaults.standard.data(forKey: metadataKey),
              let value = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return value
    }

    static func all(providerID: String) -> [NortGramAIConnection] {
        metadata.compactMap { item in
            guard let id = item["id"] as? String, let provider = item["provider"] as? String,
                  provider == providerID, let name = item["name"] as? String else { return nil }
            return NortGramAIConnection(id: id, providerID: provider, name: name,
                                        createdAt: item["createdAt"] as? Double ?? 0)
        }.sorted { $0.createdAt < $1.createdAt }
    }

    static func selectedID(providerID: String) -> String? {
        (UserDefaults.standard.dictionary(forKey: selectedKey) as? [String: String])?[providerID]
    }

    static func selected(providerID: String) -> NortGramAIConnection? {
        let list = all(providerID: providerID)
        if let id = selectedID(providerID: providerID), let item = list.first(where: { $0.id == id }) { return item }
        return list.first
    }

    @discardableResult
    static func add(providerID: String, name: String, secret: String) -> NortGramAIConnection? {
        let cleanName = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))
        let cleanSecret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanSecret.isEmpty, cleanSecret.count <= 4096 else { return nil }
        let item = NortGramAIConnection(id: UUID().uuidString.lowercased(), providerID: providerID,
                                        name: cleanName, createdAt: Date().timeIntervalSince1970)
        guard storeSecret(cleanSecret, id: item.id) else { return nil }
        var values = metadata
        values.append(["id": item.id, "provider": item.providerID, "name": item.name, "createdAt": item.createdAt])
        saveMetadata(values)
        select(item)
        return item
    }

    static func select(_ connection: NortGramAIConnection) {
        var values = UserDefaults.standard.dictionary(forKey: selectedKey) as? [String: String] ?? [:]
        values[connection.providerID] = connection.id
        UserDefaults.standard.set(values, forKey: selectedKey)
    }

    static func remove(_ connection: NortGramAIConnection) {
        deleteSecret(id: connection.id)
        saveMetadata(metadata.filter { ($0["id"] as? String) != connection.id })
        if selectedID(providerID: connection.providerID) == connection.id {
            var values = UserDefaults.standard.dictionary(forKey: selectedKey) as? [String: String] ?? [:]
            values.removeValue(forKey: connection.providerID)
            UserDefaults.standard.set(values, forKey: selectedKey)
        }
    }

    static func secret(for connection: NortGramAIConnection) -> String? {
#if canImport(Security)
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: keychainService,
                                    kSecAttrAccount as String: connection.id,
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
#else
        return nil
#endif
    }

    @discardableResult
    static func updateSecret(_ secret: String, for connection: NortGramAIConnection) -> Bool {
#if canImport(Security)
        let value = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 4096 else { return false }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: keychainService,
                                    kSecAttrAccount as String: connection.id]
        let attributes: [String: Any] = [kSecValueData as String: Data(value.utf8)]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound { return storeSecret(value, id: connection.id) }
        return status == errSecSuccess
#else
        return false
#endif
    }

    @discardableResult
    static func removeSecret(for connection: NortGramAIConnection) -> Bool {
#if canImport(Security)
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: keychainService,
                                    kSecAttrAccount as String: connection.id]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
#else
        return false
#endif
    }

    private static func saveMetadata(_ value: [[String: Any]]) {
        guard let data = try? JSONSerialization.data(withJSONObject: value) else { return }
        UserDefaults.standard.set(data, forKey: metadataKey)
    }

    private static func storeSecret(_ secret: String, id: String) -> Bool {
#if canImport(Security)
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: keychainService,
                                    kSecAttrAccount as String: id]
        let attributes: [String: Any] = [kSecValueData as String: Data(secret.utf8),
                                         kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemAdd(query.merging(attributes) { _, value in value } as CFDictionary, nil)
        return status == errSecSuccess
#else
        return false
#endif
    }

    private static func deleteSecret(id: String) {
#if canImport(Security)
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: keychainService,
                                    kSecAttrAccount as String: id]
        SecItemDelete(query as CFDictionary)
#endif
    }
}
