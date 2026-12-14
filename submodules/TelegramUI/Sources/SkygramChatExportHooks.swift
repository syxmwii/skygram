import Foundation
import Display
import TelegramCore
import AccountContext

/// The export screens live in SGSettingsUI, which is built on top of TelegramUI and cannot be imported from here.
/// The app registers them once at launch and the chat menus call through these hooks.
public enum SkygramChatExportHooks {
    public static var report: ((AccountContext, EnginePeer.Id, String) -> ViewController)?
    public static var imageExport: ((_ context: AccountContext, _ peerId: EnginePeer.Id, _ messages: [EngineMessage], _ present: @escaping (ViewController) -> Void) -> Void)?
    public static var historyExport: ((_ context: AccountContext, _ peerId: EnginePeer.Id, _ title: String?, _ present: @escaping (ViewController) -> Void) -> Void)?
}
