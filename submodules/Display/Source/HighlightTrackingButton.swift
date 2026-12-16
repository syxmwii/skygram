import UIKit
import AudioToolbox
import AVFoundation
import AppBundle

public enum SkygramTapSound {
    private static let key = "skygram.tapSound.preset"
    private static let customKey = "skygram.tapSound.customFile"
    private static let names = ["skygram_tap_soft", "skygram_tap_glass", "skygram_tap_pop"]
    private static var customSound: (name: String, id: SystemSoundID)?
    private static let sounds: [SystemSoundID?] = names.map { name in
        guard let url = getAppBundle().url(forResource: name, withExtension: "wav") else { return nil }
        var sound: SystemSoundID = 0
        return AudioServicesCreateSystemSoundID(url as CFURL, &sound) == noErr ? sound : nil
    }

    public static var preset: Int {
        get {
            guard UserDefaults.standard.object(forKey: key) != nil else { return 1 }
            return max(0, min(4, UserDefaults.standard.integer(forKey: key)))
        }
        set { UserDefaults.standard.set(max(0, min(4, newValue)), forKey: key) }
    }

    private static var customDirectory: URL? {
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("SkygramTapSounds", isDirectory: true)
    }

    public static var hasCustomSound: Bool {
        guard let directory = customDirectory, let name = UserDefaults.standard.string(forKey: customKey), name == URL(fileURLWithPath: name).lastPathComponent else { return false }
        return FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path)
    }

    public enum ImportError: Error { case unsupported }

    public static func importSound(from source: URL) throws {
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        let ext = source.pathExtension.lowercased()
        guard ["wav", "aif", "aiff", "caf"].contains(ext), let directory = customDirectory else { throw ImportError.unsupported }
        let file = try AVAudioFile(forReading: source)
        let format = file.fileFormat.streamDescription.pointee.mFormatID
        let sampleRate = file.fileFormat.sampleRate
        guard (format == kAudioFormatLinearPCM || format == kAudioFormatAppleIMA4), sampleRate > 0.0,
              file.length > 0, Double(file.length) / sampleRate <= 30.0 else { throw ImportError.unsupported }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = UUID().uuidString + "." + ext
        let destination = directory.appendingPathComponent(name)
        try FileManager.default.copyItem(at: source, to: destination)
        var sound: SystemSoundID = 0
        guard AudioServicesCreateSystemSoundID(destination as CFURL, &sound) == noErr else {
            try? FileManager.default.removeItem(at: destination)
            throw ImportError.unsupported
        }
        let previousName = UserDefaults.standard.string(forKey: customKey)
        if let old = customSound { let _ = AudioServicesDisposeSystemSoundID(old.id) }
        customSound = (name, sound)
        UserDefaults.standard.set(name, forKey: customKey)
        preset = 4
        if let previousName, previousName == URL(fileURLWithPath: previousName).lastPathComponent {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(previousName))
        }
    }

    private static var lastTap: TimeInterval = -.infinity

    public static func play() {
        let value = preset
        guard value > 0 else { return }
        // A control and its containing list can both handle the same tap.
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastTap >= 0.045 else { return }
        lastTap = now
        if value == 4 {
            guard hasCustomSound, let directory = customDirectory, let name = UserDefaults.standard.string(forKey: customKey) else { return }
            if customSound?.name != name {
                if let old = customSound { let _ = AudioServicesDisposeSystemSoundID(old.id) }
                var sound: SystemSoundID = 0
                guard AudioServicesCreateSystemSoundID(directory.appendingPathComponent(name) as CFURL, &sound) == noErr else { customSound = nil; return }
                customSound = (name, sound)
            }
            if let sound = customSound?.id { AudioServicesPlaySystemSound(sound) }
            return
        }
        guard let sound = sounds[value - 1] else { return }
        AudioServicesPlaySystemSound(sound)
    }
}

open class HighlightTrackingButton: UIButton {
    private var internalHighlighted = false
    
    public var internalHighligthedChanged: (Bool) -> Void = { _ in }
    public var highligthedChanged: (Bool) -> Void = { _ in }
    /// Called while the finger moves during tracking, in window coordinates.
    public var skygramDragChanged: ((CGPoint) -> Void)?
    public var skygramTrackingEnded: ((CGPoint) -> Void)?
    
    override public init(frame: CGRect) {
        super.init(frame: frame)
    }
    
    required public init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    open override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        if !self.internalHighlighted {
            self.internalHighlighted = true
            self.highligthedChanged(true)
            self.internalHighligthedChanged(true)
        }
        
        let result = super.beginTracking(touch, with: event)
        if result { SkygramTapSound.play() }
        return result
    }
    
    open override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let point = touch.location(in: nil)
        self.skygramDragChanged?(point)
        return super.continueTracking(touch, with: event)
    }

    open override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        if let touch {
            self.skygramTrackingEnded?(touch.location(in: nil))
        }
        if self.internalHighlighted {
            self.internalHighlighted = false
            self.highligthedChanged(false)
            self.internalHighligthedChanged(false)
        }
        
        super.endTracking(touch, with: event)
    }
    
    open override func cancelTracking(with event: UIEvent?) {
        if self.internalHighlighted {
            self.internalHighlighted = false
            self.highligthedChanged(false)
            self.internalHighligthedChanged(false)
        }
        
        super.cancelTracking(with: event)
    }
    
    open override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if self.internalHighlighted {
            self.internalHighlighted = false
            self.highligthedChanged(false)
            self.internalHighligthedChanged(false)
        }
        
        super.touchesCancelled(touches, with: event)
    }
}
