import Foundation

/// A pack only maps existing symbol names. No executable content or remote assets.
public struct SkygramIconPack: Codable {
    public let name: String
    public let symbols: [String: String]
    private static let key = "skygram.icons.custom.v1"

    public static let example = SkygramIconPack(name: "Orbit", symbols: [
        "magnifyingglass": "magnifyingglass.circle", "music.note": "music.note.list",
        "heart": "star", "heart.fill": "star.fill", "waveform": "waveform.circle",
        "arrow.down.circle": "icloud.and.arrow.down", "gearshape": "slider.horizontal.3",
        "person.crop.circle": "person.circle", "bookmark": "bookmark.circle"
    ])

    public static func read(_ bytes: Data) -> SkygramIconPack? {
        guard bytes.count <= 32768, let pack = try? JSONDecoder().decode(Self.self, from: bytes),
              !pack.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              pack.name.count <= 32, !pack.name.contains(where: { $0.isNewline }),
              (1...256).contains(pack.symbols.count) else { return nil }
        for (symbol, replacement) in pack.symbols {
            for name in [symbol, replacement] {
                guard (1...80).contains(name.utf8.count),
                      name.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 46 }) else { return nil }
            }
        }
        return pack
    }

    public static var installed: SkygramIconPack? {
        UserDefaults.standard.data(forKey: key).flatMap { read($0) }
    }
    public static let androidSymbols = [
        "msg_search": "magnifyingglass", "msg_notifications": "bell", "msg_delete": "trash",
        "msg_share": "square.and.arrow.up", "msg_info": "info.circle", "msg_settings": "gearshape",
        "msg_groups": "person.2", "msg_photos": "photo", "msg_saved": "bookmark", "ic_lock_header": "lock",
        "msg_openprofile": "person.crop.circle", "msg_download": "arrow.down.circle", "msg_stats": "chart.bar.fill",
        "msg_folders_music": "music.note", "msg_audio": "waveform", "msg_fave": "heart", "msg_fave_filled": "heart.fill",
        "msg_discussion": "text.bubble", "msg_customize": "slider.horizontal.3", "msg_view_file": "doc"
    ]

    public static func metadata(_ data: Data) -> (String, [String: String])? {
        guard data.count <= 524288, let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let title = root["packName"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              title.count <= 64, !title.contains(where: { $0.isNewline }),
              let map = root["icons"] as? [String: String], map.count <= 5000 else { return nil }
        var result: [String: String] = [:]
        for (resource, symbol) in androidSymbols {
            guard let path = map[resource], path.utf8.count <= 200,
                  !path.hasPrefix("/"), !path.contains(".."), !path.contains("\\"), !path.contains("\0"),
                  ["png", "svg"].contains((path as NSString).pathExtension.lowercased()) else { continue }
            result[symbol] = path
        }
        return result.isEmpty ? nil : (String(title.prefix(32)), result)
    }

    public static func bitmap(_ name: String) -> Data? {
        UserDefaults.standard.data(forKey: "skygram.icons.image." + name)
    }

    public static func importImages(name: String, images: [String: Data]) {
        let map = Dictionary(uniqueKeysWithValues: images.keys.map { ($0, $0) })
        SkygramIconPack(name: name, symbols: map).install(images: images)
    }

    public func install(images: [String: Data] = [:]) {
        guard let data = try? JSONEncoder().encode(self), Self.read(data) != nil else { return }
        for name in Self.androidSymbols.values {
            UserDefaults.standard.set(images[name], forKey: "skygram.icons.image." + name)
        }
        UserDefaults.standard.set(data, forKey: Self.key)
        UserDefaults.standard.set(4, forKey: "skygram.iconPack")
        NotificationCenter.default.post(name: DesignStyle.didChange, object: nil)
    }
}
