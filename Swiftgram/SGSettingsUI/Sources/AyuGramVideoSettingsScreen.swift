import Foundation
import AVFoundation
import CoreMedia
import CoreVideo
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import ItemListUI
import SGItemListUI
import SGSimpleSettings
import SGStrings

private enum AyuVideoSection: Int32 {
    case camera, round, video
}

private enum AyuVideoToggle: Equatable {
    case alwaysHD
    case roundFromGallery, roundHEVC, bestQuality, highBitrate, roundRearCamera, rememberRoundCamera, overrideStoryCamera, storyFrontCamera, cameraPhotoHD, sendLargePhotos, roundUltraWide, roundKeepZoom, roundBuiltInMicrophone, preferredBuiltInMicrophone, askRoundCamera, standardCameraSettings
}

private enum AyuVideoSlider: Equatable { case cameraJPEG, outgoingPhoto }

private enum AyuVideoPicker: Equatable {
    case cameraControls, roundQuality, roundFrameRate, roundBitrate, roundDesign, backResolution, backFPS, frontResolution, frontFPS
}

private final class AyuVideoArguments {
    let toggle: (AyuVideoToggle, Bool) -> Void
    let pick: (AyuVideoPicker) -> Void
    let jpegQuality: (Int32) -> Void
    let outgoingPhotoQuality: (Int32) -> Void

    init(toggle: @escaping (AyuVideoToggle, Bool) -> Void, pick: @escaping (AyuVideoPicker) -> Void, jpegQuality: @escaping (Int32) -> Void, outgoingPhotoQuality: @escaping (Int32) -> Void) {
        self.toggle = toggle
        self.pick = pick
        self.jpegQuality = jpegQuality
        self.outgoingPhotoQuality = outgoingPhotoQuality
    }
}

private enum AyuVideoEntry: ItemListNodeEntry {
    case header(id: Int, section: AyuVideoSection, text: String)
    case toggle(id: Int, section: AyuVideoSection, key: AyuVideoToggle, symbol: String, color: UIColor, title: String, subtitle: String?, value: Bool, enabled: Bool)
    case picker(id: Int, section: AyuVideoSection, key: AyuVideoPicker, symbol: String, color: UIColor, title: String, label: String, enabled: Bool)
    case slider(id: Int, section: AyuVideoSection, key: AyuVideoSlider, value: Int32)
    case footer(id: Int, section: AyuVideoSection, text: String)

    var section: ItemListSectionId {
        switch self {
        case let .header(_, section, _), let .footer(_, section, _):
            return section.rawValue
        case let .toggle(_, section, _, _, _, _, _, _, _):
            return section.rawValue
        case let .picker(_, section, _, _, _, _, _, _), let .slider(_, section, _, _):
            return section.rawValue
        }
    }

    var stableId: Int {
        switch self {
        case let .header(id, _, _), let .footer(id, _, _):
            return id
        case let .toggle(id, _, _, _, _, _, _, _, _):
            return id
        case let .picker(id, _, _, _, _, _, _, _), let .slider(id, _, _, _):
            return id
        }
    }

    static func ==(lhs: AyuVideoEntry, rhs: AyuVideoEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.header(lid, _, ltext), .header(rid, _, rtext)), let (.footer(lid, _, ltext), .footer(rid, _, rtext)):
            return lid == rid && ltext == rtext
        case let (.toggle(lid, _, _, _, _, ltitle, lsubtitle, lvalue, lenabled), .toggle(rid, _, _, _, _, rtitle, rsubtitle, rvalue, renabled)):
            return lid == rid && ltitle == rtitle && lsubtitle == rsubtitle && lvalue == rvalue && lenabled == renabled
        case let (.slider(lid, _, lkey, lvalue), .slider(rid, _, rkey, rvalue)):
            return lid == rid && lkey == rkey && lvalue == rvalue
        case let (.picker(lid, _, _, _, _, ltitle, llabel, lenabled), .picker(rid, _, _, _, _, rtitle, rlabel, renabled)):
            return lid == rid && ltitle == rtitle && llabel == rlabel && lenabled == renabled
        default:
            return false
        }
    }

    static func <(lhs: AyuVideoEntry, rhs: AyuVideoEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AyuVideoArguments
        switch self {
        case let .header(_, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .toggle(_, _, key, symbol, color, title, subtitle, value, enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, icon: ayuGramRowIcon(symbol, color: color), title: title, text: subtitle, value: value, enabled: enabled, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { value in
                arguments.toggle(key, value)
            })
        case let .picker(_, _, key, symbol, color, title, label, enabled):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: skygramSettingsListStyle, icon: ayuGramRowIcon(symbol, color: color), title: title, enabled: enabled, label: label, sectionId: self.section, style: .blocks, action: {
                if enabled { arguments.pick(key) }
            })
        case let .slider(_, _, key, value):
            return SliderPercentageItem(theme: presentationData.theme, strings: presentationData.strings, value: value, sectionId: self.section, systemStyle: skygramSettingsListStyle, updated: key == .cameraJPEG ? arguments.jpegQuality : arguments.outgoingPhotoQuality)
        case let .footer(_, _, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

private func ayuVideoQualityTitle(_ index: Int32, locale: String) -> String {
    switch index {
    case 1:
        return i18n("Ayu.Video.RoundMax", locale)
    default:
        return i18n("Ayu.Video.RoundStandard", locale)
    }
}

private func ayuVideoBitrateTitle(_ value: Int32, locale: String) -> String {
    if value <= 0 {
        return i18n("Ayu.Video.RoundBitrateAuto", locale)
    }
    if value % 1000 == 0 {
        return "\(value / 1000) " + i18n("Ayu.Video.RoundBitrateUnit", locale)
    }
    return String(format: "%.1f ", Double(value) / 1000.0) + i18n("Ayu.Video.RoundBitrateUnit", locale)
}

private func ayuVideoFrameRateTitle(_ value: Int32) -> String {
    return "\(value) fps"
}

/// Only expose frame rates supported by the wide-angle devices on both sides,
/// because a video message may switch cameras while recording.
private func skygramDiscoverRoundFrameRates() -> [Int32] {
    let positions: [AVCaptureDevice.Position] = [.back, .front]
    let devices = positions.compactMap { AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: $0) }
    guard devices.count == positions.count else { return [] }
    return [Int32(30), Int32(60)].filter { fps in
        devices.allSatisfy { device in
            device.formats.contains { format in
                let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
                let size = (dimensions.width, dimensions.height)
                let validSize: Bool
                switch (device.position, size.0, size.1) {
                case (.back, 1920, 1080), (.back, 1280, 720), (.front, 1920, 1440), (.front, 1280, 960), (_, 640, 480):
                    validSize = true
                case (.front, 1920, 1080), (.front, 1280, 720):
                    validSize = fps > 30
                default:
                    validSize = false
                }
                let pixelFormat = CMFormatDescriptionGetMediaSubType(format.formatDescription)
                let nv12 = pixelFormat == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange || pixelFormat == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
                return validSize && nv12 && format.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= Double(fps) && $0.maxFrameRate >= Double(fps) }
            }
        }
    }
}

private enum SkygramCameraCapabilities {
    static let roundFrameRates = skygramDiscoverRoundFrameRates()
    static let back = skygramDiscoverCameraFormats(position: .back)
    static let front = skygramDiscoverCameraFormats(position: .front)
}

private func skygramRoundFrameRates() -> [Int32] {
    return SkygramCameraCapabilities.roundFrameRates
}

private func skygramCameraFormats(position: AVCaptureDevice.Position) -> [(width: Int32, fps: Int32)] {
    return position == .back ? SkygramCameraCapabilities.back : SkygramCameraCapabilities.front
}

private func skygramDiscoverCameraFormats(position: AVCaptureDevice.Position) -> [(width: Int32, fps: Int32)] {
    let device: AVCaptureDevice?
    if position == .back {
        device = AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back) ?? AVCaptureDevice.default(.builtInDualCamera, for: .video, position: .back) ?? AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back) ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    } else {
        device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
    }
    guard let device else { return [] }
    var result: [(width: Int32, fps: Int32)] = []
    for width: Int32 in [3840, 1920, 1280] {
        for fps: Int32 in [30, 60] {
            let supported = device.formats.contains { format in
                let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
                return format.mediaType == .video && format.value(forKey: "isPhotoFormat") as? Bool != true && dimensions.width == width && dimensions.height == width * 9 / 16 && CMFormatDescriptionGetMediaSubType(format.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange && format.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= Double(fps) && $0.maxFrameRate >= Double(fps) }
            }
            if supported { result.append((width, fps)) }
        }
    }
    return result
}

private func skygramResolutionTitle(_ width: Int32) -> String {
    switch width {
    case 3840: return "4K"
    case 1920: return "1080p"
    case 1280: return "720p"
    default: return "—"
    }
}

private func ayuVideoEntries(data: PresentationData, video: AyuGramVideoSettings) -> [AyuVideoEntry] {
    let locale = data.strings.baseLanguageCode
    func s(_ key: String) -> String {
        return i18n(key, locale)
    }
    var entries: [AyuVideoEntry] = []
    let isRussian = locale.lowercased().hasPrefix("ru")
    entries.append(.header(id: 1, section: .camera, text: isRussian ? "КАМЕРА" : "CAMERA"))
    entries.append(.toggle(id: 2, section: .camera, key: .roundRearCamera, symbol: "camera.rotate.fill", color: AyuGramRowColor.blue, title: isRussian ? "Задняя камера для кружков" : "Rear camera for video messages", subtitle: isRussian ? "Используется, если не выбрана последняя камера." : "Used when no remembered camera is available.", value: SGSimpleSettings.shared.startTelescopeWithRearCam, enabled: true))
    entries.append(.toggle(id: 3, section: .camera, key: .rememberRoundCamera, symbol: "clock.arrow.circlepath", color: AyuGramRowColor.purple, title: isRussian ? "Запоминать камеру кружка" : "Remember video message camera", subtitle: nil, value: video.rememberRoundCamera, enabled: true))
    entries.append(.toggle(id: 7, section: .camera, key: .overrideStoryCamera, symbol: "camera.fill", color: AyuGramRowColor.orange, title: isRussian ? "Камера историй по умолчанию" : "Choose default story camera", subtitle: isRussian ? "Выключено: стандартное поведение приложения." : "When off, the app uses its standard behavior.", value: video.overrideStoryCamera, enabled: true))
    entries.append(.toggle(id: 8, section: .camera, key: .storyFrontCamera, symbol: "person.crop.square", color: AyuGramRowColor.orange, title: isRussian ? "Фронтальная камера историй" : "Front camera for stories", subtitle: isRussian ? "Выключено: задняя камера." : "When off, use the rear camera.", value: video.storyFrontCamera, enabled: video.overrideStoryCamera))
    entries.append(.toggle(id: 13, section: .camera, key: .cameraPhotoHD, symbol: "photo", color: AyuGramRowColor.green, title: isRussian ? "HD для фото по умолчанию" : "HD photos by default", subtitle: isRussian ? "Для камеры чата; можно изменить перед отправкой." : "For the chat camera; can be changed before sending.", value: video.cameraPhotoHD, enabled: true))
    entries.append(.header(id: 14, section: .camera, text: isRussian ? "КАЧЕСТВО JPEG КАМЕРЫ" : "CAMERA JPEG QUALITY"))
    entries.append(.slider(id: 15, section: .camera, key: .cameraJPEG, value: max(1, min(100, video.cameraJPEGQuality))))
    entries.append(.footer(id: 16, section: .camera, text: isRussian ? "Качество исходного фото новой камеры чата; при отправке приложение может перекодировать его." : "Quality of the original photo from the new chat camera; sending may re-encode it."))
    entries.append(.header(id: 17, section: .camera, text: isRussian ? "КАЧЕСТВО ОТПРАВКИ ФОТО" : "SENT PHOTO QUALITY"))
    entries.append(.slider(id: 18, section: .camera, key: .outgoingPhoto, value: SGSimpleSettings.shared.outgoingPhotoQuality))
    entries.append(.footer(id: 19, section: .camera, text: s("Settings.Photo.Quality.Notice")))
    entries.append(.toggle(id: 22, section: .camera, key: .sendLargePhotos, symbol: "photo", color: AyuGramRowColor.green, title: s("Settings.Photo.SendLarge"), subtitle: s("Settings.Photo.SendLarge.Notice"), value: SGSimpleSettings.shared.sendLargePhotos, enabled: true))
    entries.append(.toggle(id: 5, section: .camera, key: .roundKeepZoom, symbol: "magnifyingglass", color: AyuGramRowColor.blue, title: isRussian ? "Сохранять зум кружка" : "Keep video message zoom", subtitle: isRussian ? "При переключении камер масштаб ограничивается возможностями объектива." : "Zoom is clamped to the capabilities of each camera.", value: video.roundKeepZoom, enabled: true))
    entries.append(.toggle(id: 4, section: .camera, key: .askRoundCamera, symbol: "camera.rotate", color: AyuGramRowColor.purple, title: isRussian ? "Спрашивать камеру кружка" : "Choose video message camera", subtitle: isRussian ? "После выбора ещё раз удерживайте кнопку записи." : "After choosing, hold the recording button again.", value: video.askRoundCamera, enabled: true))
    entries.append(.header(id: 29, section: .camera, text: isRussian ? "МИКРОФОН" : "MICROPHONE"))
    entries.append(.toggle(id: 30, section: .camera, key: .roundBuiltInMicrophone, symbol: "mic.fill", color: AyuGramRowColor.orange, title: isRussian ? "Встроенный микрофон для кружков" : "Built-in microphone for video messages", subtitle: isRussian ? "Запись отменяется, если встроенный микрофон недоступен или меняется вход." : "Recording is cancelled if the built-in microphone is unavailable or the input changes.", value: video.roundBuiltInMicrophone, enabled: true))
    entries.append(.toggle(id: 31, section: .camera, key: .preferredBuiltInMicrophone, symbol: "mic", color: AyuGramRowColor.orange, title: isRussian ? "Предпочитать микрофон устройства" : "Prefer the built-in microphone", subtitle: isRussian ? "Для голосовых и видео. При недоступности микрофона или приоритетном системном выборе используется вход iOS. На звонки не влияет." : "For voice messages and videos. Uses the iOS input if unavailable or system selection takes priority. Does not affect calls.", value: SGSimpleSettings.shared.forceBuiltInMic, enabled: true))
    entries.append(.picker(id: 89, section: .camera, key: .cameraControls, symbol: "slider.horizontal.3", color: AyuGramRowColor.gray, title: isRussian ? "Управление камерой" : "Camera controls", label: "", enabled: true))
    entries.append(.header(id: 90, section: .camera, text: isRussian ? "УПРАВЛЕНИЕ КАМЕРОЙ" : "CAMERA CONTROLS"))
    entries.append(.toggle(id: 91, section: .camera, key: .standardCameraSettings, symbol: "gearshape", color: AyuGramRowColor.gray, title: isRussian ? "Стандартные настройки" : "Standard settings", subtitle: isRussian ? "Ручной выбор применяется к видео новой камеры чата после повторного открытия." : "Manual settings apply to video in the new chat camera; reopen the camera to apply.", value: video.standardCameraSettings, enabled: true))
    let backFormats = skygramCameraFormats(position: .back)
    let frontFormats = skygramCameraFormats(position: .front)
    if !backFormats.isEmpty {
        entries.append(.picker(id: 92, section: .camera, key: .backResolution, symbol: "camera.fill", color: AyuGramRowColor.blue, title: isRussian ? "Задняя камера · разрешение" : "Rear camera · resolution", label: backFormats.contains(where: { $0.width == video.backVideoWidth }) ? skygramResolutionTitle(video.backVideoWidth) : "—", enabled: !video.standardCameraSettings))
        entries.append(.picker(id: 93, section: .camera, key: .backFPS, symbol: "camera.fill", color: AyuGramRowColor.blue, title: isRussian ? "Задняя камера · FPS" : "Rear camera · FPS", label: backFormats.contains(where: { $0.width == video.backVideoWidth && $0.fps == video.backVideoFPS }) ? ayuVideoFrameRateTitle(video.backVideoFPS) : "—", enabled: !video.standardCameraSettings && backFormats.contains(where: { $0.width == video.backVideoWidth })))
    }
    if !frontFormats.isEmpty {
        entries.append(.picker(id: 94, section: .camera, key: .frontResolution, symbol: "camera", color: AyuGramRowColor.orange, title: isRussian ? "Фронтальная камера · разрешение" : "Front camera · resolution", label: frontFormats.contains(where: { $0.width == video.frontVideoWidth }) ? skygramResolutionTitle(video.frontVideoWidth) : "—", enabled: !video.standardCameraSettings))
        entries.append(.picker(id: 95, section: .camera, key: .frontFPS, symbol: "camera", color: AyuGramRowColor.orange, title: isRussian ? "Фронтальная камера · FPS" : "Front camera · FPS", label: frontFormats.contains(where: { $0.width == video.frontVideoWidth && $0.fps == video.frontVideoFPS }) ? ayuVideoFrameRateTitle(video.frontVideoFPS) : "—", enabled: !video.standardCameraSettings && frontFormats.contains(where: { $0.width == video.frontVideoWidth })))
    }
    entries.append(.header(id: 100, section: .round, text: s("Ayu.Video.RoundSection")))
    let ultraWide = AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back) ?? AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back)
    if ultraWide != nil {
        entries.append(.toggle(id: 105, section: .round, key: .roundUltraWide, symbol: "0.5.circle", color: AyuGramRowColor.blue, title: isRussian ? "0,5× для кружков" : "0.5× for video messages", subtitle: isRussian ? "Только задняя камера; при недоступности используется обычный объектив." : "Rear camera only; falls back to the normal lens if unavailable.", value: video.roundUltraWide, enabled: true))
    }
    entries.append(.picker(id: 107, section: .round, key: .roundDesign, symbol: "paintpalette.fill", color: AyuGramRowColor.pink, title: s("Ayu.RoundDesign.Title"), label: s("Ayu.RoundDesign.Row"), enabled: true))
    entries.append(.picker(id: 110, section: .round, key: .roundQuality, symbol: "circle.circle.fill", color: AyuGramRowColor.purple, title: s("Ayu.Video.RoundQuality"), label: ayuVideoQualityTitle(video.roundQualityIndex, locale: locale), enabled: true))
    let roundFrameRates = skygramRoundFrameRates()
    let selectedFrameRate = Int32(video.roundFps)
    entries.append(.picker(id: 120, section: .round, key: .roundFrameRate, symbol: "speedometer", color: AyuGramRowColor.orange, title: s("Ayu.Video.RoundFrameRate"), label: roundFrameRates.contains(selectedFrameRate) ? ayuVideoFrameRateTitle(selectedFrameRate) : "—", enabled: !roundFrameRates.isEmpty))
    entries.append(.picker(id: 122, section: .round, key: .roundBitrate, symbol: "gauge", color: AyuGramRowColor.red, title: s("Ayu.Video.RoundBitrate"), label: ayuVideoBitrateTitle(video.roundBitrateOverride == nil ? 0 : video.roundBitrateKbps, locale: locale), enabled: true))
    entries.append(.toggle(id: 124, section: .round, key: .roundHEVC, symbol: "cpu", color: AyuGramRowColor.indigo, title: s("Ayu.Video.RoundHEVC"), subtitle: s("Ayu.Video.RoundHEVCInfo"), value: video.roundHEVC, enabled: true))
    entries.append(.toggle(id: 130, section: .round, key: .roundFromGallery, symbol: "photo.on.rectangle.angled", color: AyuGramRowColor.blue, title: s("Ayu.Video.RoundFromGallery"), subtitle: s("Ayu.Video.RoundFromGalleryInfo"), value: video.roundFromGallery, enabled: true))
    entries.append(.footer(id: 140, section: .round, text: s("Ayu.Video.RoundFooter")))

    entries.append(.header(id: 200, section: .video, text: s("Ayu.Video.VideoSection")))
    entries.append(.toggle(id: 205, section: .video, key: .alwaysHD, symbol: "sparkles.tv", color: AyuGramRowColor.blue, title: isRussian ? "Всегда HD" : "Always HD", subtitle: isRussian ? "Высокое качество фото, видео и кружков, где это поддерживается. Исходное качество и возможности устройства ограничивают результат." : "High quality photos, videos and video messages where supported. Results depend on the source and device.", value: SkygramAlwaysHD.enabled, enabled: true))
    entries.append(.toggle(id: 210, section: .video, key: .bestQuality, symbol: "film.fill", color: AyuGramRowColor.teal, title: s("Ayu.Video.BestQuality"), subtitle: s("Ayu.Video.BestQualityInfo"), value: video.videoBestQuality, enabled: true))
    entries.append(.toggle(id: 220, section: .video, key: .highBitrate, symbol: "waveform.path.ecg", color: AyuGramRowColor.green, title: s("Ayu.Video.HighBitrate"), subtitle: s("Ayu.Video.HighBitrateInfo"), value: video.videoHighBitrate, enabled: true))
    entries.append(.footer(id: 230, section: .video, text: s("Ayu.Video.VideoFooter")))
    return entries.sorted()
}

public func ayuGramVideoSettingsController(context: AccountContext) -> ViewController {
    return ayuVideoSettingsController(context: context, controlsOnly: false)
}

private func ayuVideoSettingsController(context: AccountContext, controlsOnly: Bool, searchID: Int? = nil) -> ViewController {
    var presentController: ((ViewController) -> Void)?
    var pushController: ((ViewController) -> Void)?
    let changes = Signal<Int, NoError> { subscriber in
        subscriber.putNext(0)
        let observer = NotificationCenter.default.addObserver(forName: AyuGramSettings.didChange, object: nil, queue: .main) { _ in
            subscriber.putNext(0)
        }
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    let arguments = AyuVideoArguments(toggle: { key, value in
        if key == .alwaysHD {
            SkygramAlwaysHD.enabled = value
            return
        }
        AyuGramSettings.shared.updateVideo { video in
            switch key {
            case .alwaysHD:
                break
            case .roundRearCamera:
                SGSimpleSettings.shared.startTelescopeWithRearCam = value
            case .rememberRoundCamera:
                video.rememberRoundCamera = value
            case .overrideStoryCamera:
                video.overrideStoryCamera = value
            case .storyFrontCamera:
                video.storyFrontCamera = value
            case .cameraPhotoHD:
                video.cameraPhotoHD = value
            case .sendLargePhotos:
                SGSimpleSettings.shared.sendLargePhotos = value
            case .roundUltraWide:
                video.roundUltraWide = value
            case .roundKeepZoom:
                video.roundKeepZoom = value
            case .roundBuiltInMicrophone:
                video.roundBuiltInMicrophone = value
            case .preferredBuiltInMicrophone:
                SGSimpleSettings.shared.forceBuiltInMic = value
            case .askRoundCamera:
                video.askRoundCamera = value
                if !value { SkygramRoundCameraChoice.nextIsBack = nil }
            case .standardCameraSettings:
                video.standardCameraSettings = value
            case .roundFromGallery:
                video.roundFromGallery = value
            case .roundHEVC:
                video.roundHEVC = value
            case .bestQuality:
                video.videoBestQuality = value
                if value {
                    UserDefaults.standard.set(NSNumber(value: 5), forKey: "TG_preferredVideoPreset_v0")
                }
            case .highBitrate:
                video.videoHighBitrate = value
            }
        }
    }, pick: { key in
        if key == .roundDesign {
            ayuGramPresentRoundDesign(context: context)
            return
        }
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        let video = AyuGramSettings.shared.video
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = []
        switch key {
        case .cameraControls:
            pushController?(ayuVideoSettingsController(context: context, controlsOnly: true))
            return
        case .backResolution, .frontResolution:
            let isBack = key == .backResolution
            let formats = skygramCameraFormats(position: isBack ? .back : .front)
            let currentWidth = isBack ? video.backVideoWidth : video.frontVideoWidth
            let currentFPS = isBack ? video.backVideoFPS : video.frontVideoFPS
            for width: Int32 in [3840, 1920, 1280] where formats.contains(where: { $0.width == width }) {
                items.append(ActionSheetButtonItem(title: (width == currentWidth ? "✓ " : "") + skygramResolutionTitle(width), color: .accent, action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    let fps = formats.contains(where: { $0.width == width && $0.fps == currentFPS }) ? currentFPS : (formats.first(where: { $0.width == width })?.fps ?? 30)
                    AyuGramSettings.shared.updateVideo { settings in
                        if isBack { settings.backVideoWidth = width; settings.backVideoFPS = fps }
                        else { settings.frontVideoWidth = width; settings.frontVideoFPS = fps }
                    }
                }))
            }
        case .backFPS, .frontFPS:
            let isBack = key == .backFPS
            let formats = skygramCameraFormats(position: isBack ? .back : .front)
            let width = isBack ? video.backVideoWidth : video.frontVideoWidth
            let current = isBack ? video.backVideoFPS : video.frontVideoFPS
            for fps: Int32 in [30, 60] where formats.contains(where: { $0.width == width && $0.fps == fps }) {
                items.append(ActionSheetButtonItem(title: (fps == current ? "✓ " : "") + ayuVideoFrameRateTitle(fps), color: .accent, action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    AyuGramSettings.shared.updateVideo { settings in
                        if isBack { settings.backVideoFPS = fps } else { settings.frontVideoFPS = fps }
                    }
                }))
            }
        case .roundQuality:
            for index in 0 ..< Int32(AyuGramVideoSettings.roundSides.count) {
                items.append(ActionSheetButtonItem(title: (index == video.roundQualityIndex ? "✓ " : "") + ayuVideoQualityTitle(index, locale: locale), color: .accent, action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    AyuGramSettings.shared.updateVideo { $0.roundQuality = index }
                }))
            }
        case .roundFrameRate:
            for value in skygramRoundFrameRates() {
                items.append(ActionSheetButtonItem(title: (Double(value) == video.roundFps ? "✓ " : "") + ayuVideoFrameRateTitle(value), color: .accent, action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    AyuGramSettings.shared.updateVideo { $0.roundFrameRate = value }
                }))
            }
        case .roundBitrate:
            let current: Int32 = video.roundBitrateOverride == nil ? 0 : video.roundBitrateKbps
            for value in AyuGramVideoSettings.roundBitrateChoices {
                let category: String
                switch value {
                case 1 ... 800: category = locale.hasPrefix("ru") ? "Низкий · " : "Low · "
                case 801 ... 1200: category = locale.hasPrefix("ru") ? "Средний · " : "Medium · "
                case 1201...: category = locale.hasPrefix("ru") ? "Высокий · " : "High · "
                default: category = ""
                }
                items.append(ActionSheetButtonItem(title: (value == current ? "✓ " : "") + category + ayuVideoBitrateTitle(value, locale: locale), color: .accent, action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    AyuGramSettings.shared.updateVideo { $0.roundBitrateKbps = value }
                }))
            }
        case .roundDesign:
            break
        }
        sheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])
        ])
        presentController?(sheet)
    }, jpegQuality: { value in
        let clamped = max(1, min(100, value))
        if AyuGramSettings.shared.video.cameraJPEGQuality != clamped {
            AyuGramSettings.shared.updateVideo { $0.cameraJPEGQuality = clamped }
        }
    }, outgoingPhotoQuality: { value in
        if SGSimpleSettings.shared.outgoingPhotoQuality != value {
            SGSimpleSettings.shared.outgoingPhotoQuality = value
            NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
        }
    })
    let signal = combineLatest(context.sharedContext.presentationData, changes)
    |> deliverOnMainQueue
    |> map { data, _ -> (ItemListControllerState, (ItemListNodeState, AyuVideoArguments)) in
        let entries = ayuVideoEntries(data: data, video: AyuGramSettings.shared.video).filter { controlsOnly ? (90 ... 95).contains($0.stableId) : !(90 ... 95).contains($0.stableId) }
        let title = controlsOnly ? (data.strings.baseLanguageCode.lowercased().hasPrefix("ru") ? "Управление камерой" : "Camera controls") : i18n("Ayu.Video.Title", data.strings.baseLanguageCode)
        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks, initialScrollToItem: skygramSearchScroll(searchID, ids: entries.map { $0.stableId }), animateChanges: true)
        return (state, (listState, arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    presentController = { [weak controller] next in
        controller?.present(next, in: .window(.root))
    }
    pushController = { [weak controller] next in
        (controller?.navigationController as? NavigationController)?.pushViewController(next)
    }
    return controller
}

func skygramVideoSearch(data: PresentationData) -> [SkygramSearchRow] {
    return ayuVideoEntries(data: data, video: AyuGramSettings.shared.video).compactMap { entry in
        let id = entry.stableId
        let title: String
        var detail = ""
        switch entry {
        case let .toggle(_, _, _, _, _, name, subtitle, _, _):
            title = name
            detail = subtitle ?? ""
        case let .picker(_, _, _, _, _, name, _, _):
            title = name
        case let .header(_, _, name):
            title = name
        default: return nil
        }
        return SkygramSearchRow(title: title, detail: detail) { context in
            ayuVideoSettingsController(context: context, controlsOnly: (90 ... 95).contains(id), searchID: id)
        }
    }
}
