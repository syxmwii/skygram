import UIKit
import AudioToolbox
import AppBundle

public enum SkygramTapSound {
    private static let key = "skygram.tapSound.preset"
    private static let names = ["skygram_tap_soft", "skygram_tap_glass", "skygram_tap_pop"]
    private static let sounds: [SystemSoundID?] = names.map { name in
        guard let url = getAppBundle().url(forResource: name, withExtension: "wav") else { return nil }
        var sound: SystemSoundID = 0
        return AudioServicesCreateSystemSoundID(url as CFURL, &sound) == noErr ? sound : nil
    }

    public static var preset: Int {
        get { max(0, min(names.count, UserDefaults.standard.integer(forKey: key))) }
        set { UserDefaults.standard.set(max(0, min(names.count, newValue)), forKey: key) }
    }

    public static func play() {
        let value = preset
        guard value > 0, let sound = sounds[value - 1] else { return }
        AudioServicesPlaySystemSound(sound)
    }
}

open class HighlightTrackingButton: UIButton {
    private var internalHighlighted = false
    
    public var internalHighligthedChanged: (Bool) -> Void = { _ in }
    public var highligthedChanged: (Bool) -> Void = { _ in }
    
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
    
    open override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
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
