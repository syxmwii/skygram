import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import WallpaperBackgroundNode

// Use the chat's own ListViewItems, including the native attachment, reply and reaction nodes.
// This hierarchy is separate from the visible list and never contains its selection controls.
private final class SkygramChatImageExportController: ViewController {
    private let context: AccountContext
    private let data: ChatPresentationData
    private let viewport: CGSize
    private let russian: Bool
    private let indicator = UIActivityIndicatorView(style: .medium)
    private let status = UILabel()
    private let wallpaper: WallpaperBackgroundNode
    private let readiness = MetaDisposable()
    private let canvas = ASDisplayNode()
    private let rows = ASDisplayNode()
    private var makeItems: ((ASDisplayNode) -> [ListViewItem])?
    private var items: [ListViewItem] = []
    private var nodes: [ListViewItemNode] = []
    private var height: CGFloat = 16
    private var rendering = false

    init(context: AccountContext, data: ChatPresentationData, viewport: CGSize, makeItems: @escaping (ASDisplayNode) -> [ListViewItem]) {
        self.context = context
        self.data = data
        self.viewport = viewport
        self.makeItems = makeItems
        self.wallpaper = createWallpaperBackgroundNode(context: context, forChatDisplay: true)
        self.russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        let presentation = context.sharedContext.currentPresentationData.with { $0 }
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: presentation))
        self.title = self.russian ? "Экспорт в изображение" : "Export to image"
        self.statusBar.statusBarStyle = presentation.theme.rootController.statusBarStyle.style
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { readiness.dispose() }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        let theme = context.sharedContext.currentPresentationData.with { $0.theme }
        displayNode.backgroundColor = theme.list.blocksBackgroundColor
        displayNodeDidLoad()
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
        guard let makeItems else { return }
        self.makeItems = nil
        rendering = true
        guard viewport.width > 0, viewport.width <= 6000, viewport.height.isFinite, viewport.height > 0 else { fail(); return }
        canvas.isUserInteractionEnabled = false
        canvas.accessibilityElementsHidden = true
        canvas.backgroundColor = data.theme.theme.chatList.backgroundColor
        canvas.clipsToBounds = true
        wallpaper.displaysAsynchronously = false
        wallpaper.update(wallpaper: data.theme.wallpaper, animated: false)
        wallpaper.updateBubbleTheme(bubbleTheme: data.theme.theme, bubbleCorners: data.chatBubbleCorners)
        canvas.addSubnode(wallpaper)
        let backdrop = AyuGramBackdropView(scope: .conversation)
        backdrop.overlayColor = data.theme.theme.chatList.backgroundColor
        backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        canvas.view.addSubview(backdrop)
        wallpaper.alpha = backdrop.isHidden ? 1 : 0
        rows.subnodeTransform = CATransform3DMakeRotation(.pi, 0, 0, 1)
        canvas.addSubnode(rows)
        items = makeItems(wallpaper)
        guard !items.isEmpty else { fail(); return }
        configureNextRow()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        stopRendering()
    }

    private func stopRendering() {
        rendering = false
        readiness.set(nil)
        indicator.stopAnimating()
        canvas.removeFromSupernode()
        for node in canvas.subnodes ?? [] { node.removeFromSupernode() }
        for node in rows.subnodes ?? [] { node.removeFromSupernode() }
        for view in canvas.view.subviews { view.removeFromSuperview() }
        nodes.removeAll()
        items.removeAll()
    }

    private func configureNextRow() {
        guard rendering else { return }
        let i = nodes.count
        guard i < items.count else { layoutImage(); return }
        let params = ListViewItemLayoutParams(width: viewport.width, leftInset: 0, rightInset: 0, availableHeight: viewport.height)
        let neighbors = ListViewItemNeighbors(previous: i > 0 ? items[i - 1].neighborDescriptor : nil, next: i + 1 < items.count ? items[i + 1].neighborDescriptor : nil)
        items[i].nodeConfiguredForParams(async: { $0() }, params: params, synchronousLoads: true, neighbors: neighbors, completion: { [weak self] node, apply in
            guard let self, self.rendering else { return }
            let rowHeight = node.frame.height
            let total = self.height + rowHeight
            // Bound both the longest side and the decoded bitmap. Never silently truncate a selection.
            guard rowHeight > 0, total <= 6000, self.viewport.width * ceil(total) <= 3_000_000 else {
                self.fail()
                return
            }
            apply().1(ListViewItemApply())
            self.nodes.append(node)
            self.height = total
            self.status.text = (self.russian ? "Экспортируется… " : "Exporting… ") + "\(i + 1) / \(self.items.count)"
            DispatchQueue.main.async { [weak self] in self?.configureNextRow() }
        })
    }

    private func layoutImage() {
        let size = CGSize(width: viewport.width, height: ceil(height))
        canvas.frame = CGRect(origin: CGPoint(x: -size.width - 32, y: 0), size: size)
        displayNode.addSubnode(canvas)
        wallpaper.frame = CGRect(origin: .zero, size: size)
        wallpaper.updateLayout(size: size, displayMode: .aspectFill, transition: .immediate)
        rows.frame = CGRect(origin: .zero, size: size)
        let avatars = nodes.map { $0.headers()?.first }
        var y: CGFloat = 8
        for (i, node) in nodes.enumerated() {
            let frame = CGRect(x: 0, y: y, width: size.width, height: node.frame.height)
            if let shadow = node.extractedBackgroundNode { rows.addSubnode(shadow) }
            rows.addSubnode(node)
            node.updateFrame(frame, within: size)
            y = frame.maxY
            // Dates are disabled on these items, so the sole possible header is the sender avatar.
            guard let avatar = avatars[i] else { continue }
            let atBottom = avatar.stickDirection == .top
            let neighbor = atBottom ? i - 1 : i + 1
            if avatars.indices.contains(neighbor), let other = avatars[neighbor], avatar.combinesWith(other: other) { continue }
            let header = avatar.node(synchronousLoad: true)
            rows.addSubnode(header)
            let trim = avatar.stickOverInsets ? 0 : node.insets.top + node.stickyHeaderBandTrim
            let origin = atBottom ? frame.minY : frame.maxY - avatar.height - trim
            let headerFrame = CGRect(x: 0, y: max(0, min(size.height - avatar.height, origin)), width: size.width, height: avatar.height)
            header.updateFrame(headerFrame, within: size)
            header.updateLayout(size: headerFrame.size, leftInset: 0, rightInset: 0, transition: .immediate)
        }
        readiness.set((wallpaper.isReady |> filter { $0 } |> take(1)
            |> timeout(3.0, queue: .mainQueue(), alternate: .single(false))
            |> deliverOnMainQueue).start(next: { [weak self] ready in
                guard let self, self.rendering else { return }
                guard ready || self.wallpaper.alpha == 0 else { self.fail(); return }
                // Give cached media the same opportunity to paint as Telegram's DrawingMessageRenderer.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.capture(size: size) }
            }))
    }

    private func capture(size: CGSize) {
        guard rendering, view.window != nil else { return }
        canvas.view.layoutIfNeeded()
        canvas.recursivelyEnsureDisplaySynchronously(true)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        var complete = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            complete = canvas.view.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: true)
        }
        guard complete else { fail(); return }
        stopRendering()
        status.text = russian ? "Изображение готово" : "Image ready"
        let activity = UIActivityViewController(activityItems: [image], applicationActivities: nil)
        activity.popoverPresentationController?.sourceView = status
        activity.popoverPresentationController?.sourceRect = status.bounds
        activity.completionWithItemsHandler = { [weak self] _, _, _, _ in
            DispatchQueue.main.async { self?.dismiss() }
        }
        self.present(activity, animated: true)
    }

    private func fail() {
        stopRendering()
        let text = russian ? "Не удалось создать изображение. Проверьте загрузку медиа или выберите меньше сообщений." : "Could not create the image. Check that media has loaded or select fewer messages."
        status.text = text
        present(textAlertController(context: context, title: nil, text: text, actions: [
            TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: { [weak self] in self?.dismiss() })
        ]), in: .window(.root))
    }
}

public func skygramPresentImageExport(context: AccountContext, data: ChatPresentationData, viewport: CGSize, makeItems: @escaping (ASDisplayNode) -> [ListViewItem], present: @escaping (ViewController) -> Void) {
    present(SkygramChatImageExportController(context: context, data: data, viewport: viewport, makeItems: makeItems))
}
