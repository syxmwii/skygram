import Foundation
import Network

/// Disables the proxy automatically on the networks the user picks.
public final class SkygramProxyConditions {
    public static let didChange = Notification.Name("Skygram.ProxyConditions.didChange")

    private static let disableWiFiKey = "skygram.proxy.disableOnWiFi"
    private static let disableCellularKey = "skygram.proxy.disableOnCellular"
    private static let disableVPNKey = "skygram.proxy.disableOnVPN"

    public static var disableOnWiFi: Bool {
        get { UserDefaults.standard.bool(forKey: disableWiFiKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: disableWiFiKey)
            postChange()
        }
    }

    public static var disableOnCellular: Bool {
        get { UserDefaults.standard.bool(forKey: disableCellularKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: disableCellularKey)
            postChange()
        }
    }

    public static var disableOnVPN: Bool {
        get { UserDefaults.standard.bool(forKey: disableVPNKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: disableVPNKey)
            postChange()
        }
    }

    public static var hasRules: Bool {
        return disableOnWiFi || disableOnCellular || disableOnVPN
    }

    private struct State: Equatable {
        var wifi = false
        var cellular = false
        var vpn = false
    }

    private static let lock = NSLock()
    private static var state = State()
    private static let monitor = NWPathMonitor()
    private static let queue = DispatchQueue(label: "skygram.proxy.conditions")
    private static var started = false

    public static func start() {
        lock.lock()
        let needsStart = !started
        started = true
        lock.unlock()
        guard needsStart else { return }
        monitor.pathUpdateHandler = { path in
            let next = State(
                wifi: path.usesInterfaceType(.wifi),
                cellular: path.usesInterfaceType(.cellular),
                vpn: path.usesInterfaceType(.other)
            )
            lock.lock()
            let changed = next != state
            state = next
            lock.unlock()
            if changed {
                postChange()
            }
        }
        monitor.start(queue: queue)
    }

    public static var shouldBypassProxy: Bool {
        guard hasRules else { return false }
        start()
        lock.lock()
        let snapshot = state
        lock.unlock()
        if disableOnWiFi && snapshot.wifi {
            return true
        }
        if disableOnCellular && snapshot.cellular {
            return true
        }
        if disableOnVPN && snapshot.vpn {
            return true
        }
        return false
    }

    private static func postChange() {
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}
