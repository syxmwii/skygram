import Foundation

public struct SkygramLocalFolder: Codable, Equatable {
    public var id: String
    public var name: String
    public var color: Int
    public var peers: [Int64]
}

public enum SkygramLocalFolders {
    private static let lock = NSLock()
    private static func key(_ account: Int64) -> String { "skygram.localFolders.v1.\(account)" }
    private static func read(_ account: Int64) -> [SkygramLocalFolder] {
        return UserDefaults.standard.data(forKey: key(account)).flatMap { try? JSONDecoder().decode([SkygramLocalFolder].self, from: $0) } ?? []
    }
    public static func folders(account: Int64) -> [SkygramLocalFolder] {
        lock.lock()
        defer { lock.unlock() }
        return read(account)
    }
    private static func change(account: Int64, _ edit: (inout [SkygramLocalFolder]) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        var folders = read(account)
        edit(&folders)
        if let data = try? JSONEncoder().encode(folders) { UserDefaults.standard.set(data, forKey: key(account)) }
    }
    @discardableResult public static func create(name: String, account: Int64, peer: Int64) -> Bool {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 50 else { return false }
        change(account: account) { $0.append(SkygramLocalFolder(id: UUID().uuidString, name: title, color: 0, peers: [peer])) }
        return true
    }
    public static func toggle(peer: Int64, id: String, account: Int64) {
        change(account: account) { folders in
            guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
            if folders[index].peers.contains(peer) { folders[index].peers.removeAll { $0 == peer } }
            else { folders[index].peers.insert(peer, at: 0) }
        }
    }
    public static func setColor(_ color: Int, id: String, account: Int64) {
        change(account: account) { folders in
            guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
            folders[index].color = max(0, min(5, color))
        }
    }
    public static func moveFirst(id: String, account: Int64) {
        change(account: account) { folders in
            guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
            let folder = folders.remove(at: index)
            folders.insert(folder, at: 0)
        }
    }
    public static func remove(id: String, account: Int64) {
        change(account: account) { $0.removeAll { $0.id == id } }
    }
}
