import Foundation
import UIKit
import CoreText
import Display
import SwiftSignalKit
import Postbox
import TelegramCore
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import SaveProgressScreen
import ZipArchive
import SGStrings
import SGSimpleSettings

// Chat export in the WhatsApp (iOS) format that Telegram's own chat importer reads:
// a ZIP with `_chat.txt` and the attachments named the way the importer recognizes them.

/// Files larger than this are left out of the archive.
private let ayuExportMaxFileSize: Int64 = 1024 * 1024 * 1024

private let ayuExportEncryptionNotice = "\u{200E}Messages and calls are end-to-end encrypted. No one outside of this chat, not even WhatsApp, can read or listen to them."

private enum AyuExportMediaKind {
    case photo
    case video
    case sticker
    case voice
    case file(String)
}

private struct AyuExportAttachment {
    let messageId: EngineMessage.Id
    let timestamp: Int32
    let kind: AyuExportMediaKind
    let reference: MediaResourceReference
    let contentType: MediaResourceUserContentType
}

/// The media of a message that goes into the archive, if any.
private func ayuExportAttachment(message: EngineMessage, maximumFileSize: Int64 = ayuExportMaxFileSize) -> AyuExportAttachment? {
    let messageReference = MessageReference(message._asMessage())
    for media in message.media {
        if let image = media as? TelegramMediaImage {
            guard let representation = largestImageRepresentation(image.representations) else {
                continue
            }
            let reference = ImageMediaReference.message(message: messageReference, media: image).resourceReference(representation.resource)
            return AyuExportAttachment(messageId: message.id, timestamp: message.timestamp, kind: .photo, reference: reference, contentType: .image)
        } else if let file = media as? TelegramMediaFile {
            if let size = file.size, size > maximumFileSize {
                continue
            }
            let kind: AyuExportMediaKind
            if file.isSticker {
                // Only static WebP stickers are importable; animated and video stickers are left out.
                guard file.mimeType == "image/webp", !file.isAnimatedSticker, !file.isVideoSticker else {
                    continue
                }
                kind = .sticker
            } else if file.isVoice {
                kind = .voice
            } else if file.isVideo || file.isInstantVideo || file.isAnimated {
                kind = .video
            } else {
                kind = .file(file.fileName ?? "file")
            }
            let reference = FileMediaReference.message(message: messageReference, media: file).resourceReference(file.resource)
            return AyuExportAttachment(messageId: message.id, timestamp: message.timestamp, kind: kind, reference: reference, contentType: MediaResourceUserContentType(file: file))
        }
    }
    return nil
}

/// The path of the complete resource: taken from the media box when it is already there,
/// otherwise (when `fetch` is set) downloaded. Nil when it cannot be had.
private func ayuExportResourcePath(context: AccountContext, peerId: EnginePeer.Id, attachment: AyuExportAttachment, fetch: Bool) -> Signal<String?, NoError> {
    // Kept copies of deleted messages point at AyuGram's own archive file.
    if let local = attachment.reference.resource as? LocalFileReferenceMediaResource {
        return .single(FileManager.default.fileExists(atPath: local.localFilePath) ? local.localFilePath : nil)
    }
    let resource = EngineMediaResource(attachment.reference.resource)
    if let path = context.engine.resources.completedResourcePath(id: resource.id) {
        return .single(path)
    }
    if !fetch {
        return .single(nil)
    }
    return Signal { subscriber in
        let fetchDisposable = context.engine.resources.fetch(reference: attachment.reference, userLocation: .peer(peerId), userContentType: attachment.contentType).startStandalone(error: { _ in
            subscriber.putNext(nil)
            subscriber.putCompletion()
        })
        let dataDisposable = (context.engine.resources.data(resource: resource)
        |> filter { data in
            return data.isComplete
        }
        |> take(1)).startStandalone(next: { data in
            subscriber.putNext(data.path)
            subscriber.putCompletion()
        })
        return ActionDisposable {
            fetchDisposable.dispose()
            dataDisposable.dispose()
        }
    }
}

private func ayuExportDateFormatter(_ format: String) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone.current
    formatter.dateFormat = format
    return formatter
}

private func ayuExportSingleLine(_ text: String) -> String {
    return text.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
}

private func ayuExportSafeFileName(_ name: String) -> String {
    var result = name
    for character in ["/", "\\", ":", "\0", "\r", "\n"] {
        result = result.replacingOccurrences(of: character, with: "_")
    }
    result = result.trimmingCharacters(in: .whitespaces)
    if result.isEmpty || result == "." || result == ".." {
        return "file"
    }
    return result
}

private func skygramWriteExportPDF(path: String, title: String, messages: [SkygramExportMessage]) -> Bool {
    let formatter = ISO8601DateFormatter()
    var lines = [title, ""]
    for message in messages {
        lines.append("\(formatter.string(from: Date(timeIntervalSince1970: TimeInterval(message.timestamp)))) — \(message.author)")
        if !message.text.isEmpty { lines.append(message.text) }
        if let file = message.mediaFile { lines.append("[Attachment: \(file)]") }
        else if message.mediaOmitted { lines.append("[Media unavailable]") }
        lines.append("")
    }
    let string = NSAttributedString(string: lines.joined(separator: "\n"), attributes: [.font: UIFont.systemFont(ofSize: 11.0), .foregroundColor: UIColor.black])
    let framesetter = CTFramesetterCreateWithAttributedString(string as CFAttributedString)
    let bounds = CGRect(x: 0.0, y: 0.0, width: 595.0, height: 842.0)
    let textPath = CGPath(rect: bounds.insetBy(dx: 42.0, dy: 42.0), transform: nil)
    let renderer = UIGraphicsPDFRenderer(bounds: bounds)
    var complete = true
    do {
        try renderer.writePDF(to: URL(fileURLWithPath: path), withActions: { context in
            var offset = 0
            while offset < string.length {
                context.beginPage()
                let cg = context.cgContext
                cg.saveGState()
                cg.textMatrix = .identity
                cg.translateBy(x: 0.0, y: bounds.height)
                cg.scaleBy(x: 1.0, y: -1.0)
                let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: offset, length: 0), textPath, nil)
                CTFrameDraw(frame, cg)
                let length = CTFrameGetVisibleStringRange(frame).length
                cg.restoreGState()
                if length <= 0 { complete = false; break }
                offset += length
            }
        })
        return complete
    } catch {
        return false
    }
}

/// One export run: collects the media, writes `_chat.txt`, zips everything and shows the share
/// sheet. Owned by the progress screen's cancel handler, so dismissing the screen ends it.
private final class AyuExportJob {
    let context: AccountContext
    let peerId: EnginePeer.Id
    let locale: String
    weak var progress: SaveProgressScreen?
    let disposable = MetaDisposable()
    private(set) var isCancelled = false

    init(context: AccountContext, peerId: EnginePeer.Id, progress: SaveProgressScreen) {
        self.context = context
        self.peerId = peerId
        self.locale = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
        self.progress = progress
    }

    deinit {
        self.disposable.dispose()
    }

    func cancel() {
        self.isCancelled = true
        self.disposable.dispose()
    }

    func update(_ text: String, _ value: Float) {
        if !self.isCancelled {
            self.progress?.content = .progress(text, max(0.0, min(1.0, value)))
        }
    }

    func fail(_ text: String) {
        guard !self.isCancelled else {
            return
        }
        self.isCancelled = true
        self.disposable.set(nil)
        self.progress?.dismiss()
        let data = self.context.sharedContext.currentPresentationData.with { $0 }
        self.context.sharedContext.mainWindow?.present(textAlertController(context: self.context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]), on: .root)
    }

    /// Writes the archive from `messages` (any order). `fetchMedia` downloads media that is not in
    /// the media box yet; otherwise only what is already on the device is included.
    func writeArchive(title: String, messages: [EngineMessage], includeMedia: Bool, fetchMedia: Bool, includePortableFormats: Bool = false, since: Int32? = nil, maximumFileSize: Int64 = ayuExportMaxFileSize) {
        let context = self.context
        let _ = (context.engine.data.get(
            TelegramEngine.EngineData.Item.Peer.Peer(id: self.peerId),
            TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId)
        )
        |> deliverOnMainQueue).startStandalone(next: { [weak self] peer, accountPeer in
            guard let self, !self.isCancelled else {
                return
            }
            var isPrivate = false
            if case .user? = peer {
                isPrivate = true
            } else if self.peerId.namespace == Namespaces.Peer.SecretChat {
                isPrivate = true
            } else if peer == nil, self.peerId.namespace == Namespaces.Peer.CloudUser {
                isPrivate = true
            }
            let ownName = ayuExportSingleLine(accountPeer?.debugDisplayTitle ?? "Me")
            var sorted = messages.filter { message in
                return !message.media.contains(where: { $0 is TelegramMediaAction })
            }.sorted(by: { $0.index < $1.index })
            if let since {
                sorted = sorted.filter { $0.timestamp >= since }
            }
            if sorted.isEmpty {
                self.fail(i18n("Ayu.ExportChatEmpty", self.locale))
                return
            }
            let attachments = sorted.compactMap { message in
                return ayuExportAttachment(message: message, maximumFileSize: maximumFileSize)
            }
            self.collectMedia(attachments: includeMedia ? attachments : [], index: 0, fetch: fetchMedia, paths: [:], completion: { [weak self] paths in
                self?.finish(title: title, messages: sorted, isPrivate: isPrivate, ownName: ownName, attachments: attachments, paths: paths, includePortableFormats: includePortableFormats)
            })
        })
    }

    private func collectMedia(attachments: [AyuExportAttachment], index: Int, fetch: Bool, paths: [EngineMessage.Id: String], completion: @escaping ([EngineMessage.Id: String]) -> Void) {
        guard !self.isCancelled else {
            return
        }
        if index >= attachments.count {
            completion(paths)
            return
        }
        self.update(i18n("Ayu.ExportChatDownloading", self.locale, "\(index + 1) / \(attachments.count)"), Float(index) / Float(attachments.count))
        let attachment = attachments[index]
        self.disposable.set((ayuExportResourcePath(context: self.context, peerId: self.peerId, attachment: attachment, fetch: fetch)
        |> take(1)
        |> deliverOnMainQueue).startStrict(next: { [weak self] path in
            guard let self else {
                return
            }
            var paths = paths
            if let path {
                paths[attachment.messageId] = path
            }
            // A cached resource emits synchronously, still inside `disposable.set(...)` above; starting the next
            // step right here would have its subscription replaced and disposed by that outer `set`, stalling the
            // export. Hop to the next run loop turn (this also keeps the stack flat for long media lists).
            Queue.mainQueue().justDispatch({ [weak self] in
                self?.collectMedia(attachments: attachments, index: index + 1, fetch: fetch, paths: paths, completion: completion)
            })
        }))
    }

    private func finish(title: String, messages: [EngineMessage], isPrivate: Bool, ownName: String, attachments: [AyuExportAttachment], paths: [EngineMessage.Id: String], includePortableFormats: Bool) {
        guard !self.isCancelled else {
            return
        }
        self.update(i18n("Ayu.ExportChatSaving", self.locale), 1.0)
        // Ends the last page or media request; it holds the completion that led here.
        self.disposable.set(nil)
        let peerId = self.peerId
        let chatTitle = ayuExportSingleLine(title).isEmpty ? "Chat" : ayuExportSingleLine(title)
        Queue.concurrentDefaultQueue().async { [weak self] in
            let zipPath = ayuExportWriteZip(peerId: peerId, title: chatTitle, messages: messages, isPrivate: isPrivate, ownName: ownName, attachments: attachments, paths: paths, includePortableFormats: includePortableFormats)
            Queue.mainQueue().async {
                guard let self, !self.isCancelled else {
                    if let zipPath {
                        try? FileManager.default.removeItem(atPath: (zipPath as NSString).deletingLastPathComponent)
                    }
                    return
                }
                guard let zipPath else {
                    let data = self.context.sharedContext.currentPresentationData.with { $0 }
                    self.fail(data.strings.ChatImportActivity_ErrorGeneric)
                    return
                }
                self.isCancelled = true
                self.progress?.dismiss()
                ayuExportShare(context: self.context, path: zipPath)
            }
        }
    }
}

/// Writes `_chat.txt` and the attachments into a new temporary folder and zips them as
/// `WhatsApp Chat - <title>.zip` next to it. Returns the archive's path.
private func ayuExportWriteZip(peerId: EnginePeer.Id, title: String, messages: [EngineMessage], isPrivate: Bool, ownName: String, attachments: [AyuExportAttachment], paths: [EngineMessage.Id: String], includePortableFormats: Bool) -> String? {
    let fileManager = FileManager.default
    let root = NSTemporaryDirectory() + "ayu-export-\(Int64.random(in: 1 ... Int64.max))"
    let contentsPath = root + "/contents"
    do {
        try fileManager.createDirectory(atPath: contentsPath, withIntermediateDirectories: true, attributes: nil)
    } catch {
        return nil
    }

    let lineDate = ayuExportDateFormatter("dd.MM.yy, HH:mm:ss")
    let fileDate = ayuExportDateFormatter("yyyy-MM-dd-HH-mm-ss")
    func date(_ timestamp: Int32) -> String {
        return lineDate.string(from: Date(timeIntervalSince1970: TimeInterval(timestamp)))
    }

    var kinds: [EngineMessage.Id: AyuExportMediaKind] = [:]
    var filePaths: [String] = []
    var fileNames: [EngineMessage.Id: String] = [:]
    var counter = 0
    for attachment in attachments {
        kinds[attachment.messageId] = attachment.kind
        guard let sourcePath = paths[attachment.messageId] else {
            continue
        }
        counter += 1
        let counterString = "\(counter)"
        let number = String(repeating: "0", count: max(0, 8 - counterString.count)) + counterString
        let stamp = fileDate.string(from: Date(timeIntervalSince1970: TimeInterval(attachment.timestamp)))
        let name: String
        switch attachment.kind {
        case .photo:
            name = "\(number)-PHOTO-\(stamp).jpg"
        case .video:
            name = "\(number)-VIDEO-\(stamp).mp4"
        case .sticker:
            name = "\(number)-STICKER-\(stamp).webp"
        case .voice:
            name = "\(number)-AUDIO-\(stamp).opus"
        case let .file(fileName):
            name = "\(number)-\(ayuExportSafeFileName(fileName))"
        }
        let targetPath = contentsPath + "/" + name
        // A hard link avoids copying large media; it fails across volumes, so copy then.
        if (try? fileManager.linkItem(atPath: sourcePath, toPath: targetPath)) == nil {
            if (try? fileManager.copyItem(atPath: sourcePath, toPath: targetPath)) == nil {
                continue
            }
        }
        filePaths.append(targetPath)
        fileNames[attachment.messageId] = name
    }

    var lines: [String] = []
    var portableMessages: [SkygramExportMessage] = []
    let firstTimestamp = messages.first?.timestamp ?? Int32(Date().timeIntervalSince1970)
    if !includePortableFormats {
        lines.append("[\(date(firstTimestamp))] \(title): \(ayuExportEncryptionNotice)")
        if !isPrivate {
            lines.append("[\(date(firstTimestamp))] \(title): \u{200E}\(ownName) created group “\(title)”")
        }
    }
    for message in messages {
        let author: String
        if !message.flags.contains(.Incoming) {
            author = ownName
        } else if isPrivate {
            author = title
        } else if let peer = message.author, peer.id != peerId {
            author = ayuExportSingleLine(peer.debugDisplayTitle)
        } else {
            author = title
        }
        let prefix = "[\(date(message.timestamp))] \(author.isEmpty ? title : author): "
        if let name = fileNames[message.id] {
            lines.append(prefix + "\u{200E}<attached: \(name)>")
        }
        var text = message.text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if fileNames[message.id] == nil, let kind = kinds[message.id] {
            // As WhatsApp writes media it left out of an export.
            let omitted: String
            switch kind {
            case .photo:
                omitted = "image omitted"
            case .video:
                omitted = "video omitted"
            case .sticker:
                omitted = "sticker omitted"
            case .voice:
                omitted = "audio omitted"
            case .file:
                omitted = "document omitted"
            }
            lines.append(prefix + "\u{200E}" + omitted)
        } else if text.isEmpty, fileNames[message.id] == nil {
            for media in message.media {
                if let map = media as? TelegramMediaMap {
                    text = "\u{200E}Location: https://maps.google.com/?q=\(map.latitude),\(map.longitude)"
                    break
                }
            }
        }
        if !text.isEmpty {
            lines.append(prefix + text)
        }
        if includePortableFormats {
            let hasFileMedia = message.media.contains { $0 is TelegramMediaImage || $0 is TelegramMediaFile }
            var fromId: String?
            if let peer = message.author {
                switch peer.id.namespace {
                case Namespaces.Peer.CloudUser:
                    fromId = "user\(peer.id.id._internalGetInt64Value())"
                case Namespaces.Peer.CloudChannel:
                    fromId = "channel\(peer.id.id._internalGetInt64Value())"
                case Namespaces.Peer.CloudGroup:
                    fromId = "chat\(peer.id.id._internalGetInt64Value())"
                default:
                    fromId = "user\(peer.id.id._internalGetInt64Value())"
                }
            }
            portableMessages.append(SkygramExportMessage(id: message.id.id, timestamp: message.timestamp, author: author.isEmpty ? title : author, text: message.text, mediaFile: fileNames[message.id], mediaOmitted: hasFileMedia && fileNames[message.id] == nil, isOutgoing: !message.flags.contains(.Incoming), fromId: fromId))
        }
    }

    let chatPath = contentsPath + "/_chat.txt"
    guard let chatData = (lines.joined(separator: "\n") + "\n").data(using: .utf8), (try? chatData.write(to: URL(fileURLWithPath: chatPath))) != nil else {
        try? fileManager.removeItem(atPath: root)
        return nil
    }

    var archivePaths = [chatPath] + filePaths
    if includePortableFormats {
        let jsonPath = contentsPath + "/result.json"
        let htmlPath = contentsPath + "/messages.html"
        let pdfPath = contentsPath + "/messages.pdf"
        guard let json = try? SkygramChatExportFormats.desktopJSON(title: title, chatId: peerId.id._internalGetInt64Value(), isPrivate: isPrivate, ownName: ownName, messages: portableMessages),
              (try? json.write(to: URL(fileURLWithPath: jsonPath))) != nil,
              (try? SkygramChatExportFormats.desktopHTML(title: title, messages: portableMessages).write(toFile: htmlPath, atomically: true, encoding: .utf8)) != nil,
              skygramWriteExportPDF(path: pdfPath, title: title, messages: portableMessages) else {
            try? fileManager.removeItem(atPath: root)
            return nil
        }
        archivePaths.append(contentsOf: [jsonPath, htmlPath, pdfPath])
    }
    let zipPath = root + "/\(includePortableFormats ? "NortGram Chat" : "WhatsApp Chat") - \(ayuExportSafeFileName(title)).zip"
    let created = SSZipArchive.createZipFile(atPath: zipPath, withFilesAtPaths: archivePaths)
    try? fileManager.removeItem(atPath: contentsPath)
    if !created {
        try? fileManager.removeItem(atPath: root)
        return nil
    }
    return zipPath
}

private func ayuExportShare(context: AccountContext, path: String) {
    let folder = (path as NSString).deletingLastPathComponent
    let activity = UIActivityViewController(activityItems: [URL(fileURLWithPath: path)], applicationActivities: nil)
    activity.completionWithItemsHandler = { _, _, _, _ in
        try? FileManager.default.removeItem(atPath: folder)
    }
    guard let window = context.sharedContext.mainWindow else {
        try? FileManager.default.removeItem(atPath: folder)
        return
    }
    if let view = window.viewController?.view {
        activity.popoverPresentationController?.sourceView = view
        activity.popoverPresentationController?.sourceRect = CGRect(origin: CGPoint(x: view.bounds.midX, y: view.bounds.midY), size: CGSize(width: 1.0, height: 1.0))
    }
    window.presentNative(activity)
}

private func ayuExportProgressScreen(context: AccountContext, peerId: EnginePeer.Id, text: String, present: (ViewController) -> Void) -> AyuExportJob {
    let screen = SaveProgressScreen(context: context, content: .progress(text, 0.0))
    let job = AyuExportJob(context: context, peerId: peerId, progress: screen)
    // The screen owns the job: cancelling or dismissing it ends the export.
    screen.cancelled = {
        job.cancel()
    }
    present(screen)
    return job
}

/// Writes `messages` of the chat as a Telegram-importable archive and shows the share sheet.
/// Media is taken from the media box when already downloaded; with `fetchMedia` missing media
/// is downloaded first. Media that cannot be had is left out.
func ayuGramExportChatArchive(context: AccountContext, peerId: EnginePeer.Id, title: String, messages: [EngineMessage], includeMedia: Bool = true, fetchMedia: Bool = false, present: @escaping (ViewController) -> Void) {
    let locale = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
    let job = ayuExportProgressScreen(context: context, peerId: peerId, text: i18n("Ayu.ExportChatSaving", locale), present: present)
    job.writeArchive(title: title, messages: messages, includeMedia: includeMedia, fetchMedia: fetchMedia)
}

/// Loads the chat's whole history from the server (not only what is cached), then exports it
/// with `ayuGramExportChatArchive`. Asks first whether to include media.
public func ayuGramExportChat(context: AccountContext, peerId: EnginePeer.Id, title: String? = nil, present: @escaping (ViewController) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let locale = data.strings.baseLanguageCode
    let providedTitle = title
    let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    let start: (Bool, Int64, Int32?) -> Void = { includeMedia, maximumFileSize, since in
        let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
        |> deliverOnMainQueue).startStandalone(next: { peer in
            let title = providedTitle ?? peer?.debugDisplayTitle ?? ""
            let job = ayuExportProgressScreen(context: context, peerId: peerId, text: i18n("Ayu.ExportChatLoading", locale, "0"), present: present)
            if peerId.namespace == Namespaces.Peer.SecretChat {
                let _ = (context.engine.ayuGramLocalChatMessages(peerId: peerId)
                |> deliverOnMainQueue).startStandalone(next: { [weak job] messages in
                    job?.writeArchive(title: title, messages: messages, includeMedia: includeMedia, fetchMedia: true, includePortableFormats: true, since: since, maximumFileSize: maximumFileSize)
                })
                return
            }
            ayuExportLoadHistory(job: job, offsetId: 0, since: since, loaded: [], completion: { [weak job] messages in
                // Deleted messages AyuGram kept are gone from the server; they come from the device.
                let _ = (context.engine.ayuGramDeletedChatMessages(peerId: peerId)
                |> deliverOnMainQueue).startStandalone(next: { kept in
                    let serverIds = Set(messages.map { $0.id })
                    job?.writeArchive(title: title, messages: messages + kept.filter { !serverIds.contains($0.id) }, includeMedia: includeMedia, fetchMedia: true, includePortableFormats: true, since: since, maximumFileSize: maximumFileSize)
                })
            })
        })
    }
    let choosePeriod: (Bool, Int64) -> Void = { includeMedia, maximumFileSize in
        let now = Int32(Date().timeIntervalSince1970)
        let options: [(String, Int32?)] = [
            (russian ? "Всё время" : "All time", nil),
            (russian ? "Последние 30 дней" : "Last 30 days", now - 30 * 86400),
            (russian ? "Последние 7 дней" : "Last 7 days", now - 7 * 86400)
        ]
        var actions: [TextAlertAction] = options.map { option in
            return TextAlertAction(type: .genericAction, title: option.0, action: {
                start(includeMedia, maximumFileSize, option.1)
            })
        }
        actions.append(TextAlertAction(type: .defaultAction, title: data.strings.Common_Cancel, action: {}))
        present(textAlertController(context: context, title: russian ? "Период" : "Period", text: "", actions: actions, actionLayout: .vertical))
    }
    present(textAlertController(context: context, title: i18n("Ayu.ExportChat", locale), text: i18n("Ayu.ExportChatMedia", locale), actions: [
        TextAlertAction(type: .defaultAction, title: i18n("Ayu.ExportChatWithMedia", locale), action: {
            choosePeriod(true, ayuExportMaxFileSize)
        }),
        TextAlertAction(type: .genericAction, title: russian ? "Медиа до 100 МБ" : "Media under 100 MB", action: {
            choosePeriod(true, 100 * 1024 * 1024)
        }),
        TextAlertAction(type: .genericAction, title: i18n("Ayu.ExportChatTextOnly", locale), action: {
            choosePeriod(false, ayuExportMaxFileSize)
        }),
        TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {})
    ], actionLayout: .vertical))
}

/// Pages the history newest to oldest until the server returns an empty page,
/// or, for a period export, until the pages reach messages older than `since`.
private func ayuExportLoadHistory(job: AyuExportJob, offsetId: Int32, since: Int32?, loaded: [EngineMessage], completion: @escaping ([EngineMessage]) -> Void) {
    guard !job.isCancelled else {
        return
    }
    job.disposable.set((job.context.engine.messages.ayuExportHistoryPage(peerId: job.peerId, offsetId: offsetId)
    |> deliverOnMainQueue).startStrict(next: { [weak job] result in
        guard let job, !job.isCancelled else {
            return
        }
        guard let result else {
            let data = job.context.sharedContext.currentPresentationData.with { $0 }
            job.fail(data.strings.ChatImportActivity_ErrorGeneric)
            return
        }
        let messages = loaded + result.messages
        guard let oldest = result.messages.last, offsetId == 0 || oldest.id.id < offsetId, oldest.id.id > 1 else {
            completion(messages)
            return
        }
        if let since, result.messages.contains(where: { $0.timestamp < since }) {
            completion(messages)
            return
        }
        let total = max(result.totalCount, messages.count)
        job.update(i18n("Ayu.ExportChatLoading", job.locale, "\(messages.count) / \(total)"), Float(messages.count) / Float(max(total, 1)))
        ayuExportLoadHistory(job: job, offsetId: oldest.id.id, since: since, loaded: messages, completion: completion)
    }))
}

func skygramAccountArchive(context: AccountContext, present: @escaping (ViewController) -> Void) {
    let strings = context.sharedContext.currentPresentationData.with { $0 }.strings
    let ru = strings.baseLanguageCode.hasPrefix("ru")
    let title = ru ? "Экспорт аккаунта" : "Account export"
    let notice = ru
        ? "ZIP без пароля содержит тексты облачных чатов, контакты, данные профиля, список устройств и сайтов, архив историй и фото профиля. Скрытые, заблокированные и секретные чаты исключены. Вложения переписок не входят. Сохраните архив в безопасном месте."
        : "The unencrypted ZIP includes cloud chat text, contacts, profile details, device and website lists, archived stories and profile pictures. Hidden, locked and secret chats and chat attachments are excluded. Keep the archive safe."
    present(textAlertController(context: context, title: title, text: notice, actions: [
        TextAlertAction(type: .genericAction, title: strings.Common_Cancel, action: {}),
        TextAlertAction(type: .defaultAction, title: ru ? "Собрать ZIP" : "Create ZIP", action: {
            let job = ayuExportProgressScreen(context: context, peerId: context.account.peerId, text: title, present: present)
            let export = SkygramAccountExport(job: job, ru: ru)
            job.progress?.cancelled = { export.job.cancel() }
            export.start()
        })
    ]))
}

private final class SkygramAccountExport {
    let job: AyuExportJob
    private let ru: Bool
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NortGram-Account-" + UUID().uuidString)
    private var shared = false
    private var files: [String] = []
    private var peers: [EnginePeer] = []
    private var seen = Set<EnginePeer.Id>()
    private var failures: [String] = []
    private var included = Set<Int64>()
    private var active: ActiveSessionsContext?
    private var websites: WebSessionsContext?
    private var context: AccountContext { job.context }
    private var account: Int64 { context.account.id.int64 }
    private var excluded: Set<Int64> {
        SkygramLocalFolders.protectedPeers(account: account).union(SkygramChatLock.lockedPeers(account: account)).union(AyuGramHiddenChats.shared.hiddenPeerIds)
    }

    init(job: AyuExportJob, ru: Bool) { self.job = job; self.ru = ru }
    deinit {
        if !shared { try? FileManager.default.removeItem(at: directory) }
    }

    private func fail() {
        job.fail(ru ? "Экспорт не завершён. Проверьте подключение и свободное место." : "Export failed. Check connectivity and free space.")
    }

    private func write(_ value: Any, _ name: String) -> Bool {
        guard !job.isCancelled else { return false }
        do {
            let url = directory.appendingPathComponent(name + ".json")
            try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]).write(to: url, options: [.atomic, .completeFileProtection])
            files.append(url.path)
            return true
        } catch { fail(); return false }
    }

    func start() {
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.protectionKey: FileProtectionType.complete]) }
        catch { fail(); return }
        let active = context.engine.privacy.activeSessions()
        let websites = context.engine.privacy.webSessions()
        self.active = active
        self.websites = websites
        let accounts = active.state |> filter { !$0.isLoadingMore && !$0.sessions.isEmpty } |> take(1)
        Queue.mainQueue().after(40) { [weak self] in
            if let self, self.active != nil && !self.job.isCancelled { self.fail() }
        }
        let web = websites.state |> filter { !$0.isLoadingMore } |> take(1)
        job.disposable.set((combineLatest(accounts, web, context.engine.messages.skygramExportContacts(), context.engine.peers.recentPeers() |> take(1))
        |> take(1) |> deliverOnMainQueue).startStrict(next: { [weak self] devices, sites, contacts, frequent in
            guard let self, !self.job.isCancelled else { return }
            self.active = nil
            self.websites = nil
            let blocked = self.excluded
            let devicesList: [[String: Any]] = devices.sessions.map { ["device": $0.deviceModel, "platform": $0.platform, "app": $0.appName, "version": $0.appVersion, "last_active": $0.activityDate, "current": $0.isCurrent] }
            let sitesList: [[String: Any]] = sites.sessions.map { ["domain": $0.domain, "browser": $0.browser, "platform": $0.platform, "last_active": $0.dateActive] }
            var people: [[String: Any]] = []
            for user in contacts {
                let id = user.id.toInt64()
                let own = user.id == self.context.account.peerId
                if !own && (blocked.contains(id) || AyuGramHiddenChats.shared.phraseId(for: id) != nil) { continue }
                let row: [String: Any] = ["id": String(id), "first_name": user.firstName ?? "", "last_name": user.lastName ?? "", "phone": user.phone ?? "", "username": user.username ?? ""]
                if own {
                    guard self.write(row, "profile") else { return }
                } else { people.append(row); self.included.insert(id) }
            }
            var recent: [String] = []
            if case let .peers(list) = frequent {
                for peer in list {
                    let id = peer.id.toInt64()
                    if blocked.contains(id) || AyuGramHiddenChats.shared.phraseId(for: id) != nil { continue }
                    self.included.insert(id)
                    recent.append(String(id))
                }
            }
            guard self.write(devicesList, "devices"), self.write(sitesList, "websites"), self.write(people, "contacts"), self.write(recent, "frequent") else { return }
            self.dialogs(false, nil)
        }))
    }

    private func dialogs(_ archive: Bool, _ cursor: SkygramDialogCursor?) {
        job.update(ru ? "Получение списка чатов" : "Loading conversations", 0.02)
        job.disposable.set((context.engine.messages.skygramExportDialogs(archive: archive, cursor: cursor) |> timeout(60, queue: .mainQueue(), alternate: .single(nil)) |> deliverOnMainQueue).startStrict(next: { [weak self] response in
            guard let self, !self.job.isCancelled else { return }
            guard let (list, next, incomplete) = response else { self.fail(); return }
            let blocked = self.excluded
            for peer in list where self.seen.insert(peer.id).inserted {
                let id = peer.id.toInt64()
                if !blocked.contains(id) && AyuGramHiddenChats.shared.phraseId(for: id) == nil { self.peers.append(peer) }
            }
            if incomplete { self.fail(); return }
            if let next { self.dialogs(archive, next) }
            else if !archive { self.dialogs(true, nil) }
            else { self.history(0, 0) }
        }))
    }

    private func history(_ index: Int, _ offset: Int32) {
        guard !job.isCancelled else { return }
        guard peers.indices.contains(index) else { photos(); return }
        let peer = peers[index]
        let id = peer.id.toInt64()
        guard !excluded.contains(id), AyuGramHiddenChats.shared.phraseId(for: id) == nil else { fail(); return }
        included.insert(id)
        job.update((ru ? "Чаты " : "Chats ") + "\(index + 1)/\(peers.count)", 0.05 + 0.8 * Float(index) / Float(peers.count))
        job.disposable.set((context.engine.messages.ayuExportHistoryPage(peerId: peer.id, offsetId: offset, exportPeer: peer) |> timeout(60, queue: .mainQueue(), alternate: .single(nil)) |> deliverOnMainQueue).startStrict(next: { [weak self] result in
            guard let self, !self.job.isCancelled else { return }
            guard let result else {
                self.failures.append("chat-\(id)-\(offset)")
                self.history(index + 1, 0)
                return
            }
            let rows: [[String: Any]] = result.messages.compactMap { message in
                let raw = message._asMessage()
                guard !raw.flags.contains(.CopyProtected), !raw.isCopyProtected(), !raw.containsSecretMedia, raw.minAutoremoveOrClearTimeout == nil else { return nil }
                return ["id": message.id.id, "date": message.timestamp, "from": message.author?.debugDisplayTitle ?? "", "text": message.text, "has_media": !message.media.isEmpty]
            }
            if !rows.isEmpty || offset == 0 {
                guard self.write(["chat": peer.debugDisplayTitle, "peer_id": String(id), "messages": rows] as [String: Any], "chat-\(id)-\(offset)") else { return }
            }
            if let next = result.messages.last?.id.id, next > 1, offset == 0 || next < offset { self.history(index, next) }
            else { self.history(index + 1, 0) }
        }))
    }

    private func photos() {
        job.update(ru ? "Фотографии профиля" : "Profile photos", 0.86)
        job.disposable.set((context.engine.peers.requestPeerPhotos(peerId: context.account.peerId) |> take(1) |> deliverOnMainQueue).startStrict(next: { [weak self] photos in
            guard let self, !self.job.isCancelled else { return }
            if let total = photos.first?.totalCount, total > photos.count { self.failures.append("avatars: \(photos.count)/\(total)") }
            let list: [(String, Media)] = photos.enumerated().map { ("avatar-\($0.offset)-\($0.element.date)", $0.element.image) }
            self.fetch(list, 0) { [weak self] in self?.stories(0) }
        }))
    }

    private func stories(_ offset: Int32) {
        job.update(ru ? "Архив историй" : "Archived stories", 0.91)
        job.disposable.set((context.engine.messages.skygramExportStories(offset: offset) |> timeout(60, queue: .mainQueue(), alternate: .single(nil)) |> deliverOnMainQueue).startStrict(next: { [weak self] result in
            guard let self, !self.job.isCancelled else { return }
            guard let (stories, next) = result else { self.failures.append("stories"); self.finish(); return }
            let rows: [[String: Any]] = stories.map { ["id": $0.0, "date": $0.1, "caption": $0.2] }
            guard self.write(rows, "stories-\(offset)") else { return }
            let list: [(String, Media)] = stories.compactMap { story in story.3.map { ("story-\(story.0)", $0) } }
            self.fetch(list, 0) { [weak self] in
                if let next, next > 0, offset == 0 || next < offset { self?.stories(next) }
                else { self?.finish() }
            }
        }))
    }

    private func fetch(_ list: [(String, Media)], _ index: Int, done: @escaping () -> Void) {
        guard !job.isCancelled else { return }
        guard list.indices.contains(index) else { done(); return }
        let (name, media) = list[index]
        let reference: MediaResourceReference
        let ext: String
        if let image = media as? TelegramMediaImage, let rep = largestImageRepresentation(image.representations) {
            reference = ImageMediaReference.standalone(media: image).resourceReference(rep.resource)
            ext = ".jpg"
        } else if let file = media as? TelegramMediaFile {
            reference = FileMediaReference.standalone(media: file).resourceReference(file.resource)
            ext = ".mp4"
        } else { failures.append(name); fetch(list, index + 1, done: done); return }
        let own = context.account.peerId
        let attachment = AyuExportAttachment(messageId: EngineMessage.Id(peerId: own, namespace: Namespaces.Message.Cloud, id: 0), timestamp: 0, kind: .photo, reference: reference, contentType: name.hasPrefix("story") ? .story : .avatar)
        job.disposable.set((ayuExportResourcePath(context: context, peerId: own, attachment: attachment, fetch: true)
        |> timeout(120, queue: .mainQueue(), alternate: .single(nil)) |> take(1) |> deliverOnMainQueue).startStrict(next: { [weak self] path in
            guard let self, !self.job.isCancelled else { return }
            let target = self.directory.appendingPathComponent(name + ext)
            if let path {
                do { try FileManager.default.copyItem(atPath: path, toPath: target.path); self.files.append(target.path) }
                catch { self.failures.append(name) }
            } else { self.failures.append(name) }
            Queue.mainQueue().async { [weak self] in self?.fetch(list, index + 1, done: done) }
        }))
    }

    private func finish() {
        guard write(["unavailable": failures, "chats": peers.count, "format": "Skygram/1"] as [String: Any], "manifest") else { return }
        job.update(ru ? "Сжатие архива" : "Compressing archive", 0.98)
        let output = directory.appendingPathComponent(failures.isEmpty ? "Skygram.zip" : "NortGram-partial.zip")
        let paths = files
        DispatchQueue.global(qos: .utility).async { [self] in
            let success = SSZipArchive.createZipFile(atPath: output.path, withFilesAtPaths: paths)
            Queue.mainQueue().async {
                guard !self.job.isCancelled else { return }
                guard success, self.included.isDisjoint(with: self.excluded),
                      !self.included.contains(where: { AyuGramHiddenChats.shared.phraseId(for: $0) != nil }) else { self.fail(); return }
                self.shared = true
                self.job.progress?.dismiss()
                ayuExportShare(context: self.context, path: output.path)
            }
        }
    }
}
