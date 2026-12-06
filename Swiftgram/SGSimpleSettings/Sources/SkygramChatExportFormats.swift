import Foundation

public struct SkygramExportMessage: Codable {
    public let id: Int32
    public let timestamp: Int32
    public let author: String
    public let text: String
    public let mediaFile: String?
    public let mediaOmitted: Bool

    public init(id: Int32, timestamp: Int32, author: String, text: String, mediaFile: String?, mediaOmitted: Bool) {
        self.id = id
        self.timestamp = timestamp
        self.author = author
        self.text = text
        self.mediaFile = mediaFile
        self.mediaOmitted = mediaOmitted
    }
}

public enum SkygramChatExportFormats {
    private struct Archive: Codable {
        let formatVersion: Int
        let title: String
        let messages: [SkygramExportMessage]
    }

    public static func json(title: String, messages: [SkygramExportMessage]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Archive(formatVersion: 1, title: title, messages: messages))
    }

    private static func escape(_ value: String) -> String {
        var result = value
        for (original, escaped) in [("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;"), ("'", "&#39;")] {
            result = result.replacingOccurrences(of: original, with: escaped)
        }
        return result
    }

    public static func html(title: String, messages: [SkygramExportMessage]) -> String {
        let date = ISO8601DateFormatter()
        var result = "<!doctype html><html lang=\"en\"><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"><title>\(escape(title))</title><style>body{font:16px -apple-system,sans-serif;max-width:760px;margin:2em auto;padding:0 1em}article{border-bottom:1px solid #ddd;padding:1em 0}time{color:#666;font-size:.85em}p{white-space:pre-wrap;overflow-wrap:anywhere}a{overflow-wrap:anywhere}</style><h1>\(escape(title))</h1>"
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        for message in messages {
            let timestamp = date.string(from: Date(timeIntervalSince1970: TimeInterval(message.timestamp)))
            result += "<article><strong>\(escape(message.author))</strong> <time>\(timestamp)</time><p>\(escape(message.text))</p>"
            if let file = message.mediaFile, let encoded = file.addingPercentEncoding(withAllowedCharacters: allowed) {
                result += "<a href=\"\(encoded)\">\(escape(file))</a>"
            } else if message.mediaOmitted {
                result += "<p>[Media unavailable]</p>"
            }
            result += "</article>"
        }
        return result + "</html>"
    }
}
