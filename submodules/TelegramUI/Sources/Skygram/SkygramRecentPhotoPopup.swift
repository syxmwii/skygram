import Foundation
import UIKit
import Photos

/// Last photos of the photo library shown while the attachment button is held.
/// The finger stays on the button: the panel only receives window coordinates.
final class SkygramRecentPhotoPopup: UIView {
    static let maximumPhotos = 6
    private static let thumbnailSide: CGFloat = 132.0
    private static let padding: CGFloat = 10.0
    private static let spacing: CGFloat = 8.0

    private let stackView = UIStackView()
    private var assets: [PHAsset] = []
    private var highlightedIndex: Int?
    private let onSend: ([PHAsset], Int) -> Void
    private let onReleaseOutside: () -> Void

    init(onSend: @escaping ([PHAsset], Int) -> Void, onReleaseOutside: @escaping () -> Void) {
        self.onSend = onSend
        self.onReleaseOutside = onReleaseOutside
        super.init(frame: .zero)
        self.backgroundColor = UIColor { traits in
            return traits.userInterfaceStyle == .dark ? UIColor(white: 0.15, alpha: 0.97) : UIColor(white: 1.0, alpha: 0.97)
        }
        self.layer.cornerRadius = 18.0
        self.layer.shadowColor = UIColor.black.cgColor
        self.layer.shadowOpacity = 0.18
        self.layer.shadowRadius = 16.0
        self.layer.shadowOffset = CGSize(width: 0.0, height: 6.0)
        self.stackView.axis = .horizontal
        self.stackView.spacing = Self.spacing
        self.stackView.alignment = .center
        self.stackView.distribution = .fill
        self.addSubview(self.stackView)
        self.loadAssets()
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
        for _ in self.assets {
            let imageView = UIImageView()
            imageView.backgroundColor = UIColor(white: 0.5, alpha: 0.15)
            imageView.layer.cornerRadius = 12.0
            imageView.layer.masksToBounds = true
            imageView.contentMode = .scaleAspectFill
            self.stackView.addArrangedSubview(imageView)
        }
    }

    /// Places the panel above the attachment button and starts loading thumbnails.
    func show(in window: UIView, above rect: CGRect) {
        window.addSubview(self)
        self.reloadThumbnails()
        let count = CGFloat(max(0, self.assets.count))
        let contentWidth = count * Self.thumbnailSide + max(0.0, count - 1.0) * Self.spacing + Self.padding * 2.0
        let width = min(window.bounds.width - 16.0, contentWidth)
        let height = Self.thumbnailSide + Self.padding * 2.0
        self.frame = CGRect(x: max(8.0, rect.midX - width / 2.0), y: max(window.safeAreaInsets.top + 8.0, rect.minY - height - 12.0), width: width, height: height)
        self.layoutIfNeeded()
    }

    private func reloadThumbnails() {
        let scale = UIScreen.main.scale
        for (index, asset) in self.assets.enumerated() {
            guard index < self.stackView.arrangedSubviews.count, let imageView = self.stackView.arrangedSubviews[index] as? UIImageView else {
                continue
            }
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.resizeMode = .fast
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: Self.thumbnailSide * scale, height: Self.thumbnailSide * scale), contentMode: .aspectFill, options: options, resultHandler: { image, _ in
                DispatchQueue.main.async {
                    imageView.image = image
                }
            })
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.stackView.frame = self.bounds.insetBy(dx: Self.padding, dy: Self.padding)
        let side = Self.thumbnailSide
        for view in self.stackView.arrangedSubviews {
            view.bounds = CGRect(x: 0.0, y: 0.0, width: side, height: side)
            view.frame.size = CGSize(width: side, height: side)
        }
    }

    /// Window point of the finger while it moves on the attachment button.
    func update(point: CGPoint) {
        let local = self.convert(point, from: nil)
        var highlighted: Int?
        for (index, view) in self.stackView.arrangedSubviews.enumerated() {
            let frame = view.convert(view.bounds, to: self)
            if frame.insetBy(dx: -4.0, dy: -4.0).contains(local) {
                highlighted = index
                break
            }
        }
        guard highlighted != self.highlightedIndex else {
            return
        }
        self.highlightedIndex = highlighted
        for (index, view) in self.stackView.arrangedSubviews.enumerated() {
            let selected = index == highlighted
            view.layer.borderWidth = selected ? 2.5 : 0.0
            view.layer.borderColor = UIColor.systemBlue.cgColor
            UIView.animate(withDuration: 0.12) {
                view.transform = selected ? CGAffineTransform(scaleX: 1.06, y: 1.06) : .identity
            }
        }
    }

    /// Release over a thumbnail sends it; anywhere else the panel just closes.
    func finish() {
        let index = self.highlightedIndex
        self.removeFromSuperview()
        if let index, index < self.assets.count {
            self.onSend(self.assets, index)
        } else {
            self.onReleaseOutside()
        }
    }
}
