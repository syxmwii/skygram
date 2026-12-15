import Foundation

public enum SkygramChatFeature: String, CaseIterable, Codable {
    case assistantStar, autoFormat, unlimitedStickers, nortBadges
    case groupAccounts, voiceSequence, pollPreview, miniAuthors, chatSnow, roundSlider, roundFlip, timedSpeech
    case notes, smartFolders, wrapped, unifiedChats, localPins, localFolders, titlePortrait, businessPanel, businessAttribution

    private var key: String { "skygram.features." + rawValue }

    public var enabled: Bool {
        get {
            if let value = UserDefaults.standard.object(forKey: key) as? Bool { return value }
            switch self {
            case .assistantStar, .autoFormat, .nortBadges, .pollPreview, .miniAuthors, .chatSnow, .roundSlider, .roundFlip, .timedSpeech: return false
            default: return true
            }
        }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

public enum SkygramContactNotes {
    private static func key(_ account: Int64, _ peer: Int64) -> String {
        "skygram.contactNote.v1.\(account).\(peer)"
    }

    public static func note(account: Int64, peer: Int64) -> String? {
        guard SkygramChatFeature.notes.enabled else { return nil }
        return UserDefaults.standard.string(forKey: key(account, peer))
    }

    public static func save(_ text: String, account: Int64, peer: Int64) {
        guard SkygramChatFeature.notes.enabled else { return }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = key(account, peer)
        if value.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(String(value.prefix(1000)), forKey: key)
        }
    }
}

public enum SkygramSmartFolder: Int, CaseIterable {
    case unread, mentions, unanswered

    public func matches(person: Bool, unread: Bool, mention: Bool, lastFromPeer: Bool) -> Bool {
        switch self {
        case .unread: return person && unread
        case .mentions: return mention
        case .unanswered: return person && lastFromPeer
        }
    }
}

/// Telegram supplies plain transcription text. Estimate offsets by the length of spoken words.
public enum SkygramSpeechPhrases {
    public static func split(_ text: String, seconds: Double) -> [(String, Double)] {
        guard seconds.isFinite, seconds > 0, text.utf8.count <= 65536 else { return [] }
        let words = text.split(whereSeparator: { $0.isWhitespace })
        let total = words.reduce(0) { $0 + $1.count }
        guard total > 0 else { return [] }
        var result: [(String, Double)] = []
        var start = 0
        var position = 0
        var phrase = ""
        for word in words {
            if !phrase.isEmpty { phrase += " " }
            phrase += word
            position += word.count
            if position == total || phrase.count >= 42 || word.last.map({ ".!?…。！？".contains($0) }) == true {
                result.append((phrase, seconds * Double(start) / Double(total)))
                guard result.count <= 100 else { return [] }
                start = position
                phrase = ""
            }
        }
        return result
    }
}

public enum NortGramSendStyle: String, CaseIterable {
    case plain, bold, italic, code, underline, strike
    public static var current: Self {
        get { Self(rawValue: UserDefaults.standard.string(forKey: "nortgram.send.style") ?? "") ?? .plain }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "nortgram.send.style") }
    }
    public static var replies: Bool {
        get { UserDefaults.standard.object(forKey: "nortgram.send.replies") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "nortgram.send.replies") }
    }
    public static var messages: Bool {
        get { UserDefaults.standard.object(forKey: "nortgram.send.messages") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "nortgram.send.messages") }
    }
    public func title(_ ru: Bool) -> String {
        switch self {
        case .plain: return ru ? "Обычный" : "Plain"
        case .bold: return ru ? "Жирный" : "Bold"
        case .italic: return ru ? "Курсив" : "Italic"
        case .code: return ru ? "Моноширинный" : "Monospace"
        case .underline: return ru ? "Подчёркнутый" : "Underline"
        case .strike: return ru ? "Зачёркнутый" : "Strikethrough"
        }
    }
}

public enum NortGramMenuOption: String, CaseIterable {
    case messageCopy, messageForward, messageTranslate, messageSelect, listPin, listFolders, listQuick, listStreak, chatPin, chatQuick, chatDesign, chatReport, chatPhoto, chatExport, chatDelete, chatStreak, profileExport, profileAccount
    public var visible: Bool {
        get { UserDefaults.standard.object(forKey: "nortgram.menu." + rawValue) as? Bool ?? true }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: "nortgram.menu." + rawValue) }
    }
}
