import Foundation
import UIKit
import UniformTypeIdentifiers
import ZipArchive
import Svg
import Display
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import OverlayStatusController
import SGStrings
import SGSimpleSettings

private final class AyuSettingsDocumentPicker: UIDocumentPickerViewController, UIDocumentPickerDelegate {
    var picked: ((URL) -> Void)?

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let picked = self.picked
        self.picked = nil
        if let url = urls.first {
            picked?(url)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        self.picked = nil
    }
}

private func ayuSettingsBuild() -> String {
    let info = Bundle.main.infoDictionary
    let version = info?["CFBundleShortVersionString"] as? String ?? ""
    let build = info?["CFBundleVersion"] as? String ?? ""
    return "\(version) (\(build))"
}

private func ayuSettingsAlert(context: AccountContext, title: String?, text: String, present: @escaping (ViewController) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    present(textAlertController(context: context, title: title, text: text, actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]))
}

func ayuGramExportSettings(context: AccountContext, present: @escaping (ViewController) -> Void) {
    guard SkygramSettingsProfiles.transferEnabled else { return }
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let locale = data.strings.baseLanguageCode
    let sheet = ActionSheetController(presentationData: data)
    let run: (Bool) -> Void = { includeFiles in
        let progress = OverlayStatusController(theme: data.theme, type: .loading(cancelled: nil))
        present(progress)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = try? AyuGramSettingsBackup.export(includeFiles: includeFiles, build: ayuSettingsBuild())
            DispatchQueue.main.async {
                progress.dismiss()
                guard let (url, summary) = result, let window = context.sharedContext.mainWindow else {
                    ayuSettingsAlert(context: context, title: nil, text: i18n("Ayu.Settings.ExportFailed", locale), present: present)
                    return
                }
                let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
                if let view = window.viewController?.view {
                    activity.popoverPresentationController?.sourceView = view
                    activity.popoverPresentationController?.sourceRect = CGRect(origin: CGPoint(x: view.bounds.midX, y: view.bounds.midY), size: CGSize(width: 1.0, height: 1.0))
                }
                activity.completionWithItemsHandler = { _, completed, _, _ in
                    try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
                    if completed && summary.skippedFiles > 0 {
                        ayuSettingsAlert(context: context, title: nil, text: i18n("Ayu.Settings.ExportSkipped", locale, "\(summary.skippedFiles)"), present: present)
                    }
                }
                window.presentNative(activity)
            }
        }
    }
    sheet.setItemGroups([
        ActionSheetItemGroup(items: [
            ActionSheetTextItem(title: i18n("Ayu.Settings.ExportInfo", locale)),
            ActionSheetButtonItem(title: i18n("Ayu.Settings.ExportAll", locale), action: { [weak sheet] in
                sheet?.dismissAnimated()
                run(true)
            }),
            ActionSheetButtonItem(title: i18n("Ayu.Settings.ExportOnly", locale), action: { [weak sheet] in
                sheet?.dismissAnimated()
                run(false)
            })
        ]),
        ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: data.strings.Common_Cancel, action: { [weak sheet] in
                sheet?.dismissAnimated()
            })
        ])
    ])
    present(sheet)
}

func ayuGramImportSettings(context: AccountContext, present: @escaping (ViewController) -> Void) {
    guard SkygramSettingsProfiles.transferEnabled else { return }
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let locale = data.strings.baseLanguageCode
    var types: [UTType] = [.propertyList, .data]
    if let custom = UTType(filenameExtension: AyuGramSettingsBackup.fileExtension) {
        types.insert(custom, at: 0)
    }
    let picker = AyuSettingsDocumentPicker(forOpeningContentTypes: types, asCopy: true)
    picker.delegate = picker
    if data.theme.overallDarkAppearance {
        picker.overrideUserInterfaceStyle = .dark
    }
    picker.picked = { url in
        let payload: [String: Any]
        do {
            payload = try AyuGramSettingsBackup.read(url)
        } catch AyuGramSettingsBackupError.newerVersion {
            ayuSettingsAlert(context: context, title: nil, text: i18n("Ayu.Settings.ImportNewer", locale), present: present)
            return
        } catch {
            ayuSettingsAlert(context: context, title: nil, text: i18n("Ayu.Settings.ImportWrong", locale), present: present)
            return
        }
        let summary = AyuGramSettingsBackup.describe(payload)
        var text = i18n("Ayu.Settings.ImportConfirm", locale, "\(summary.settings)", "\(summary.files)")
        if let build = payload["build"] as? String, !build.isEmpty {
            text += "\n\n" + i18n("Ayu.Settings.ImportFrom", locale, build)
        }
        present(textAlertController(context: context, title: i18n("Ayu.Settings.Import", locale), text: text, actions: [
            TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: i18n("Ayu.Settings.ImportApply", locale), action: {
                let applied = AyuGramSettingsBackup.apply(payload)
                var done = i18n("Ayu.Settings.ImportDone", locale, "\(applied.settings)", "\(applied.files)")
                if applied.skippedFiles > 0 {
                    done += "\n" + i18n("Ayu.Settings.ExportSkipped", locale, "\(applied.skippedFiles)")
                }
                present(textAlertController(context: context, title: i18n("Common.RestartRequired", locale), text: done, actions: [
                    TextAlertAction(type: .genericAction, title: i18n("Ayu.Later", locale), action: {}),
                    TextAlertAction(type: .defaultAction, title: i18n("Common.RestartNow", locale), action: {
                        exit(0)
                    })
                ]))
            })
        ]))
    }
    context.sharedContext.mainWindow?.presentNative(picker)
}

func skygramSettingsProfiles(context: AccountContext, present: @escaping (ViewController) -> Void) {
    guard SkygramSettingsProfiles.enabled else { return }
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let ru = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    let sheet = ActionSheetController(presentationData: data)

    func title(_ slot: SkygramSettingsProfiles.Slot) -> String {
        switch slot {
        case .work: return ru ? "Работа" : "Work"
        case .home: return ru ? "Дом" : "Home"
        case .night: return ru ? "Ночь" : "Night"
        }
    }

    var choices: [ActionSheetItem] = [ActionSheetTextItem(title: ru
        ? "Работа включает секунды и выключает виджеты, звук нажатий и анимации. Ночь также скрывает секунды. Дом возвращает виджеты, звук и анимации. Свои варианты можно сохранить ниже."
        : "Work shows seconds and turns off widgets, tap sounds and animations. Night also hides seconds. Home enables widgets, sound and animations. Save your own versions below.")]
    var save: [ActionSheetItem] = [ActionSheetTextItem(title: ru
        ? "Сохранить текущее оформление, звуки, свайпы, виджеты и кнопки в профиль"
        : "Save current appearance, tap sounds, swipes, widgets and buttons to a profile")]

    for slot in SkygramSettingsProfiles.Slot.allCases {
        let saved = SkygramSettingsProfiles.isSaved(slot)
        let label = title(slot)
        choices.append(ActionSheetButtonItem(title: label + (saved ? (ru ? " · свой" : " · custom") : ""), action: { [weak sheet] in
            sheet?.dismissAnimated()
            SkygramSettingsProfiles.apply(slot)
        }))
        save.append(ActionSheetButtonItem(title: label, action: { [weak sheet] in
            sheet?.dismissAnimated()
            var actions = [
                TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .defaultAction, title: ru ? "Сохранить" : "Save", action: { SkygramSettingsProfiles.save(slot) })
            ]
            if saved {
                actions.append(TextAlertAction(type: .destructiveAction, title: ru ? "Сбросить" : "Reset", action: { SkygramSettingsProfiles.reset(slot) }))
            }
            present(textAlertController(context: context, title: label, text: saved
                ? (ru ? "Заменить сохранённые настройки текущими или вернуть исходный профиль?" : "Replace the saved settings with the current ones or reset this preset?")
                : (ru ? "Сохранить текущие настройки в этот профиль?" : "Save the current settings to this profile?"), actions: actions))
        }))
    }
    if SkygramSettingsProfiles.canUndo {
        choices.append(ActionSheetButtonItem(title: ru ? "Отменить последнее переключение" : "Undo last switch", action: { [weak sheet] in
            sheet?.dismissAnimated()
            SkygramSettingsProfiles.undo()
        }))
    }
    sheet.setItemGroups([ActionSheetItemGroup(items: choices), ActionSheetItemGroup(items: save), ActionSheetItemGroup(items: [
        ActionSheetButtonItem(title: data.strings.Common_Cancel, action: { [weak sheet] in sheet?.dismissAnimated() })
    ])])
    present(sheet)
}

func skygramThemeFiles(context: AccountContext, present: @escaping (ViewController) -> Void, applied: @escaping () -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let ru = data.strings.baseLanguageCode.hasPrefix("ru")
    let sheet = ActionSheetController(presentationData: data)
    let defaults = UserDefaults.standard
    func showFileError() {
        ayuSettingsAlert(context: context, title: nil, text: ru ? "Не удалось открыть или сохранить тему NortGram." : "Could not open or save this NortGram theme.", present: present)
    }
    func confirm(_ bytes: Data) {
        guard SkygramSettingsProfiles.validTheme(bytes) else { showFileError(); return }
        present(textAlertController(context: context, title: ru ? "Применить тему?" : "Apply theme?", text: ru ? "Текущий вид можно вернуть в меню тем." : "Restore the previous appearance from the themes menu.", actions: [
            TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {
                SkygramSettingsProfiles.applyTheme(bytes)
                applied()
            })
        ]))
    }
    var items: [ActionSheetItem] = []
    func add(_ name: String, _ action: @escaping () -> Void) {
        items.append(ActionSheetButtonItem(title: name, action: { [weak sheet] in
            sheet?.dismissAnimated()
            action()
        }))
    }
    for slot in 1...3 {
        let key = "skygram.theme.slot.\(slot)"
        let saved = defaults.data(forKey: key)
        if let saved {
            add((ru ? "Применить тему " : "Apply theme ") + String(slot)) { confirm(saved) }
        }
        let title = saved == nil ? (ru ? "Сохранить в слот " : "Save in slot ") : (ru ? "Перезаписать тему " : "Replace theme ")
        add(title + String(slot)) {
            guard let bytes = SkygramSettingsProfiles.themeData() else { showFileError(); return }
            if saved == nil { defaults.set(bytes, forKey: key); return }
            present(textAlertController(context: context, title: nil, text: title + String(slot) + "?", actions: [
                TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: { defaults.set(bytes, forKey: key) })
            ]))
        }
    }
    if let previous = defaults.data(forKey: "skygram.theme.previous") {
        add(ru ? "Вернуть прошлое оформление" : "Restore previous appearance") { confirm(previous) }
    }
    if SkygramSettingsProfiles.transferEnabled {
        add(ru ? "Импорт значков .icons" : "Import .icons") {
            let picker = AyuSettingsDocumentPicker(forOpeningContentTypes: [.data], asCopy: true)
            picker.delegate = picker
            picker.picked = { url in
                guard url.pathExtension.lowercased() == "icons", let file = try? FileHandle(forReadingFrom: url) else { showFileError(); return }
                defer { file.closeFile() }
                if let (name, images) = skygramReadAndroidIcons(url) {
                    let description = ru ? "Поддерживаемых значков: " : "Supported icons: "
                    present(textAlertController(context: context, title: name, text: description + String(images.count), actions: [
                        TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
                        TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {
                            SkygramIconPack.importImages(name: name, images: images)
                            applied()
                        })
                    ]))
                    return
                }
                guard let bytes = try? file.read(upToCount: 32769), let pack = SkygramIconPack.read(bytes),
                      pack.symbols.values.allSatisfy({ UIImage(systemName: $0) != nil }) else {
                    ayuSettingsAlert(context: context, title: nil, text: ru ? "Нужен набор NortGram или exteraGram .icons с поддерживаемыми значками." : "Choose a compatible NortGram or exteraGram .icons file.", present: present)
                    return
                }
                present(textAlertController(context: context, title: pack.name, text: ru ? "Заменить пользовательский набор для меню и музыки?" : "Replace the custom set for menus and music?", actions: [
                    TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
                    TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: { pack.install(); applied() })
                ]))
            }
            context.sharedContext.mainWindow?.presentNative(picker)
        }
        add(ru ? "Экспорт значков .icons" : "Export .icons") {
            guard let bytes = try? JSONEncoder().encode(SkygramIconPack.installed ?? .example), let window = context.sharedContext.mainWindow else { showFileError(); return }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("NortGram-\(UUID().uuidString).icons")
            if let pack = SkygramIconPack.installed, pack.symbols.keys.contains(where: { SkygramIconPack.bitmap($0) != nil }) {
                guard skygramWriteAndroidIcons(pack, to: url) else { showFileError(); return }
            } else {
                do { try bytes.write(to: url, options: .atomic) } catch { showFileError(); return }
            }
            let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            if let view = window.viewController?.view {
                activity.popoverPresentationController?.sourceView = view
                activity.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            }
            activity.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: url) }
            window.presentNative(activity)
        }
        add(ru ? "Экспорт .skytheme" : "Export .skytheme") {
            guard let bytes = SkygramSettingsProfiles.themeData(), let window = context.sharedContext.mainWindow else { showFileError(); return }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("NortGram-\(UUID().uuidString).skytheme")
            do { try bytes.write(to: url, options: .atomic) } catch { showFileError(); return }
            let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            if let view = window.viewController?.view {
                activity.popoverPresentationController?.sourceView = view
                activity.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            }
            activity.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: url) }
            window.presentNative(activity)
        }
        add(ru ? "Импорт .skytheme" : "Import .skytheme") {
            let picker = AyuSettingsDocumentPicker(forOpeningContentTypes: [.data], asCopy: true)
            picker.delegate = picker
            picker.picked = { url in
                guard url.pathExtension.lowercased() == "skytheme",
                      let handle = try? FileHandle(forReadingFrom: url) else { showFileError(); return }
                defer { handle.closeFile() }
                guard let bytes = try? handle.read(upToCount: 32769) else { showFileError(); return }
                confirm(bytes)
            }
            context.sharedContext.mainWindow?.presentNative(picker)
        }
    }
    sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
        ActionSheetButtonItem(title: data.strings.Common_Cancel, action: { [weak sheet] in sheet?.dismissAnimated() })
    ])])
    present(sheet)
}

// Read only explicitly mapped assets from exteraGram metadata. Never unpack arbitrary paths.
private func skygramReadAndroidIcons(_ url: URL) -> (String, [String: Data])? {
    guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 16777216,
          let entries = SSZipArchive.getEntriesForFile(atPath: url.path), entries.count <= 6000 else { return nil }
    var sizes: [String: UInt] = [:]
    for entry in entries {
        guard sizes[entry.path] == nil else { return nil }
        sizes[entry.path] = UInt(entry.uncompressedSize)
    }
    func bytes(_ path: String, limit: Int) -> Data? {
        guard let size = sizes[path], size > 0, size <= UInt(limit) else { return nil }
        let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: target) }
        guard SSZipArchive.extractFileFromArchive(atPath: url.path, filePath: path, toPath: target.path),
              let data = try? Data(contentsOf: target), data.count == Int(size) else { return nil }
        return data
    }
    guard let json = bytes("metadata.json", limit: 524288), let (name, map) = SkygramIconPack.metadata(json) else { return nil }
    var images: [String: Data] = [:]
    let side = CGSize(width: 24, height: 24)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 3
    for (symbol, path) in map {
        guard let data = bytes(path, limit: 131072) else { continue }
        let image: UIImage?
        if path.lowercased().hasSuffix(".svg") {
            guard let xml = String(data: data, encoding: .utf8)?.lowercased(), xml.contains("<svg"),
                  !xml.contains("<!"), !xml.contains("href"), !xml.contains("<image") else { continue }
            image = drawSvgImage(data: data, size: side, backgroundColor: nil, foregroundColor: .black, scale: 3, opaque: false)
        } else {
            guard data.count >= 24, data.prefix(8).elementsEqual([137,80,78,71,13,10,26,10]),
                  data[16..<20].reduce(0, { $0 * 256 + Int($1) }) <= 1024,
                  data[20..<24].reduce(0, { $0 * 256 + Int($1) }) <= 1024 else { continue }
            image = UIImage(data: data)
        }
        guard let image else { continue }
        images[symbol] = UIGraphicsImageRenderer(size: side, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: side))
        }.pngData()
    }
    return images.isEmpty ? nil : (name, images)
}

private func skygramWriteAndroidIcons(_ pack: SkygramIconPack, to url: URL) -> Bool {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    do {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        var assets: [String: String] = [:]
        var paths: [String] = []
        for (key, symbol) in SkygramIconPack.androidSymbols {
            guard let data = SkygramIconPack.bitmap(symbol) else { continue }
            let file = dir.appendingPathComponent(key + ".png")
            try data.write(to: file)
            assets[key] = file.lastPathComponent
            paths.append(file.path)
        }
        let metadata: [String: Any] = ["packName": pack.name, "packId": UUID().uuidString, "icons": assets]
        let json = dir.appendingPathComponent("metadata.json")
        try JSONSerialization.data(withJSONObject: metadata).write(to: json)
        return SSZipArchive.createZipFile(atPath: url.path, withFilesAtPaths: paths + [json.path])
    } catch { return false }
}
