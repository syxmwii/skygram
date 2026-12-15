import Foundation
import UIKit
import AsyncDisplayKit
import Display
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import SGSimpleSettings
import SGStrings
import LocalAuthentication

final class SkygramChatLockScreen: ViewController {
    private let context: AccountContext
    private let peerId: Int64
    private let peerTitle: String
    private let russian: Bool
    private let onUnlocked: () -> Void
    var onCancelled: (() -> Void)?
    private var unlocked = false
    private var cancelled = false

    private let shield = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let button = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)
    private var evaluating = false

    init(context: AccountContext, peerId: Int64, title: String, russian: Bool, onUnlocked: @escaping () -> Void) {
        self.context = context
        self.peerId = peerId
        self.peerTitle = title
        self.russian = russian
        self.onUnlocked = onUnlocked
        let data = context.sharedContext.currentPresentationData.with { $0 }
        super.init(navigationBarPresentationData: nil)
        self.statusBar.statusBarStyle = .Ignore
        self.navigationPresentation = .flatModal
        self.presentationData = data
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var presentationData: PresentationData?

    override func loadDisplayNode() {
        let view = self.shield
        view.isOpaque = true
        view.backgroundColor = UIColor.systemBackground.withAlphaComponent(1)
        view.accessibilityViewIsModal = true
        self.displayNode = ASDisplayNode()
        self.displayNode.backgroundColor = view.backgroundColor
        self.displayNode.view.addSubview(view)

        self.iconView.image = UIImage(systemName: "lock.fill")
        self.iconView.contentMode = .scaleAspectFit
        self.iconView.tintColor = self.presentationData?.theme.list.itemAccentColor ?? .systemBlue
        view.addSubview(self.iconView)

        self.titleLabel.text = self.russian ? "Чат заблокирован" : "Chat is locked"
        self.titleLabel.font = .systemFont(ofSize: 20.0, weight: .semibold)
        self.titleLabel.textAlignment = .center
        self.titleLabel.textColor = .label
        view.addSubview(self.titleLabel)

        self.subtitleLabel.text = self.russian ? "Подтвердите личность с помощью биометрии или кода устройства." : "Use biometrics or your device passcode to open this chat."
        self.subtitleLabel.font = .systemFont(ofSize: 15.0, weight: .regular)
        self.subtitleLabel.textAlignment = .center
        self.subtitleLabel.textColor = .secondaryLabel
        self.subtitleLabel.numberOfLines = 3
        view.addSubview(self.subtitleLabel)

        self.button.setTitle(self.russian ? "Разблокировать" : "Unlock", for: .normal)
        self.button.titleLabel?.font = .systemFont(ofSize: 17.0, weight: .semibold)
        self.button.tintColor = .white
        self.button.backgroundColor = self.presentationData?.theme.list.itemAccentColor ?? .systemBlue
        self.button.layer.cornerRadius = 23.0
        self.button.layer.cornerCurve = .continuous
        self.button.addTarget(self, action: #selector(self.unlockPressed), for: .touchUpInside)
        view.addSubview(self.button)

        // Without a way back the lock screen would trap the user over the chat until Face ID succeeds.
        self.cancelButton.setTitle(self.russian ? "Назад" : "Back", for: .normal)
        self.cancelButton.titleLabel?.font = .systemFont(ofSize: 17.0, weight: .regular)
        self.cancelButton.tintColor = self.presentationData?.theme.list.itemAccentColor ?? .systemBlue
        self.cancelButton.addTarget(self, action: #selector(self.cancelPressed), for: .touchUpInside)
        view.addSubview(self.cancelButton)
        self.displayNodeDidLoad()
    }

    @objc private func cancelPressed() {
        guard !self.unlocked else { return }
        self.cancelled = true
        let cancel = self.onCancelled
        self.onCancelled = nil
        cancel?()
        self.dismiss(animated: false, completion: nil)
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.shield.frame = CGRect(origin: .zero, size: layout.size)
        let width = layout.size.width
        let height = layout.size.height
        let centerY = height / 2.0 - 60.0
        self.iconView.frame = CGRect(x: (width - 44.0) / 2.0, y: centerY - 70.0, width: 44.0, height: 44.0)
        self.titleLabel.frame = CGRect(x: 24.0, y: centerY, width: width - 48.0, height: 26.0)
        self.subtitleLabel.frame = CGRect(x: 24.0, y: centerY + 30.0, width: width - 48.0, height: 62.0)
        let buttonWidth = min(width - 96.0, 260.0)
        self.button.frame = CGRect(x: (width - buttonWidth) / 2.0, y: centerY + 96.0, width: buttonWidth, height: 46.0)
        self.cancelButton.frame = CGRect(x: (width - buttonWidth) / 2.0, y: centerY + 152.0, width: buttonWidth, height: 44.0)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !self.evaluating {
            DispatchQueue.main.async { [weak self] in
                self?.unlockPressed()
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if !self.unlocked && self.isBeingDismissed {
            self.cancelled = true
            self.onCancelled?()
            self.onCancelled = nil
        }
    }

    @objc private func unlockPressed() {
        guard !self.evaluating else { return }
        self.evaluating = true
        let context = LAContext()
        context.localizedCancelTitle = self.russian ? "Отмена" : "Cancel"
        var error: NSError?
        let policy = LAPolicy.deviceOwnerAuthentication
        guard context.canEvaluatePolicy(policy, error: &error) else {
            self.evaluating = false
            self.showFailure()
            return
        }
        context.evaluatePolicy(policy, localizedReason: self.russian ? "Разблокировать чат" : "Unlock the chat", reply: { [weak self] success, _ in
            DispatchQueue.main.async {
                guard let self, !self.cancelled else { return }
                self.evaluating = false
                if success {
                    self.unlocked = true
                    SkygramChatLock.markUnlocked(peer: self.peerId, account: self.context.account.id.int64)
                    // The base ViewController drops the completion of dismiss(animated:completion:),
                    // so notify the chat directly; otherwise it never asks again for this controller.
                    self.dismiss(animated: true, completion: nil)
                    self.onUnlocked()
                } else {
                    self.button.isHidden = false
                }
            }
        })
    }

    private func showFailure() {
        let data = self.context.sharedContext.currentPresentationData.with { $0 }
        self.present(textAlertController(context: self.context, title: self.russian ? "Недоступно" : "Unavailable", text: self.russian ? "Face ID и код устройства недоступны." : "Face ID and the device passcode are unavailable.", actions: [
            TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})
        ]), in: .window(.root))
    }
}
