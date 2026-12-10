import Foundation
import UIKit
import Photos

/// Last photos of the photo library shown while the attachment button is held.
/// Dragging over a thumbnail and releasing sends it; releasing elsewhere leaves the panel
/// tappable so the photo can be picked with a regular tap.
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

    private let onSend: ([PHAsset], Int) -> Void
    private let onClose: () -> Void

    init(onSend: @escaping ([PHAsset], Int) -> Void, onClose: @escaping () -> Void) {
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
        self.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.tapped(_:))))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: self.thumbnailSide * scale, height: self.thumbnailSide * scale), contentMode: .aspectFill, options: options, resultHandler: { image, _ in
                DispatchQueue.main.async {
                    imageView.image = image
                }
            })
        }
    }

    /// Window point of the finger while it moves on the attachment button.
    func update(point: CGPoint) {
        guard !self.closed, !self.isInteractive else {
            return
        }
        let local = self.convert(point, from: nil)
        self.highlightedIndex = self.thumbnailViews.firstIndex { view in
            return view.frame.insetBy(dx: -4.0, dy: -4.0).contains(local)
        }
        self.updateHighlights()
    }

    private func updateHighlights() {
        for (index, view) in self.thumbnailViews.enumerated() {
            let selected = index == self.highlightedIndex
            view.layer.borderWidth = selected ? 2.5 : 0.0
            view.layer.borderColor = UIColor.systemBlue.cgColor
            UIView.animate(withDuration: 0.12) {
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
            self.send(index)
            return
        }
        self.highlightedIndex = nil
        self.updateHighlights()
        self.isInteractive = true
    }

    private func send(_ index: Int) {
        guard !self.closed, self.assets.indices.contains(index) else {
            return
        }
        self.closed = true
        let assets = self.assets
        self.removeFromSuperview()
        self.backdrop.removeFromSuperview()
        self.onSend(assets, index)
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
        if let index = self.thumbnailViews.firstIndex(where: { $0.frame.contains(point) }), self.assets.indices.contains(index) {
            self.send(index)
        } else {
            self.close()
        }
    }
}
