import Foundation
import TelegramCore

/// The "Already answered" suggestion above the input field: earlier answers in this chat to the question being typed.
/// Lives only in memory, next to the draft.
public struct ChatAlreadyAnsweredState: Equatable {
    public struct Answer: Equatable {
        public let messageId: EngineMessage.Id
        /// The peer whose avatar and name the row shows: the author, or the chat for a pinned message without one.
        public let peer: EnginePeer?
        /// Shown as the name instead of the peer's ("Pinned").
        public let customName: String?
        /// Plain text, entities stripped: the message text or the media caption.
        public let text: String
        public let timestamp: Int32

        public init(messageId: EngineMessage.Id, peer: EnginePeer?, customName: String?, text: String, timestamp: Int32) {
            self.messageId = messageId
            self.peer = peer
            self.customName = customName
            self.text = text
            self.timestamp = timestamp
        }
    }

    /// Ranked, best first; never empty.
    public let answers: [Answer]

    public init(answers: [Answer]) {
        self.answers = answers
    }
}

public enum ChatAlreadyAnsweredAction {
    /// Go to the answer; the suggestion is then hidden for this draft.
    case open(EngineMessage.Id)
    /// Several answers: go to the first, and show the floating button that steps through the rest.
    case openSeveral([EngineMessage.Id])
    /// Hide the suggestion until the draft is sent or cleared.
    case dismiss
}
