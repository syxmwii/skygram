import Foundation

public struct SkygramExportMessage: Codable {
    public let id: Int32
    public let timestamp: Int32
    public let author: String
    public let text: String
    public let mediaFile: String?
    public let mediaOmitted: Bool
    public let isOutgoing: Bool
    public let fromId: String?

    public init(id: Int32, timestamp: Int32, author: String, text: String, mediaFile: String?, mediaOmitted: Bool, isOutgoing: Bool = false, fromId: String? = nil) {
        self.id = id
        self.timestamp = timestamp
        self.author = author
        self.text = text
        self.mediaFile = mediaFile
        self.mediaOmitted = mediaOmitted
        self.isOutgoing = isOutgoing
        self.fromId = fromId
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

    private static func desktopDate(_ timestamp: Int32) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(timestamp)))
    }

    /// `result.json` in the layout Telegram Desktop writes; the archive can be re-imported.
    public static func desktopJSON(title: String, chatId: Int64, isPrivate: Bool, ownName: String, messages: [SkygramExportMessage]) throws -> Data {
        var items: [[String: Any]] = []
        for message in messages {
            var item: [String: Any] = [
                "id": Int(message.id),
                "type": "message",
                "date": self.desktopDate(message.timestamp),
                "date_unixtime": String(message.timestamp),
                "from": message.author,
                "text": message.text,
                "text_entities": [["type": "plain", "text": message.text]]
            ]
            if let fromId = message.fromId {
                item["from_id"] = fromId
            }
            if let file = message.mediaFile {
                item["media_type"] = "file"
                item["file"] = file
            } else if message.mediaOmitted {
                item["media_type"] = "file"
            }
            items.append(item)
        }
        let root: [String: Any] = [
            "about": "NortGram",
            "personal_information": [
                "user_id": 0,
                "first_name": "",
                "last_name": "",
                "phone": ""
            ],
            "chats": [
                "about": "Chats",
                "list": [[
                    "name": title,
                    "type": isPrivate ? "personal_chat" : "private_group",
                    "id": chatId,
                    "messages": items
                ]]
            ],
            "messages": []
        ]
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    /// `result.json` for several chats at once, the layout Telegram Desktop writes when
    /// the whole account is exported.
    public static func desktopJSON(chats: [(title: String, id: Int64, isPrivate: Bool, messages: [SkygramExportMessage])], ownName: String) throws -> Data {
        var chatList: [[String: Any]] = []
        for chat in chats {
            var items: [[String: Any]] = []
            for message in chat.messages {
                var item: [String: Any] = [
                    "id": Int(message.id),
                    "type": "message",
                    "date": self.desktopDate(message.timestamp),
                    "date_unixtime": String(message.timestamp),
                    "from": message.author,
                    "text": message.text,
                    "text_entities": [["type": "plain", "text": message.text]]
                ]
                if let fromId = message.fromId {
                    item["from_id"] = fromId
                }
                if let file = message.mediaFile {
                    item["media_type"] = "file"
                    item["file"] = file
                } else if message.mediaOmitted {
                    item["media_type"] = "file"
                }
                items.append(item)
            }
            chatList.append([
                "name": chat.title,
                "type": chat.isPrivate ? "personal_chat" : "private_group",
                "id": chat.id,
                "messages": items
            ])
        }
        let root: [String: Any] = [
            "about": "NortGram",
            "personal_information": [
                "user_id": 0,
                "first_name": "",
                "last_name": "",
                "phone": ""
            ],
            "chats": [
                "about": "Chats",
                "list": chatList
            ],
            "messages": []
        ]
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    /// The class names Telegram Desktop uses, so its own stylesheet and viewers work.
    public static func desktopHTML(title: String, messages: [SkygramExportMessage]) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd.MM.yyyy HH:mm"
        var result = "<!DOCTYPE html>\n<html>\n<head>\n<meta charset=\"utf-8\">\n<title>\(escape(title))</title>\n<style>body{background:#fff;font:14px/1.4 -apple-system,Roboto,Helvetica,Arial,sans-serif;margin:0}.page_wrap{max-width:960px;margin:0 auto;padding:16px}.page_header{padding:16px 0;border-bottom:1px solid #e7e7e7}.page_header_title{font-size:20px;font-weight:600}.history{padding:16px 0}.message{margin:8px 0;padding:8px 12px;border-radius:10px;background:#f1f1f1;max-width:70%}.message.out{background:#d9ebff;margin-left:auto}.message .from_name{color:#168acd;font-weight:600}.message .date{float:right;color:#999;margin-left:12px;white-space:nowrap}.message .text{white-space:pre-wrap;overflow-wrap:anywhere}.message a{color:#168acd}</style>\n</head>\n<body>\n<div class=\"page_wrap\"><div class=\"page_header\"><div class=\"page_header_title\">\(escape(title))</div></div><div class=\"page_body chat_page\"><div class=\"history\">"
        for message in messages {
            let classes = message.isOutgoing ? "message default clearfix out" : "message default clearfix"
            let date = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(message.timestamp)))
            result += "\n<div class=\"\(classes)\" id=\"message\(message.id)\"><div class=\"body\"><div class=\"pull_right date details\" title=\"\(date)\">\(date)</div>"
            if !message.author.isEmpty {
                result += "<div class=\"from_name\">\(escape(message.author))</div>"
            }
            result += "<div class=\"text\">\(escape(message.text))</div>"
            if let file = message.mediaFile {
                let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
                if let encoded = file.addingPercentEncoding(withAllowedCharacters: allowed) {
                    result += "<div class=\"media_file\"><a href=\"\(encoded)\">\(escape(file))</a></div>"
                }
            } else if message.mediaOmitted {
                result += "<div class=\"media_file\">[Media unavailable]</div>"
            }
            result += "</div></div>"
        }
        return result + "\n</div></div></div>\n</body>\n</html>"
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
