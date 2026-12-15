import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils

private struct SkygramImageExportMessage {
    let id: Int32
    let text: String
    let author: String
    let timestamp: Int32
    let isOutgoing: Bool
    let hasMedia: Bool
}

private enum SkygramImageRenderer {
    static let maximumHeight: CGFloat = 12000.0

    static func render(messages: [SkygramImageExportMessage], showText: Bool, showDates: Bool, russian: Bool) -> UIImage? {
        guard !messages.isEmpty else { return nil }
        let width: CGFloat = 1080.0
        let horizontalInset: CGFloat = 40.0
        let maximumBubbleWidth: CGFloat = 780.0
        let textFont = UIFont.systemFont(ofSize: 34.0, weight: .regular)
        let dateFont = UIFont.systemFont(ofSize: 24.0, weight: .regular)
        let authorFont = UIFont.systemFont(ofSize: 26.0, weight: .semibold)
        let bubblePadding: CGFloat = 26.0
        let verticalGap: CGFloat = 18.0
        let formatter = DateFormatter()
        formatter.dateFormat = "dd.MM.yyyy HH:mm"
        let placeholder = russian ? "[медиа]" : "[media]"

        struct Row {
            let text: NSAttributedString?
            let author: NSAttributedString?
            let date: NSAttributedString?
            let textHeight: CGFloat
            let width: CGFloat
            let outgoing: Bool
        }

        var rows: [Row] = []
        for message in messages {
            let body: String
            if !message.text.isEmpty {
                body = message.text
            } else if message.hasMedia {
                body = placeholder
            } else {
                continue
            }
            var text: NSAttributedString?
            var textHeight: CGFloat = 0.0
            if showText {
                let attributed = NSAttributedString(string: body, attributes: [.font: textFont, .foregroundColor: UIColor.white])
                let bounding = attributed.boundingRect(with: CGSize(width: maximumBubbleWidth - bubblePadding * 2.0, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                text = attributed
                textHeight = ceil(bounding.height)
            }
            let author: NSAttributedString? = message.isOutgoing ? nil : NSAttributedString(string: message.author, attributes: [.font: authorFont, .foregroundColor: UIColor(white: 0.62, alpha: 1.0)])
            let date: NSAttributedString? = showDates ? NSAttributedString(string: formatter.string(from: Date(timeIntervalSince1970: TimeInterval(message.timestamp))), attributes: [.font: dateFont, .foregroundColor: UIColor(white: 0.6, alpha: 1.0)]) : nil
            let textWidth = text.map { min(maximumBubbleWidth - bubblePadding * 2.0, ceil($0.boundingRect(with: CGSize(width: maximumBubbleWidth - bubblePadding * 2.0, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).width)) } ?? 0.0
            let dateWidth = date.map { ceil($0.size().width) } ?? 0.0
            let bubbleWidth = min(maximumBubbleWidth, max(160.0, max(textWidth, dateWidth, ceil(author?.size().width ?? 0)) + bubblePadding * 2.0))
            rows.append(Row(text: text, author: author, date: date, textHeight: textHeight, width: bubbleWidth, outgoing: message.isOutgoing))
        }
        guard !rows.isEmpty else { return nil }

        var heights: [CGFloat] = []
        for row in rows {
            var height = bubblePadding * 2.0
            if let author = row.author {
                height += ceil(author.size().height) + 6.0
            }
            height += row.textHeight
            if let date = row.date {
                height += ceil(date.size().height) + 8.0
            }
            if row.textHeight == 0.0 && row.date == nil && row.author == nil {
                height = bubblePadding * 2.0 + 34.0
            }
            heights.append(height)
        }
        let contentHeight = heights.reduce(0.0, +) + verticalGap * CGFloat(max(0, rows.count - 1))
        // Past this height the PNG would be clipped; refuse instead of silently dropping selected messages.
        guard contentHeight + horizontalInset * 2.0 <= SkygramImageRenderer.maximumHeight else { return nil }
        let height = contentHeight + horizontalInset * 2.0

        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: max(1.0, height)), format: format)
        return renderer.image { context in
            UIColor(red: 0.055, green: 0.055, blue: 0.063, alpha: 1.0).setFill()
            context.fill(CGRect(x: 0.0, y: 0.0, width: width, height: max(1.0, height)))
            var y = horizontalInset
            for (index, row) in rows.enumerated() {
                let bubbleHeight = heights[index]
                let x = row.outgoing ? width - horizontalInset - row.width : horizontalInset + 60
                let rect = CGRect(x: x, y: y, width: row.width, height: bubbleHeight)
                let path = UIBezierPath(roundedRect: rect, cornerRadius: 26.0)
                (row.outgoing ? UIColor(red: 0.17, green: 0.32, blue: 0.47, alpha: 1.0) : UIColor(white: 0.13, alpha: 1.0)).setFill()
                path.fill()
                var cursor = y + bubblePadding
                if let author = row.author {
                    author.draw(with: CGRect(x: rect.minX + bubblePadding, y: cursor, width: rect.width - bubblePadding * 2, height: ceil(author.size().height)), options: [.truncatesLastVisibleLine], context: nil)
                    let badge = CGRect(x: 24, y: rect.maxY - 58, width: 58, height: 58)
                    UIColor(red: 0.19, green: 0.48, blue: 0.74, alpha: 1).setFill()
                    UIBezierPath(ovalIn: badge).fill()
                    let initial = NSAttributedString(string: String(author.string.prefix(1)).uppercased(), attributes: [.font: authorFont, .foregroundColor: UIColor.white])
                    initial.draw(at: CGPoint(x: badge.midX - initial.size().width / 2, y: badge.midY - initial.size().height / 2))
                    cursor += ceil(author.size().height) + 6.0
                }
                if let text = row.text {
                    text.draw(with: CGRect(x: rect.minX + bubblePadding, y: cursor, width: rect.width - bubblePadding * 2.0, height: row.textHeight), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                    cursor += row.textHeight
                }
                if let date = row.date {
                    date.draw(at: CGPoint(x: rect.maxX - bubblePadding - date.size().width, y: cursor + 8.0))
                }
                y += bubbleHeight + verticalGap
            }
        }
    }
}

final class SkygramChatImageExportController: ViewController {
    private let context: AccountContext
    private let russian: Bool
    private let messages: [SkygramImageExportMessage]
    private let indicator = UIActivityIndicatorView(style: .medium)
    private let status = UILabel()
    private var started = false

    init(context: AccountContext, peerId: EnginePeer.Id, messages: [EngineMessage]) {
        self.context = context
        let rows = messages.map { message in
            SkygramImageExportMessage(id: message.id.id, text: message.text, author: message.author?.compactDisplayTitle ?? "", timestamp: message.timestamp, isOutgoing: !message.flags.contains(.Incoming), hasMedia: !message.media.isEmpty)
        }
        self.messages = rows
        let data = context.sharedContext.currentPresentationData.with { $0 }
        self.russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: data))
        self.title = self.russian ? "Экспорт в изображение" : "Export to image"
        self.statusBar.statusBarStyle = data.theme.rootController.statusBarStyle.style
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        let theme = context.sharedContext.currentPresentationData.with { $0.theme }
        displayNode.backgroundColor = theme.list.blocksBackgroundColor
        indicator.color = theme.list.itemAccentColor
        status.textColor = theme.list.itemPrimaryTextColor
        status.font = .preferredFont(forTextStyle: .body)
        status.adjustsFontForContentSizeCategory = true
        status.textAlignment = .center
        status.numberOfLines = 0
        status.text = russian ? "Экспортируется…" : "Exporting…"
        let stack = UIStackView(arrangedSubviews: [indicator, status])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        displayNode.view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: displayNode.view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: displayNode.view.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: displayNode.view.widthAnchor, constant: -40)
        ])
        indicator.startAnimating()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true
        let rows = messages
        let ru = russian
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let image = autoreleasepool {
                SkygramImageRenderer.render(messages: rows, showText: true, showDates: true, russian: ru)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.view.window != nil else { return }
                self.indicator.stopAnimating()
                guard let image else {
                    let text = ru ? "Не удалось создать изображение. Выберите меньше сообщений." : "Could not render the image. Select fewer messages."
                    self.status.text = text
                    let data = self.context.sharedContext.currentPresentationData.with { $0 }
                    self.present(textAlertController(context: self.context, title: nil, text: text, actions: [
                        TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: { [weak self] in self?.dismiss() })
                    ]), in: .window(.root))
                    return
                }
                self.status.text = ru ? "Изображение готово" : "Image ready"
                let activity = UIActivityViewController(activityItems: [image], applicationActivities: nil)
                activity.popoverPresentationController?.sourceView = self.status
                activity.popoverPresentationController?.sourceRect = self.status.bounds
                activity.completionWithItemsHandler = { [weak self] _, _, _, _ in
                    DispatchQueue.main.async { self?.dismiss() }
                }
                self.present(activity, animated: true)
            }
        }
    }
}

public func skygramPresentImageExport(context: AccountContext, peerId: EnginePeer.Id, messages: [EngineMessage], present: @escaping (ViewController) -> Void) {
    present(SkygramChatImageExportController(context: context, peerId: peerId, messages: messages))
}
