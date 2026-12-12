import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import TelegramPresentationData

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
            let bubbleWidth = min(maximumBubbleWidth, max(160.0, max(textWidth, dateWidth) + bubblePadding * 2.0))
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
                let x = row.outgoing ? width - horizontalInset - row.width : horizontalInset
                let rect = CGRect(x: x, y: y, width: row.width, height: bubbleHeight)
                let path = UIBezierPath(roundedRect: rect, cornerRadius: 26.0)
                (row.outgoing ? UIColor(red: 0.17, green: 0.32, blue: 0.47, alpha: 1.0) : UIColor(white: 0.13, alpha: 1.0)).setFill()
                path.fill()
                var cursor = y + bubblePadding
                if let author = row.author {
                    author.draw(at: CGPoint(x: rect.minX + bubblePadding, y: cursor))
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

final class SkygramChatImageExportController: ViewController, UITableViewDataSource, UITableViewDelegate {
    private let context: AccountContext
    private let peerId: EnginePeer.Id
    private let russian: Bool
    private let table = UITableView(frame: .zero, style: .plain)
    private var messages: [SkygramImageExportMessage] = []
    private var selected = Set<Int32>()
    private var showText = true
    private var showDates = true
    private var disposable = MetaDisposable()

    init(context: AccountContext, peerId: EnginePeer.Id) {
        self.context = context
        self.peerId = peerId
        let data = context.sharedContext.currentPresentationData.with { $0 }
        self.russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: data))
        self.title = self.russian ? "Экспорт в изображение" : "Export to image"
        self.statusBar.statusBarStyle = data.theme.rootController.statusBarStyle.style
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: self.russian ? "Поделиться" : "Share", style: .done, target: self, action: #selector(self.sharePressed))
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.disposable.dispose()
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNode.backgroundColor = .systemBackground
        self.table.backgroundColor = .clear
        self.table.dataSource = self
        self.table.delegate = self
        self.table.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        self.table.rowHeight = UITableView.automaticDimension
        self.table.estimatedRowHeight = 60.0
        self.displayNode.view.addSubview(self.table)
        self.loadMessages()
    }

    private func loadMessages() {
        self.disposable.set((self.context.engine.messages.ayuExportHistoryPage(peerId: self.peerId, offsetId: 0)
        |> deliverOnMainQueue).startStrict(next: { [weak self] result in
            guard let self, let result else { return }
            let items = result.messages.filter { message in
                return !message.media.contains(where: { $0 is TelegramMediaAction })
            }.prefix(60).map { message -> SkygramImageExportMessage in
                return SkygramImageExportMessage(id: message.id.id, text: message.text, author: message.author?.debugDisplayTitle ?? "", timestamp: message.timestamp, isOutgoing: !message.flags.contains(.Incoming), hasMedia: !message.media.isEmpty)
            }
            self.messages = Array(items)
            self.selected = Set(self.messages.map { $0.id })
            self.table.reloadData()
            self.showEmptyState()
        }))
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = layout.safeInsets.top
        self.table.frame = CGRect(x: 0.0, y: top, width: layout.size.width, height: max(0.0, layout.size.height - top))
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return 2
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return section == 0 ? 2 : self.messages.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if section == 0 {
            return self.russian ? "Что показывать" : "What to show"
        }
        return self.russian ? "Сообщения" : "Messages"
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        let toggle = UISwitch()
        toggle.addTarget(self, action: #selector(self.toggleChanged(_:)), for: .valueChanged)
        cell.accessoryView = nil
        cell.accessoryType = .none
        cell.textLabel?.font = .systemFont(ofSize: 17.0)
        if indexPath.section == 0 {
            if indexPath.row == 0 {
                cell.textLabel?.text = self.russian ? "Текст сообщений" : "Message text"
                toggle.isOn = self.showText
                toggle.tag = 0
            } else {
                cell.textLabel?.text = self.russian ? "Даты" : "Dates"
                toggle.isOn = self.showDates
                toggle.tag = 1
            }
            cell.accessoryView = toggle
            cell.selectionStyle = .none
        } else {
            let message = self.messages[indexPath.row]
            cell.textLabel?.text = self.cellText(message)
            cell.textLabel?.numberOfLines = 2
            cell.textLabel?.textColor = .label
            cell.accessoryType = self.selected.contains(message.id) ? .checkmark : .none
            cell.selectionStyle = .default
        }
        return cell
    }

    private func cellText(_ message: SkygramImageExportMessage) -> String {
        let body = message.text.isEmpty ? (message.hasMedia ? (self.russian ? "[медиа]" : "[media]") : "") : message.text
        let single = body.replacingOccurrences(of: "\n", with: " ")
        if message.isOutgoing || message.author.isEmpty {
            return single
        }
        return "\(message.author): \(single)"
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 1 else { return }
        let id = self.messages[indexPath.row].id
        if self.selected.contains(id) {
            self.selected.remove(id)
        } else {
            self.selected.insert(id)
        }
        tableView.reloadRows(at: [indexPath], with: .none)
    }

    @objc private func toggleChanged(_ sender: UISwitch) {
        if sender.tag == 0 {
            self.showText = sender.isOn
        } else {
            self.showDates = sender.isOn
        }
    }

    @objc private func sharePressed() {
        let chosen = self.messages.filter { self.selected.contains($0.id) }
        guard !chosen.isEmpty else {
            self.showError(self.russian ? "Выберите хотя бы одно сообщение." : "Select at least one message.")
            return
        }
        guard let image = SkygramImageRenderer.render(messages: chosen, showText: self.showText, showDates: self.showDates, russian: self.russian), let data = image.pngData() else {
            self.showError(self.russian ? "Не удалось подготовить изображение. Если выбрано много длинных сообщений, выберите меньше." : "Could not prepare the image. If many long messages are selected, select fewer.")
            return
        }
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("skygram-chat-export.png")
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            self.showError(self.russian ? "Не удалось сохранить изображение." : "Could not save the image.")
            return
        }
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let view = self.view.window {
            activity.popoverPresentationController?.sourceView = view
            activity.popoverPresentationController?.sourceRect = CGRect(origin: CGPoint(x: view.bounds.midX, y: view.bounds.midY), size: CGSize(width: 1.0, height: 1.0))
        }
        self.present(activity, animated: true)
    }

    private func showEmptyState() {
        guard self.messages.isEmpty, self.table.backgroundView == nil else {
            return
        }
        let label = UILabel()
        label.text = self.russian ? "Сообщений для экспорта нет" : "No messages to export"
        label.textAlignment = .center
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        label.frame = CGRect(x: 24.0, y: 0.0, width: max(0.0, self.table.bounds.width - 48.0), height: 80.0)
        self.table.backgroundView = label
    }

    private func showError(_ text: String) {
        let data = self.context.sharedContext.currentPresentationData.with { $0 }
        let alert = UIAlertController(title: nil, message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: data.strings.Common_OK, style: .default, handler: nil))
        self.context.sharedContext.mainWindow?.presentNative(alert)
    }
}

public func skygramPresentImageExport(context: AccountContext, peerId: EnginePeer.Id, present: @escaping (ViewController) -> Void) {
    present(SkygramChatImageExportController(context: context, peerId: peerId))
}
