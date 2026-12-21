import UIKit
import AsyncDisplayKit
import Display
import SGSimpleSettings
import TelegramPresentationData
import WallpaperBackgroundNode

// Adapted from riveauxmia/telegram-multi-action-swipe, iOS ConceptsSwipeController.
struct ChatSwipeActionSlot {
    let action: SkygramSwipeAction
    let title: String
    let iconName: String
    let isEnabled: Bool
}

/// One gesture in a message row or the interactive settings preview. No global
/// action handler and no access to the account from the presentation layer.
public final class ChatSwipeActionsSession {
    public enum Content {
        case text, photo, video, gif, file, sticker, unavailable
        case album(Int)
    }

    private let slots: [ChatSwipeActionSlot]
    private let animated: Bool
    private let theme: PresentationTheme
    private let labelFill: UIColor
    private let enableBlur: Bool
    private weak var wallpaper: WallpaperBackgroundNode?
    private let feedback = HapticFeedback()
    private var selection = ChatSwipeSelection()
    private var rail: ChatSwipeRail?
    private weak var closingRail: ChatSwipeRail?
    private weak var indicator: ChatMessageSwipeToReplyNode?
    private var finished = false

    public init(strings: PresentationStrings, theme: PresentationTheme, labelFill: UIColor, enableBlur: Bool, wallpaper: WallpaperBackgroundNode? = nil, animated: Bool, content: Content = .text, protected: Bool = false, canForward: Bool = true) {
        self.theme = theme
        self.labelFill = labelFill
        self.enableBlur = enableBlur && !UIAccessibility.isReduceTransparencyEnabled
        self.wallpaper = wallpaper
        self.animated = animated && !UIAccessibility.isReduceMotionEnabled
        let russian = strings.baseLanguageCode.lowercased().hasPrefix("ru")
        self.slots = [SkygramSwipeSettings.up, SkygramSwipeSettings.right, SkygramSwipeSettings.down].map { action in
            func slot(_ title: String, _ icon: String, enabled: Bool = true) -> ChatSwipeActionSlot {
                return ChatSwipeActionSlot(action: action, title: title, iconName: icon, isEnabled: enabled)
            }
            switch action {
            case .reply: return slot(strings.Conversation_ContextMenuReply, "Chat/Context Menu/Reply")
            case .forward: return slot(strings.Conversation_ContextMenuForward, "Chat/Context Menu/Forward", enabled: canForward && !protected)
            case .select: return slot(strings.Conversation_ContextMenuSelect, "Chat/Context Menu/Select")
            case .copyOrSave:
                let save = "Chat/Context Menu/Save"
                switch content {
                case .text: return slot(strings.Conversation_ContextMenuCopy, "Chat/Context Menu/Copy", enabled: !protected)
                case .photo: return slot(strings.Gallery_SaveImage, save, enabled: !protected)
                case .video: return slot(strings.Gallery_SaveVideo, save, enabled: !protected)
                case .gif: return slot(strings.Conversation_SaveGif, save, enabled: !protected)
                case .file: return slot(strings.Conversation_SaveToFiles, save, enabled: !protected)
                case .sticker: return slot(strings.Stickers_AddToFavorites, "Chat/Context Menu/Fave", enabled: !protected)
                case let .album(count):
                    return slot(russian ? "Сохранить (\(count))" : "Save \(count) Items", save, enabled: !protected)
                case .unavailable: return slot(strings.Conversation_ContextMenuCopy, "Chat/Context Menu/Copy", enabled: false)
                }
            case .contextMenu, .quickReaction, .none:
                let icon = action == .quickReaction ? "Chat/Context Menu/Reactions" : "sf:" + action.symbol
                return slot(SkygramSwipeAction.title(action, russian: russian), icon, enabled: action != .none)
            }
        }
        self.feedback.prepareImpact()
    }

    public var selectedTitle: String? {
        return selection.isOpen ? slots[selection.offset + 1].title : nil
    }

    public func update(indicator: ChatMessageSwipeToReplyNode, translation: CGPoint, threshold: CGFloat) {
        guard !finished else { return }
        self.indicator = indicator
        let previous = selection
        selection.update(translation: translation, threshold: threshold)
        indicator.updateProgress(-translation.x / threshold, animateSuccess: animated)
        if selection.isOpen && !previous.isOpen {
            closingRail?.removeFromSuperview()
            feedback.impact(.heavy)
            guard let window = indicator.view.window else { return }
            let rail = ChatSwipeRail(window: window, indicator: indicator, slots: slots, labelFill: labelFill, enableBlur: enableBlur, foregroundColor: theme.contextMenu.primaryColor, isDark: theme.overallDarkAppearance, wallpaper: wallpaper, animated: animated)
            self.rail = rail
            indicator.isHidden = true
            rail.show()
        } else if !selection.isOpen && previous.isOpen {
            feedback.impact(.light)
            indicator.isHidden = false
            closingRail = rail
            rail?.collapse(cancelled: true)
            rail = nil
        } else if selection.isOpen && previous.offset != selection.offset {
            rail?.select(offset: selection.offset)
        }
    }

    public func finish(ended: Bool, horizontal: CGFloat, threshold: CGFloat) -> SkygramSwipeAction? {
        guard !finished else { return nil }
        finished = true
        let index = selection.releasedIndex(ended: ended, horizontal: horizontal, threshold: threshold)
        rail?.collapse(cancelled: false)
        rail = nil
        guard let index else { return nil }
        guard slots[index].isEnabled else {
            feedback.error()
            return nil
        }
        feedback.success()
        return slots[index].action
    }

    public func cancel() {
        finished = true
        indicator?.isHidden = false
        closingRail?.removeFromSuperview()
        rail?.removeFromSuperview()
        rail = nil
    }
}
