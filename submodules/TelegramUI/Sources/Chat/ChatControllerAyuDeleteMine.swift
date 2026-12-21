import AccountContext
import TelegramCore
import Display

extension ChatControllerImpl {
    func ayuDeleteAllMine() {
        guard !self.presentAccountFrozenInfoIfNeeded(), let peerId = self.chatLocation.peerId else { return }
        skygramDeleteOwnMessagesAlert(context: self.context, peerId: peerId, threadId: self.chatLocation.threadId, present: { [weak self] controller in
            self?.present(controller, in: .window(.root))
        })
    }
}
