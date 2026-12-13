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
