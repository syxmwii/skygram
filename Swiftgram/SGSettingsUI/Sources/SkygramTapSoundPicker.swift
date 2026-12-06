import Foundation
import UIKit
import UniformTypeIdentifiers
import Display
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import SGSimpleSettings
import SGStrings

final class SkygramTapSoundPicker: NSObject, UIDocumentPickerDelegate {
    private static var active: SkygramTapSoundPicker?
    private let context: AccountContext
    private let present: (ViewController) -> Void

    private init(context: AccountContext, present: @escaping (ViewController) -> Void) {
        self.context = context
        self.present = present
    }

    static func show(context: AccountContext, present: @escaping (ViewController) -> Void) {
        guard let window = context.sharedContext.mainWindow else { return }
        let owner = SkygramTapSoundPicker(context: context, present: present)
        active = owner
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.audio], asCopy: true)
        picker.allowsMultipleSelection = false
        picker.delegate = owner
        window.presentNative(picker)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        SkygramTapSoundPicker.active = nil
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        defer { SkygramTapSoundPicker.active = nil }
        guard let url = urls.first else { return }
        do {
            try SkygramTapSound.importSound(from: url)
            NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
            SkygramTapSound.play()
        } catch {
            let data = self.context.sharedContext.currentPresentationData.with { $0 }
            self.present(textAlertController(context: self.context, title: nil, text: i18n("Skygram.TapSounds.Invalid", data.strings.baseLanguageCode), actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]))
        }
    }
}
