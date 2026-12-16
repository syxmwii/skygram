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

    static func catalogURL(for endpoint: String) -> URL? {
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
            guard let id = (entry["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !id.isEmpty, id.count <= 200, id.rangeOfCharacter(from: .controlCharacters) == nil,
                  seen.insert(id).inserted else { continue }
            let name = (entry["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let valid = !name.isEmpty && name.count <= 200 && name.rangeOfCharacter(from: .controlCharacters) == nil
            models.append(SkygramAIModel(id: id, name: valid ? name : id))
        }
        return models.sorted { lhs, rhs in
            if lhs.id == selected || rhs.id == selected { return lhs.id == selected && rhs.id != selected }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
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
