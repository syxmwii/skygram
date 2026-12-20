import Foundation
import UIKit
import Display
import TelegramCore
import MapKit
import SwiftSignalKit

public struct MapSnapshotMediaResourceId {
    public let latitude: Double
    public let longitude: Double
    public let width: Int32
    public let height: Int32
    
    public var uniqueId: String {
        return "map-\(latitude)-\(longitude)-\(width)x\(height)"
    }
    
    public var hashValue: Int {
        return self.uniqueId.hashValue
    }
}

public class MapSnapshotMediaResource {
    public let latitude: Double
    public let longitude: Double
    public let width: Int32
    public let height: Int32
    fileprivate let provider = NortGramMapProvider.current

    public init(latitude: Double, longitude: Double, width: Int32, height: Int32) {
        self.latitude = latitude
        self.longitude = longitude
        self.width = width
        self.height = height
    }
    
    public var id: EngineMediaResource.Id {
        return EngineMediaResource.Id(self.provider.cachePrefix + MapSnapshotMediaResourceId(latitude: self.latitude, longitude: self.longitude, width: self.width, height: self.height).uniqueId)
    }
}

let TGGoogleMapsOffset: Int = 268435456
let TGGoogleMapsRadius = Double(TGGoogleMapsOffset) / Double.pi
private let maximumWebMercatorLatitude = 85.05112878

private func yToLatitude(_ y: Int) -> Double {
    return ((Double.pi / 2.0) - 2 * atan(exp((Double(y - TGGoogleMapsOffset)) / TGGoogleMapsRadius))) * 180.0 / Double.pi;
}

private func latitudeToY(_ latitude: Double) -> Int {
    let clampedLatitude: Double
    if latitude.isNaN {
        clampedLatitude = 0.0
    } else {
        clampedLatitude = min(max(latitude, -maximumWebMercatorLatitude), maximumWebMercatorLatitude)
    }
    let y = Double(TGGoogleMapsOffset) - TGGoogleMapsRadius * log((1.0 + sin(clampedLatitude * Double.pi / 180.0)) / (1.0 - sin(clampedLatitude * Double.pi / 180.0))) / 2.0
    guard y.isFinite else {
        return TGGoogleMapsOffset
    }
    let clampedY = min(max(y, 0.0), Double(TGGoogleMapsOffset * 2))
    return Int(round(clampedY))
}

private func adjustGMapLatitude(_ latitude: Double, offset: Int, zoom: Int) -> Double {
    let t: Int = (offset << (21 - zoom))
    return yToLatitude(latitudeToY(latitude) + t)
}

// Web Mercator matches the projection requested by the V.Music tile proxy.
// Snapshot requests use tile indices rather than sending exact coordinates.
private final class NortGramTileSnapshot: @unchecked Sendable {
    private let queue = DispatchQueue(label: "nortgram.tiles", qos: .utility)
    private var images: [(UIImage, CGRect)] = []
    private var tasks: [URLSessionDataTask] = []
    private var cancelled = false

    func cancel() {
        self.queue.async {
            self.cancelled = true
            self.tasks.forEach { $0.cancel() }
            self.tasks.removeAll()
        }
    }

    func render(_ resource: MapSnapshotMediaResource, completion: @escaping (Data?) -> Void) {
        queue.async {
            guard !self.cancelled, resource.latitude.isFinite, resource.longitude.isFinite,
                  abs(resource.longitude) <= 180, abs(resource.latitude) <= maximumWebMercatorLatitude,
                  (1...768).contains(resource.width), (1...768).contains(resource.height) else { completion(nil); return }
            let size = CGSize(width: CGFloat(resource.width) + 1, height: CGFloat(resource.height) + 10)
            let z = 16
            let count = 1 << z
            let world = Double(count * 256)
            let latitude = adjustGMapLatitude(resource.latitude, offset: -10, zoom: 15)
            let x = (resource.longitude + 180) / 360 * world - Double(size.width) / 2
            let y = (1 - asinh(tan(latitude * .pi / 180)) / .pi) * world / 2 - Double(size.height) / 2
            let columns = Int(floor(x / 256))...Int(floor((x + Double(size.width)) / 256))
            let rows = Int(floor(y / 256))...Int(floor((y + Double(size.height)) / 256))
            let group = DispatchGroup()
            for column in columns {
                for row in rows where (0..<count).contains(row) {
                    let tileX = (column + count) % count
                    guard let request = resource.provider.tileRequest(x: tileX, y: row, zoom: z) else { continue }
                    let rect = CGRect(x: CGFloat(Double(column * 256) - x), y: CGFloat(Double(row * 256) - y), width: 256, height: 256)
                    group.enter()
                    let task = NortGramMapProvider.tileSession.dataTask(with: request) { data, response, _ in
                        self.queue.async {
                            defer { group.leave() }
                            if !self.cancelled, (response as? HTTPURLResponse)?.statusCode == 200,
                               let data, let image = UIImage(data: data) { self.images.append((image, rect)) }
                        }
                    }
                    self.tasks.append(task)
                    task.resume()
                }
            }
            group.notify(queue: self.queue) {
                self.tasks.removeAll()
                guard !self.cancelled else { return }
                guard self.images.count == columns.count * rows.count else { completion(nil); return }
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                let result = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                    for (image, rect) in self.images { image.draw(in: rect) }
                    let credit = resource.provider.credit as NSString
                    let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 11), .backgroundColor: UIColor.white, .foregroundColor: UIColor.black]
                    let width = max(1, size.width - 16)
                    let bounds = credit.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, attributes: attributes, context: nil)
                    credit.draw(in: CGRect(x: 8, y: max(0, size.height - ceil(bounds.height) - 13), width: width, height: ceil(bounds.height)), withAttributes: attributes)
                }
                completion(result.jpegData(compressionQuality: 0.9))
            }
        }
    }
}

private func fetchMapSnapshotResource(resource: MapSnapshotMediaResource) -> Signal<EngineMediaResource.Fetch.Result, EngineMediaResource.Fetch.Error> {
    guard resource.provider != .apple else { return appleMapSnapshot(resource: resource) }
    return Signal { subscriber in
        let tiles = NortGramTileSnapshot()
        let fallback = MetaDisposable()
        tiles.render(resource) { data in
            if let data {
                let file = EngineTempBox.shared.tempFile(fileName: "image.jpg")
                if (try? data.write(to: URL(fileURLWithPath: file.path), options: .atomic)) != nil {
                    subscriber.putNext(.moveTempFile(file: file))
                    subscriber.putCompletion()
                    return
                }
            }
            fallback.set(appleMapSnapshot(resource: resource).start(next: subscriber.putNext, error: subscriber.putError, completed: subscriber.putCompletion))
        }
        return ActionDisposable { tiles.cancel(); fallback.dispose() }
    }
}

private func appleMapSnapshot(resource: MapSnapshotMediaResource) -> Signal<EngineMediaResource.Fetch.Result, EngineMediaResource.Fetch.Error> {
    return Signal { subscriber in
        let disposable = MetaDisposable()
        
        Queue.concurrentDefaultQueue().async {
            let options = MKMapSnapshotter.Options()
            let latitude = adjustGMapLatitude(resource.latitude, offset: -10, zoom: 15)
            options.region = MKCoordinateRegion(center: CLLocationCoordinate2DMake(latitude, resource.longitude), span: MKCoordinateSpan(latitudeDelta: 0.003, longitudeDelta: 0.003))
            options.mapType = .standard
            options.pointOfInterestFilter = .excludingAll
            options.showsBuildings = true
            options.size = CGSize(width: CGFloat(resource.width + 1), height: CGFloat(resource.height + 10))
            options.scale = 2.0
            let snapshotter = MKMapSnapshotter(options: options)
            snapshotter.start(with: DispatchQueue.global(), completionHandler: { result, error in
                if let image = result?.image {
                    if let data = image.jpegData(compressionQuality: 0.9) {
                        let tempFile = EngineTempBox.shared.tempFile(fileName: "image.jpg")
                        if let _ = try? data.write(to: URL(fileURLWithPath: tempFile.path), options: .atomic) {
                            subscriber.putNext(.moveTempFile(file: tempFile))
                            subscriber.putCompletion()
                            return
                        }
                    }
                }
                subscriber.putError(.generic)
            })
            disposable.set(ActionDisposable {
                snapshotter.cancel()
            })
        }
        
        return disposable
    }
}

public func chatMapSnapshotData(engine: TelegramEngine, resource: MapSnapshotMediaResource) -> Signal<Data?, NoError> {
    return Signal<Data?, NoError> { subscriber in
        let dataDisposable = engine.resources.custom(
            id: resource.id.stringRepresentation,
            fetch: EngineMediaResource.Fetch {
                return fetchMapSnapshotResource(resource: resource)
            },
            cacheTimeout: .shortLived
        ).start(next: { next in
            if next.availableSize != 0 {
                subscriber.putNext(next.availableSize == 0 ? nil : try? Data(contentsOf: URL(fileURLWithPath: next.path), options: []))
            }
        }, error: subscriber.putError, completed: subscriber.putCompletion)
        
        return ActionDisposable {
            dataDisposable.dispose()
        }
    }
}

public func chatMapSnapshotImage(engine: TelegramEngine, resource: MapSnapshotMediaResource) -> Signal<(TransformImageArguments) -> DrawingContext?, NoError> {
    // Emit an initial `nil` so a caller-supplied `emptyColor` placeholder draws during the (async
    // MKMapSnapshotter) load instead of leaving the map area blank; the real snapshot data follows.
    let signal = Signal<Data?, NoError>.single(nil)
    |> then(chatMapSnapshotData(engine: engine, resource: resource))

    return signal |> map { fullSizeData in
        return { arguments in
            guard let context = DrawingContext(size: arguments.drawingSize, clear: true) else {
                return nil
            }
            
            var fullSizeImage: CGImage?
            if let fullSizeData = fullSizeData {
                let options = NSMutableDictionary()
                options[kCGImageSourceShouldCache as NSString] = false as NSNumber
                if let imageSource = CGImageSourceCreateWithData(fullSizeData as CFData, nil), let image = CGImageSourceCreateImageAtIndex(imageSource, 0, options as CFDictionary) {
                    fullSizeImage = image
                }
                
                if let fullSizeImage = fullSizeImage {
                    let drawingRect = arguments.drawingRect
                    var fittedSize = CGSize(width: CGFloat(fullSizeImage.width), height: CGFloat(fullSizeImage.height)).aspectFilled(drawingRect.size)
                    if abs(fittedSize.width - arguments.boundingSize.width).isLessThanOrEqualTo(CGFloat(1.0)) {
                        fittedSize.width = arguments.boundingSize.width
                    }
                    if abs(fittedSize.height - arguments.boundingSize.height).isLessThanOrEqualTo(CGFloat(1.0)) {
                        fittedSize.height = arguments.boundingSize.height
                    }
                    
                    let fittedRect = CGRect(origin: CGPoint(x: drawingRect.origin.x + (drawingRect.size.width - fittedSize.width) / 2.0, y: drawingRect.origin.y + (drawingRect.size.height - fittedSize.height) / 2.0), size: fittedSize)
                    
                    context.withFlippedContext { c in
                        c.setBlendMode(.copy)
                        if arguments.imageSize.width < arguments.boundingSize.width || arguments.imageSize.height < arguments.boundingSize.height {
                            c.fill(arguments.drawingRect)
                        }
                        
                        c.setBlendMode(.copy)
                        
                        c.interpolationQuality = .medium
                        c.draw(fullSizeImage, in: fittedRect)
                        
                        c.setBlendMode(.normal)
                    }
                } else {
                    context.withFlippedContext { c in
                        c.setBlendMode(.copy)
                        c.setFillColor((arguments.emptyColor ?? UIColor.white).cgColor)
                        c.fill(arguments.drawingRect)
                        
                        c.setBlendMode(.normal)
                    }
                }
            } else if let emptyColor = arguments.emptyColor {
                // No image yet (still loading) → fill the caller's placeholder color so the map area isn't
                // blank during the async snapshot fetch. Gated on `emptyColor`, so callers that don't opt in
                // keep the prior transparent loading state.
                context.withFlippedContext { c in
                    c.setBlendMode(.copy)
                    c.setFillColor(emptyColor.cgColor)
                    c.fill(arguments.drawingRect)

                    c.setBlendMode(.normal)
                }
            }

            addCorners(context, arguments: arguments)
            
            return context
        }
    }
}
