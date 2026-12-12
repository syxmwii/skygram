import Foundation

public struct AyuGramVideoSettings: Codable, Equatable {
    public var roundQuality: Int32 = 0
    public var roundFrameRate: Int32 = 30
    public var roundFromGallery = true
    public var videoBestQuality = false
    public var videoHighBitrate = false
    public var roundHEVC = false
    public var roundBitrateMbps: Int32 = 0
    public var rememberRoundCamera = false
    public var lastRoundCameraBack: Bool? = nil
    public var overrideStoryCamera = false
    public var storyFrontCamera = false
    public var cameraPhotoHD = false
    public var cameraJPEGQuality: Int32 = 93
    public var roundUltraWide = false
    public var roundKeepZoom = false
    public var roundBuiltInMicrophone = false
    public var askRoundCamera = false
    public var standardCameraSettings = true
    public var backVideoWidth: Int32 = 1920
    public var frontVideoWidth: Int32 = 1920
    public var backVideoFPS: Int32 = 30
    public var frontVideoFPS: Int32 = 30
    public var roundBitrateKbps: Int32 = 0

    public init() {}

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AyuGramVideoSettings()
        self.roundQuality = try container.decodeIfPresent(Int32.self, forKey: .roundQuality) ?? defaults.roundQuality
        self.roundFrameRate = try container.decodeIfPresent(Int32.self, forKey: .roundFrameRate) ?? defaults.roundFrameRate
        self.roundFromGallery = try container.decodeIfPresent(Bool.self, forKey: .roundFromGallery) ?? defaults.roundFromGallery
        self.videoBestQuality = try container.decodeIfPresent(Bool.self, forKey: .videoBestQuality) ?? defaults.videoBestQuality
        self.videoHighBitrate = try container.decodeIfPresent(Bool.self, forKey: .videoHighBitrate) ?? defaults.videoHighBitrate
        self.roundHEVC = try container.decodeIfPresent(Bool.self, forKey: .roundHEVC) ?? defaults.roundHEVC
        self.roundBitrateMbps = try container.decodeIfPresent(Int32.self, forKey: .roundBitrateMbps) ?? defaults.roundBitrateMbps
        self.rememberRoundCamera = try container.decodeIfPresent(Bool.self, forKey: .rememberRoundCamera) ?? false
        self.lastRoundCameraBack = try container.decodeIfPresent(Bool.self, forKey: .lastRoundCameraBack)
        self.overrideStoryCamera = try container.decodeIfPresent(Bool.self, forKey: .overrideStoryCamera) ?? false
        self.storyFrontCamera = try container.decodeIfPresent(Bool.self, forKey: .storyFrontCamera) ?? false
        self.cameraPhotoHD = try container.decodeIfPresent(Bool.self, forKey: .cameraPhotoHD) ?? false
        self.cameraJPEGQuality = try container.decodeIfPresent(Int32.self, forKey: .cameraJPEGQuality) ?? 93
        self.roundUltraWide = try container.decodeIfPresent(Bool.self, forKey: .roundUltraWide) ?? false
        self.roundKeepZoom = try container.decodeIfPresent(Bool.self, forKey: .roundKeepZoom) ?? false
        self.roundBuiltInMicrophone = try container.decodeIfPresent(Bool.self, forKey: .roundBuiltInMicrophone) ?? false
        self.askRoundCamera = try container.decodeIfPresent(Bool.self, forKey: .askRoundCamera) ?? false
        self.standardCameraSettings = try container.decodeIfPresent(Bool.self, forKey: .standardCameraSettings) ?? true
        self.backVideoWidth = try container.decodeIfPresent(Int32.self, forKey: .backVideoWidth) ?? 1920
        self.frontVideoWidth = try container.decodeIfPresent(Int32.self, forKey: .frontVideoWidth) ?? 1920
        self.backVideoFPS = try container.decodeIfPresent(Int32.self, forKey: .backVideoFPS) ?? 30
        self.frontVideoFPS = try container.decodeIfPresent(Int32.self, forKey: .frontVideoFPS) ?? 30
        self.roundBitrateKbps = try container.decodeIfPresent(Int32.self, forKey: .roundBitrateKbps) ?? defaults.roundBitrateKbps
    }

    public static let roundSides: [Int] = [480, 640]
    public func initialRoundCameraBack(choice: Bool?, defaultBack: Bool) -> Bool {
        return choice ?? (self.rememberRoundCamera ? (self.lastRoundCameraBack ?? defaultBack) : defaultBack)
    }
    public static let roundFrameRates: [Int32] = [30, 60, 120]
    public static let roundBitrateChoices: [Int32] = [0, 600, 800, 1000, 1200, 1400]
    public static let roundBitrateLimit = 1_400_000

    public var roundQualityIndex: Int32 {
        return max(0, min(Int32(AyuGramVideoSettings.roundSides.count - 1), self.roundQuality))
    }

    public var roundSide: Int {
        return AyuGramVideoSettings.roundSides[Int(self.roundQualityIndex)]
    }

    public var roundBitrateOverride: Int? {
        guard self.roundBitrateKbps > 0, AyuGramVideoSettings.roundBitrateChoices.contains(self.roundBitrateKbps) else {
            return nil
        }
        return Int(self.roundBitrateKbps) * 1000
    }

    public var roundFps: Double {
        return Double(AyuGramVideoSettings.roundFrameRates.contains(self.roundFrameRate) ? self.roundFrameRate : 30)
    }

    public var roundIsOverridden: Bool {
        return self.roundSide != 480 || self.roundFps > 30.0
    }

    public func roundBitrate(side: Int, fps: Double) -> Int {
        if let roundBitrateOverride = self.roundBitrateOverride {
            return roundBitrateOverride
        }
        let area = Double(side * side) / Double(480 * 480)
        let motion = fps > 30.0 ? pow(fps / 30.0, 0.6) : 1.0
        let value = 1_200_000.0 * area * motion
        return Int(min(Double(AyuGramVideoSettings.roundBitrateLimit), max(1_000_000.0, value)))
    }
}

/// A choice applies to the next video message only and is never persisted.
public enum SkygramRoundCameraChoice {
    public static var nextIsBack: Bool?
    public static func consume() -> Bool? {
        let value = nextIsBack
        nextIsBack = nil
        return value
    }
}

public final class AyuGramVideoSettingsStore {
    public static let shared = AyuGramVideoSettingsStore()

    private let defaults: UserDefaults
    private let lock = NSLock()
    private let key = "swiftgram.ayuGram.video.v1"
    private var cache: AyuGramVideoSettings?

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var value: AyuGramVideoSettings {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.readValue()
    }

    private func readValue() -> AyuGramVideoSettings {
        if let cache = self.cache {
            return cache
        }
        let value = self.defaults.data(forKey: self.key).flatMap { try? JSONDecoder().decode(AyuGramVideoSettings.self, from: $0) } ?? AyuGramVideoSettings()
        self.cache = value
        return value
    }

    public func update(_ transform: (inout AyuGramVideoSettings) -> Void) {
        self.lock.lock()
        var value = self.readValue()
        transform(&value)
        if let data = try? JSONEncoder().encode(value) {
            self.defaults.set(data, forKey: self.key)
        }
        self.cache = value
        self.lock.unlock()
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    }
}

public extension AyuGramSettings {
    var video: AyuGramVideoSettings {
        return AyuGramVideoSettingsStore.shared.value
    }

    func updateVideo(_ transform: (inout AyuGramVideoSettings) -> Void) {
        AyuGramVideoSettingsStore.shared.update(transform)
    }
}

/// Shared with the legacy Objective-C media picker and converter.
public enum SkygramAlwaysHD {
    public static let key = "skygram.alwaysHD"

    public static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set {
            UserDefaults.standard.set(newValue, forKey: key)
            NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
        }
    }
}
