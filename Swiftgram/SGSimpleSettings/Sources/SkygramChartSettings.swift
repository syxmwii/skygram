import Foundation

public enum SkygramChartSettings {
    public static var light: Bool {
        get { UserDefaults.standard.bool(forKey: "skygram.charts.light") }
        set { UserDefaults.standard.set(newValue, forKey: "skygram.charts.light") }
    }

    public static func index(x: Double, width: Double, count: Int) -> Int? {
        guard x.isFinite, width.isFinite, width > 0, count > 0 else { return nil }
        return min(count - 1, Int(max(0, min(1, x / width)) * Double(count)))
    }
}
