import Foundation

/// A message of the chat, as the matcher sees it. `Id` is the app's message id; the matcher only compares it.
public struct AlreadyAnsweredCandidate<Id: Hashable> {
    public var id: Id
    /// The text, or the caption of a media message. Empty for media without a caption.
    public var text: String
    public var timestamp: Int32
    /// The message this one replies to, in the same chat.
    public var replyToId: Id?
    public var isPinned: Bool
    /// Sent by a group admin or the owner.
    public var isFromAdmin: Bool
    /// A service message (joined, pinned, …).
    public var isService: Bool
    /// The author is blocked by the user.
    public var isFromBlockedPeer: Bool
    /// The number of reactions on the message.
    public var reactionCount: Int

    public init(id: Id, text: String, timestamp: Int32, replyToId: Id?, isPinned: Bool, isFromAdmin: Bool, isService: Bool, isFromBlockedPeer: Bool, reactionCount: Int) {
        self.id = id
        self.text = text
        self.timestamp = timestamp
        self.replyToId = replyToId
        self.isPinned = isPinned
        self.isFromAdmin = isFromAdmin
        self.isService = isService
        self.isFromBlockedPeer = isFromBlockedPeer
        self.reactionCount = reactionCount
    }
}

public struct AlreadyAnsweredMatch<Id: Hashable>: Equatable {
    public enum Kind: Equatable {
        /// A pinned message that contains the draft's words.
        case pinned
        /// An admin's message that contains the draft's words.
        case admin
        /// A reply to a question like the draft.
        case reply
    }

    public var id: Id
    public var kind: Kind
    public var isFromAdmin: Bool

    public init(id: Id, kind: Kind, isFromAdmin: Bool) {
        self.id = id
        self.kind = kind
        self.isFromAdmin = isFromAdmin
    }
}

/// Finds earlier answers to the question being typed, on the device, over the chat's cached messages: replies to
/// similar questions, and pinned or admin messages that contain the question's words.
public enum AlreadyAnsweredMatcher {
    public struct Configuration {
        /// The draft's trimmed text must be at least this long.
        public var minimumDraftLength: Int = 6
        /// Jaccard similarity on stems at or above which a message counts as the same question.
        public var questionSimilarity: Double = 0.5
        /// The share of the draft's stems a pinned or admin message must contain.
        public var containment: Double = 0.5
        /// Only messages this recent are searched.
        public var maxAge: Int32 = 14 * 24 * 60 * 60
        /// Only this many of the most recent messages are searched.
        public var maxMessageCount: Int = 1000
        /// At most this many answers are returned.
        public var maxAnswers: Int = 5

        public init() {
        }
    }

    // MARK: - Question detection

    static let questionWords: Set<String> = [
        // uk
        "коли", "де", "скільки", "хто", "що", "як", "чому", "чи", "який", "яка", "яке", "які", "куди", "звідки", "навіщо",
        // ru
        "когда", "где", "сколько", "кто", "что", "как", "почему", "какой", "какая", "какое", "какие", "куда", "откуда", "зачем",
        // en
        "when", "where", "what", "who", "how", "why", "which", "whose", "is", "are", "do", "does", "did", "can", "could",
        "should", "will", "would", "whats", "whos", "wheres", "hows",
        // pl
        "kiedy", "gdzie", "ile", "kto", "co", "jak", "czy", "dlaczego", "który", "która", "które", "dokąd", "skąd"
    ]

    static let stopWords: Set<String> = {
        var result = AlreadyAnsweredMatcher.questionWords
        let english = "a an the and or but if of to in on at for with from by about as into over after before was were be been being am doing done have has had having shall may might must i me my mine we us our ours you your yours he him his she her it its they them their this that these those there here whom not no yes so too very just also any anything something some all again then than up down out off let lets get got go going ok okay im ive id ill youre theyre dont doesnt didnt cant wont isnt arent wasnt please guys anyone everyone".split(separator: " ")
        let ukrainian = "і й та а але або це цей ця ці той те ті в у на з із зі до від для про по за під над при не ні так же ж би б то вже ще є був була було були буде мені мене ми нас нам ви вас вам він вона воно вони його її їх ти тебе тобі я хтось щось".split(separator: " ")
        let russian = "и в во на с со к ко от до для про по за под над при не ни да же бы то уже еще ещё есть был была было были будет мне меня мы нас нам вы вас вам он она оно они его ее её их ты тебя тебе я это этот эта эти тот та те кто-то что-то".split(separator: " ")
        let polish = "i w we na z ze do od dla o po za pod nad przy nie tak już jeszcze jest był była było były będzie mi mnie my nas nam wy was wam on ona ono oni go jej ich ty cię ci ja to ten ta te się".split(separator: " ")
        for word in english + ukrainian + russian + polish {
            result.insert(String(word))
        }
        return result
    }()

    /// The text split into lowercase words: letters and digits, with apostrophes and everything else as separators.
    static func words(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        for scalar in text.lowercased().unicodeScalars {
            if CharacterSet.letters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar) {
                current.unicodeScalars.append(scalar)
            } else if !current.isEmpty {
                result.append(current)
                current = ""
            }
        }
        if !current.isEmpty {
            result.append(current)
        }
        return result
    }

    /// Whether the text reads as a question: it has a question mark, or starts with a question word.
    public static func isQuestion(_ text: String) -> Bool {
        if text.contains("?") || text.contains("？") || text.contains("¿") {
            return true
        }
        if let first = words(text).first, questionWords.contains(first) {
            return true
        }
        return false
    }

    /// Whether every sentence of the text is a question. "Dessert would be amazing! Maybe your gingerbread?" answers
    /// something and asks something; it still counts as an answer.
    static func isOnlyQuestions(_ text: String) -> Bool {
        var sentences: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if ".!?？¿…\n".contains(character) {
                sentences.append(current)
                current = ""
            }
        }
        sentences.append(current)
        var hasQuestion = false
        for sentence in sentences {
            let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters).subtracting(CharacterSet(charactersIn: "?？")))
            if words(trimmed).isEmpty {
                continue
            }
            if trimmed.hasSuffix("?") || trimmed.hasSuffix("？") {
                hasQuestion = true
            } else {
                return false
            }
        }
        return hasQuestion
    }

    /// Whether a draft can bring up the suggestion at all (§3: length, not a command, a question).
    public static func draftQualifies(_ draft: String, configuration: Configuration = Configuration()) -> Bool {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count < configuration.minimumDraftLength {
            return false
        }
        if trimmed.hasPrefix("/") {
            return false
        }
        return isQuestion(trimmed)
    }

    // MARK: - Normalization

    private static let cyrillicSuffixes: [String] = [
        "ами", "ями", "ові", "еві", "ого", "ому", "ими", "ыми", "ого", "его", "ему", "ать", "ять", "ити", "ати",
        "ій", "ий", "ый", "ой", "ою", "ею", "ам", "ям", "ах", "ях", "ом", "ем", "ів", "ов", "ев", "ти", "ть",
        "и", "і", "ы", "а", "я", "у", "ю", "е", "о", "ь", "й"
    ].sorted(by: { $0.count > $1.count })

    private static let latinSuffixes: [String] = [
        // en
        "ingly", "edly", "ing", "ies", "ied", "ed", "es", "ly", "s", "e",
        // pl
        "ami", "ach", "owi", "ów", "em", "om", "ie", "y", "i", "a", "o", "ę", "ą", "u"
    ].sorted(by: { $0.count > $1.count })

    /// A crude suffix-stripping stem: the word without its longest known ending, keeping at least 3 letters.
    static func stem(_ word: String) -> String {
        guard word.unicodeScalars.allSatisfy({ CharacterSet.letters.contains($0) }) else {
            return word
        }
        let isCyrillic = word.unicodeScalars.contains(where: { $0.value >= 0x0400 && $0.value <= 0x04FF })
        let suffixes = isCyrillic ? cyrillicSuffixes : latinSuffixes
        for suffix in suffixes {
            if word.hasSuffix(suffix) && word.count - suffix.count >= 3 {
                return String(word.dropLast(suffix.count))
            }
        }
        return word
    }

    /// The meaningful stems of a text: no stop words or question words, no one-letter words.
    public static func stems(_ text: String) -> Set<String> {
        var result = Set<String>()
        for word in words(text) {
            if word.count < 2 || stopWords.contains(word) {
                continue
            }
            result.insert(stem(word))
        }
        return result
    }

    static func jaccard(_ lhs: Set<String>, _ rhs: Set<String>) -> Double {
        if lhs.isEmpty || rhs.isEmpty {
            return 0.0
        }
        let union = lhs.union(rhs).count
        return Double(lhs.intersection(rhs).count) / Double(union)
    }

    static func containment(of draft: Set<String>, in text: Set<String>) -> Double {
        if draft.isEmpty {
            return 0.0
        }
        return Double(draft.intersection(text).count) / Double(draft.count)
    }

    // MARK: - Search

    /// The answers to `draft` among `candidates` (any order), best first, at most `maxAnswers`. Empty when the draft
    /// does not qualify (§3) or nothing matches.
    public static func findAnswers<Id: Hashable>(draft: String, candidates: [AlreadyAnsweredCandidate<Id>], now: Int32, configuration: Configuration = Configuration()) -> [AlreadyAnsweredMatch<Id>] {
        guard draftQualifies(draft, configuration: configuration) else {
            return []
        }
        let draftStems = stems(draft)
        if draftStems.isEmpty {
            return []
        }

        let minTimestamp = now - configuration.maxAge
        let window = Array(candidates
            .filter { $0.timestamp >= minTimestamp }
            .sorted(by: { $0.timestamp > $1.timestamp })
            .prefix(configuration.maxMessageCount))

        var replyCounts: [Id: Int] = [:]
        for candidate in window {
            if let replyToId = candidate.replyToId {
                replyCounts[replyToId, default: 0] += 1
            }
        }

        var similarQuestionIds = Set<Id>()
        for candidate in window where !candidate.isService && isQuestion(candidate.text) {
            if jaccard(draftStems, stems(candidate.text)) >= configuration.questionSimilarity {
                similarQuestionIds.insert(candidate.id)
            }
        }

        var answers: [Id: RankedAnswer<Id>] = [:]
        for candidate in window {
            if candidate.isService || candidate.isFromBlockedPeer {
                continue
            }
            let text = candidate.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty || similarQuestionIds.contains(candidate.id) || isOnlyQuestions(text) {
                continue
            }

            let kind: AlreadyAnsweredMatch<Id>.Kind
            if let replyToId = candidate.replyToId, similarQuestionIds.contains(replyToId) {
                kind = candidate.isPinned ? .pinned : .reply
            } else if candidate.isPinned || candidate.isFromAdmin {
                guard containment(of: draftStems, in: stems(text)) >= configuration.containment else {
                    continue
                }
                kind = candidate.isPinned ? .pinned : .admin
            } else {
                continue
            }
            answers[candidate.id] = RankedAnswer(
                match: AlreadyAnsweredMatch(id: candidate.id, kind: kind, isFromAdmin: candidate.isFromAdmin),
                isPinned: candidate.isPinned,
                isFromAdmin: candidate.isFromAdmin,
                engagement: candidate.reactionCount + replyCounts[candidate.id, default: 0],
                timestamp: candidate.timestamp
            )
        }

        // Pinned, then admin, then more replies and reactions, then more recent.
        let sorted = answers.values.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned
            }
            if lhs.isFromAdmin != rhs.isFromAdmin {
                return lhs.isFromAdmin
            }
            if lhs.engagement != rhs.engagement {
                return lhs.engagement > rhs.engagement
            }
            return lhs.timestamp > rhs.timestamp
        }
        return sorted.prefix(configuration.maxAnswers).map(\.match)
    }
}

private struct RankedAnswer<Id: Hashable> {
    var match: AlreadyAnsweredMatch<Id>
    var isPinned: Bool
    var isFromAdmin: Bool
    var engagement: Int
    var timestamp: Int32
}
