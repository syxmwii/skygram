import Foundation
import AccountContext
import TelegramUIPreferences
import SwiftSignalKit
import SGSimpleSettings

/// Persists the design and rebuilds the presentation theme in place, without a restart.
/// Writing the theme settings re-emits `presentationData`; every screen subscribed to it repaints,
/// and nodes that read `SkygramVisualStyle.current` pick the new geometry on their next layout pass.
func skygramApplyDesignStyle(_ style: DesignStyle, context: AccountContext, completion: (() -> Void)? = nil) {
    DesignStyle.select(style)
    let _ = updatePresentationThemeSettingsInteractively(accountManager: context.sharedContext.accountManager, { settings in
        return settings
    }).startStandalone(completed: {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: SkygramVisualStyle.didChange, object: nil)
            completion?()
        }
    })
}
