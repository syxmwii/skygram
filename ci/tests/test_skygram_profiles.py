"""Portable checks of profile rollback, validation and settings file round trips."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

SOURCES = Path(__file__).resolve().parents[2] / "Swiftgram/SGSimpleSettings/Sources"


class SettingsProfiles(unittest.TestCase):
    @unittest.skipUnless(shutil.which("swift"), "Swift interpreter unavailable")
    def test_roundtrip(self):
        profile = (SOURCES / "SkygramSettingsProfiles.swift").read_text()
        backup = (SOURCES / "AyuGramSettingsBackup.swift").read_text()
        # Isolate all defaults and replace app-specific notification consumers on Linux.
        stubs = """
import Foundation
public enum DesignStyle: String {
    case classic, nothing, materialExpressive, iMessage
    static let didChange = Notification.Name("design")
}
let APP_GROUP_IDENTIFIER = UUID().uuidString
let storage = UserDefaults(suiteName: UUID().uuidString)!
struct SGSimpleSettings {
    enum Keys: String {
        case regDateCache, primaryUserId, status, dismissedSGSuggestions, canUseStealthMode
        case duckyAppIconAvailable, canUseNY, lastAccountFolders
    }
}
enum Notifications {
    static let didChange = Notification.Name("fixture")
    static func reloadFromStore() {}
}
#if os(Linux)
extension URL {
    func startAccessingSecurityScopedResource() -> Bool { false }
    func stopAccessingSecurityScopedResource() {}
}
#endif
"""
        for name in ["SkygramSwipeSettings", "SkygramGlassSettings",
                     "SkygramLocalFolders", "SkygramVisualStyle", "AyuGramSettings",
                     "AyuGramSending", "AyuGramTabBarLayout"]:
            stubs += "typealias " + name + " = Notifications\n"
        profile += "\n" + (SOURCES / "SkygramWidgetsSettings.swift").read_text()
        profile += "\n" + (SOURCES / "SkygramSchedule.swift").read_text()
        script = (profile + "\n" + backup).replace("UserDefaults.standard", "storage")
        script = script.replace("storedValues(.standard, domain: Bundle.main.bundleIdentifier", "storedValues(storage, domain: nil")
        checks = """
typealias Profiles = SkygramSettingsProfiles
let key = "skygram.designMix.tabBar"
SkygramSchedule.current.enabled = true
storage.set(true, forKey: "skygram.quickLock")
let secs = "skygram.messageTime.showSeconds"
let secret = "skygram.lockedChats.v1.123"
storage.set([1], forKey: secret)
let localOnly = ["skygram.contactNote.v1.1.2", "skygram.vmusic.stats.v1.1", "skygram.vmusic.statsEnabled.v1.1", "skygram.profile.undo.v1"]
for key in localOnly { storage.set("private", forKey: key) }
storage.set(false, forKey: "skygram.features.notes")
storage.set("iMessage", forKey: key)
storage.set(true, forKey: "skygram.designMix.enabled")
storage.set("nothing", forKey: "skygram.designMix.chatList")
storage.set("materialExpressive", forKey: "skygram.designMix.music")
storage.set("nothing", forKey: "skygram.designMix.player")
storage.set(false, forKey: "skygram.features.localPins")
storage.set("materialExpressive", forKey: "skygram.designMix.messages")
storage.set(84, forKey: "skygram.detail.topLeft")
storage.set(2, forKey: "skygram.sendStyle")
SkygramWidgetsSettings.order = Array(SkygramWidgetsSettings.identifiers.reversed())
SkygramWidgetsSettings.cycleSize("music")
SkygramWidgetsSettings.setEvent("Local only", account: 1, date: Date())
Profiles.reactionTemplate = ["🔥", "👍"]
for invalid in [["🔥", "🔥"], ["peer:123"], Array(Profiles.reactionChoices.prefix(7))] {
    precondition(!Profiles.canTransfer("skygram.reactions.template", value: invalid))
    Profiles.reactionTemplate = invalid
    precondition(Profiles.reactionTemplate == ["🔥", "👍"])
}
let theme = Profiles.themeData()!
Profiles.reactionTemplate = ["❤"]
let oldTheme = try JSONSerialization.data(withJSONObject: ["format": "Skygram/1", "values": ["skygram.sendStyle": 1]])
let beforeLegacyImport = Profiles.themeData()!
Profiles.applyTheme(oldTheme)
precondition(Profiles.reactionTemplate == ["❤"])
precondition(SkygramWidgetsSettings.order.first == "music" && SkygramWidgetsSettings.size("music") == 2)
Profiles.applyTheme(beforeLegacyImport)
precondition(Profiles.validTheme(theme))
let root = try JSONSerialization.jsonObject(with: theme) as! [String: Any]
let visual = root["values"] as! [String: Any]
precondition(visual[secret] == nil && visual["skygram.quickLock"] == nil && visual["skygram.features.notes"] == nil)
precondition(visual["skygram.detail.topLeft"] as? Int == 84)
precondition(!String(decoding: theme, as: UTF8.self).contains("Local only"))
precondition(visual["skygram.widgets.size.music"] as? Int == 2)
precondition(!Profiles.canTransfer("skygram.widgets.order", value: ["music", "music"]))
precondition(!Profiles.canTransfer("skygram.widgets.size.music", value: 3))
SkygramWidgetsSettings.cycleSize("music")
SkygramWidgetsSettings.order = SkygramWidgetsSettings.identifiers
for invalid in [[secret: 1], ["skygram.sendStyle": 5], ["skygram.detail.topLeft": 101]] {
    let bad = try JSONSerialization.data(withJSONObject: ["format": "Skygram/1", "values": invalid])
    precondition(!Profiles.validTheme(bad))
}
precondition(!Profiles.validTheme(Data(count: 32769)))
storage.set(20, forKey: "skygram.detail.topLeft")
Profiles.applyTheme(theme)
precondition(Profiles.reactionTemplate == ["🔥", "👍"])
precondition(storage.integer(forKey: "skygram.detail.topLeft") == 84)
precondition(SkygramWidgetsSettings.order.first == "music" && SkygramWidgetsSettings.size("music") == 2)
Profiles.applyTheme(storage.data(forKey: "skygram.theme.previous")!)
precondition(Profiles.reactionTemplate == ["❤"])
precondition(storage.integer(forKey: "skygram.detail.topLeft") == 20 && storage.bool(forKey: "skygram.quickLock"))
precondition(SkygramWidgetsSettings.order.first == "currency" && SkygramWidgetsSettings.size("music") == 0)
Profiles.save(.night)
Profiles.apply(.work)
precondition(storage.bool(forKey: secs))
Profiles.undo()
precondition(!Profiles.canUndo && storage.object(forKey: secs) == nil)
let result = try AyuGramSettingsBackup.export(includeFiles: false, build: "test")
let payload = try AyuGramSettingsBackup.read(result.0)
let values = payload["standard"] as! [String: Any]
precondition(localOnly.allSatisfy { values[$0] == nil })
precondition(values["skygram.features.notes"] as? Bool == false)
precondition(values["skygram.features.localPins"] as? Bool == false)
precondition(values["skygram.designMix.music"] as? String == "materialExpressive")
precondition(values["skygram.designMix.player"] as? String == "nothing")
precondition(values[secret] == nil && values[key] as? String == "iMessage")
precondition(values["skygram.profile.v1.night"] != nil)
precondition(values["skygram.reactions.template"] as? [String] == ["❤"])
SkygramSchedule.current.enabled = false
storage.set(false, forKey: "skygram.quickLock")
Profiles.reset(.night)
storage.set("classic", forKey: key)
storage.set("iMessage", forKey: "skygram.designMix.profile")
storage.set(false, forKey: "skygram.designMix.enabled")
_ = AyuGramSettingsBackup.apply(payload)
precondition(SkygramSchedule.current.enabled && storage.bool(forKey: "skygram.quickLock"))
var invalidSchedule = SkygramSchedule.current
invalidSchedule.dayHour = invalidSchedule.nightHour
let badData = try JSONEncoder().encode(invalidSchedule)
precondition(!Profiles.canTransfer("skygram.schedule.v1", value: badData))
precondition(storage.bool(forKey: "skygram.designMix.enabled"))
precondition(storage.string(forKey: "skygram.designMix.profile") == nil)
precondition(storage.string(forKey: "skygram.designMix.messages") == "materialExpressive")
precondition(storage.string(forKey: "skygram.designMix.chatList") == "nothing")
storage.set("nothing", forKey: key)
Profiles.apply(.night)
precondition(storage.string(forKey: key) == "iMessage")
let invalid: [String: Any] = [
    key: "unknown", "skygram.widgets.enabled": "true", "skygram.tapSound.preset": 11,
    "skygram.profile.v1.work": [secret: ["1"]], "skygram.visualStyle.accent.v1.material": 8,
    "skygram.swipe.order": ["reply", "reply"], "skygram.vmusic.history.v1.1": Data()
]
precondition(AyuGramSettingsBackup.apply(["standard": invalid]).settings == 0)
precondition(AyuGramSettingsBackup.apply(["group": [key: "nothing"]]).settings == 0)
precondition(!Profiles.isSaved(.work))
Profiles.enabled = false
Profiles.apply(.work)
precondition(!storage.bool(forKey: secs))
try FileManager.default.removeItem(at: result.0.deletingLastPathComponent())
"""
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "main.swift"
            path.write_text(stubs + script + checks)
            subprocess.run(["swift", str(path)], check=True, timeout=30)
