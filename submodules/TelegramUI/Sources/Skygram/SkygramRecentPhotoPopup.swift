import Foundation
import UIKit
import Photos

/// Last photos of the photo library shown while the attachment button is held.
/// Drag to pick one photo, or release outside the row to select and reorder a batch.
final class SkygramRecentPhotoPopup: UIView {
    static let maximumPhotos = 4
    private static let padding: CGFloat = 10.0
    private static let spacing: CGFloat = 8.0
    private static let preferredSide: CGFloat = 104.0

    private let backdrop = UIControl()
    private var thumbnailViews: [UIImageView] = []
    private var assets: [PHAsset] = []
    private var highlightedIndex: Int?
    private var isInteractive = false
    private var closed = false
    private var thumbnailSide: CGFloat = 104.0

    private let onSend: ([PHAsset]) -> Void
    private let multiple: Bool
    private let previewButton = UIButton(type: .system)
    private let previewTitle: String
    private var selected: [Int] = []
    private var badges: [UILabel] = []
    private var draggedIndex: Int?
    private var requests: [PHImageRequestID] = []
    private let onClose: () -> Void

    init(multiple: Bool, previewTitle: String, onSend: @escaping ([PHAsset]) -> Void, onClose: @escaping () -> Void) {
        self.multiple = multiple
        self.previewTitle = previewTitle
        self.onSend = onSend
        self.onClose = onClose
        super.init(frame: .zero)
        self.backgroundColor = UIColor { traits in
            return traits.userInterfaceStyle == .dark ? UIColor(white: 0.15, alpha: 0.97) : UIColor(white: 1.0, alpha: 0.97)
        }
        self.layer.cornerRadius = 18.0
        self.layer.shadowColor = UIColor.black.cgColor
        self.layer.shadowOpacity = 0.18
        self.layer.shadowRadius = 16.0
        self.layer.shadowOffset = CGSize(width: 0.0, height: 6.0)
        self.loadAssets()
        self.buildThumbnails()
        let tap = UITapGestureRecognizer(target: self, action: #selector(self.tapped(_:)))
        tap.cancelsTouchesInView = false
        self.addGestureRecognizer(tap)
        if multiple {
            let drag = UILongPressGestureRecognizer(target: self, action: #selector(self.reorder(_:)))
            drag.minimumPressDuration = 0.22
            self.addGestureRecognizer(drag)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        for request in requests { PHImageManager.default().cancelImageRequest(request) }
    }

    var isEmpty: Bool {
        return self.assets.isEmpty
    }

    private func loadAssets() {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = Self.maximumPhotos
        let result = PHAsset.fetchAssets(with: .image, options: options)
        var items: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in
            items.append(asset)
        }
        self.assets = items
    }

    private func buildThumbnails() {
        for _ in self.assets {
            let imageView = UIImageView()
            imageView.backgroundColor = UIColor(white: 0.5, alpha: 0.15)
            imageView.layer.cornerRadius = 12.0
            imageView.layer.masksToBounds = true
            imageView.contentMode = .scaleAspectFill
            imageView.isUserInteractionEnabled = false
            self.thumbnailViews.append(imageView)
            self.addSubview(imageView)
            let badge = UILabel(frame: CGRect(x: 4, y: 4, width: 22, height: 22))
            badge.textAlignment = .center
            badge.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
            badge.textColor = .white
            badge.backgroundColor = .systemBlue
            badge.layer.cornerRadius = 11
            badge.layer.masksToBounds = true
            badge.isHidden = true
            imageView.addSubview(badge)
            badges.append(badge)
        }
    }

    /// Places the panel above the attachment button and starts loading thumbnails.
    func show(in window: UIView, above rect: CGRect) {
        guard !self.assets.isEmpty else {
            return
        }
        self.backdrop.frame = window.bounds
        self.backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.backdrop.backgroundColor = UIColor.black.withAlphaComponent(0.12)
        self.backdrop.addTarget(self, action: #selector(self.backdropPressed), for: .touchUpInside)
        window.addSubview(self.backdrop)
        window.addSubview(self)

        let count = CGFloat(self.assets.count)
        let available = window.bounds.width - 16.0
        let maxSide = (available - Self.padding * 2.0 - Self.spacing * (count - 1.0)) / count
        self.thumbnailSide = max(56.0, min(Self.preferredSide, floor(maxSide)))
        let width = count * self.thumbnailSide + (count - 1.0) * Self.spacing + Self.padding * 2.0
        let height = self.thumbnailSide + Self.padding * 2.0
        let originX = floor(max(8.0, min(window.bounds.width - width - 8.0, rect.midX - width / 2.0)))
        let originY = max(window.safeAreaInsets.top + 8.0, rect.minY - height - 12.0)
        self.frame = CGRect(x: originX, y: originY, width: width, height: height)
        self.layoutThumbnails()
        self.loadThumbnails()
        if !UIAccessibility.isReduceMotionEnabled {
            for (index, cell) in self.thumbnailViews.enumerated() {
                cell.transform = CGAffineTransform(translationX: (rect.midX - self.frame.minX - cell.center.x) * 0.45, y: 22).rotated(by: CGFloat(index - 2) * 0.13).scaledBy(x: 0.64, y: 0.64)
                UIView.animate(withDuration: 0.23, delay: Double(index) * 0.02, options: [.curveEaseOut, .beginFromCurrentState], animations: { cell.transform = .identity })
            }
        }
    }

    private func layoutThumbnails() {
        let side = self.thumbnailSide
        for (index, view) in self.thumbnailViews.enumerated() {
            view.frame = CGRect(x: Self.padding + CGFloat(index) * (side + Self.spacing), y: Self.padding, width: side, height: side)
        }
        layer.cornerRadius = min(18.0, self.bounds.height / 2.0)
    }

    private func loadThumbnails() {
        let scale = UIScreen.main.scale
        for (index, asset) in self.assets.enumerated() {
            guard index < self.thumbnailViews.count else {
                continue
            }
            let imageView = self.thumbnailViews[index]
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            let request = PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: self.thumbnailSide * scale, height: self.thumbnailSide * scale), contentMode: .aspectFill, options: options, resultHandler: { image, _ in
                DispatchQueue.main.async {
                    imageView.image = image
                }
            })
            requests.append(request)
        }
    }

    /// Window point of the finger while it moves on the attachment button.
    func update(point: CGPoint) {
        guard !self.closed, !self.isInteractive else {
            return
        }
        let local = self.convert(point, from: nil)
        let next = self.thumbnailViews.firstIndex { view in
            return view.frame.insetBy(dx: -4.0, dy: -4.0).contains(local)
        }
        guard next != self.highlightedIndex else { return }
        self.highlightedIndex = next
        self.updateHighlights()
    }

    private func updateHighlights() {
        for (index, view) in self.thumbnailViews.enumerated() {
            let selected = index == self.highlightedIndex
            view.layer.borderWidth = selected ? 2.5 : 0.0
            view.layer.borderColor = UIColor.systemBlue.cgColor
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.12) {
                view.transform = selected ? CGAffineTransform(scaleX: 1.06, y: 1.06) : .identity
            }
        }
    }

    /// Release over a thumbnail sends it; anywhere else the panel becomes tappable.
    func finish() {
        guard !self.closed else {
            return
        }
        if let index = self.highlightedIndex, self.assets.indices.contains(index) {
            self.send([index])
            return
        }
        self.highlightedIndex = nil
        self.updateHighlights()
        self.isInteractive = true
    }

    private func send(_ indices: [Int]) {
        guard !closed, !indices.isEmpty, indices.allSatisfy({ assets.indices.contains($0) }) else { return }
        closed = true
        removeFromSuperview()
        backdrop.removeFromSuperview()
        onSend(indices.map { assets[$0] })
    }

    private func refreshSelection() {
        for (index, badge) in badges.enumerated() {
            let rank = selected.firstIndex(of: index)
            badge.text = rank.map { String($0 + 1) }
            badge.isHidden = rank == nil
            thumbnailViews[index].layer.borderWidth = rank == nil ? 0 : 2
            thumbnailViews[index].layer.borderColor = UIColor.systemBlue.cgColor
        }
        let wasHidden = previewButton.superview == nil
        if wasHidden && !selected.isEmpty {
            frame = CGRect(x: frame.minX, y: frame.minY - 44, width: bounds.width, height: bounds.height + 44)
            previewButton.frame = CGRect(x: 4, y: bounds.height - 48, width: bounds.width - 8, height: 44)
            previewButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
            previewButton.addTarget(self, action: #selector(preview), for: .touchUpInside)
            addSubview(previewButton)
        } else if !wasHidden && selected.isEmpty {
            previewButton.removeFromSuperview()
            frame = CGRect(x: frame.minX, y: frame.minY + 44, width: bounds.width, height: bounds.height - 44)
        }
        previewButton.setTitle(previewTitle + " · " + String(selected.count), for: .normal)
    }

    @objc private func preview() { send(selected) }

    @objc private func reorder(_ gesture: UILongPressGestureRecognizer) {
        guard isInteractive, !closed else { return }
        let point = gesture.location(in: self)
        switch gesture.state {
        case .began:
            guard let index = thumbnailViews.firstIndex(where: { $0.frame.contains(point) }) else { return }
            if !selected.contains(index) { selected.append(index) }
            draggedIndex = index
            bringSubviewToFront(thumbnailViews[index])
            refreshSelection()
            UISelectionFeedbackGenerator().selectionChanged()
        case .changed:
            guard let index = draggedIndex else { return }
            thumbnailViews[index].center.x = min(bounds.width - thumbnailSide / 2, max(thumbnailSide / 2, point.x))
        default:
            if let index = draggedIndex, let old = selected.firstIndex(of: index), gesture.state == .ended {
                if point.y < -15 || point.y > bounds.height + 15 {
                    selected.remove(at: old)
                } else if let other = selected.first(where: { $0 != index && thumbnailViews[$0].frame.contains(point) }),
                          let new = selected.firstIndex(of: other) {
                    selected.remove(at: old)
                    selected.insert(index, at: new)
                }
                refreshSelection()
            }
            draggedIndex = nil
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.16) { self.layoutThumbnails() }
        }
    }

    func close() {
        guard !self.closed else {
            return
        }
        self.closed = true
        self.removeFromSuperview()
        self.backdrop.removeFromSuperview()
        self.onClose()
    }

    @objc private func backdropPressed() {
        self.close()
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: self)
        if previewButton.superview != nil && previewButton.frame.contains(point) { return }
        if let index = self.thumbnailViews.firstIndex(where: { $0.frame.contains(point) }), self.assets.indices.contains(index) {
            guard multiple, isInteractive else { send([index]); return }
            if let position = selected.firstIndex(of: index) {
                selected.remove(at: position)
            } else {
                selected.append(index)
            }
            refreshSelection()
        } else {
            self.close()
        }
    }
}
