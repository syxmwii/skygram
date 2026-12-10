import Foundation
import CryptoKit

public struct SkygramLocalFolder: Codable, Equatable {
    public var id: String
    public var name: String
    public var color: Int
    public var peers: [Int64]
    public var passwordSalt: String?
    public var passwordHash: String?

    public var isProtected: Bool {
        return self.passwordHash != nil
    }
}

public enum SkygramLocalFolders {
    public static let didChange = Notification.Name("SkygramLocalFoldersDidChange")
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
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: SkygramLocalFolders.didChange, object: nil)
        }
    }
    @discardableResult public static func create(name: String, account: Int64, peer: Int64, code: String? = nil) -> Bool {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 50 else { return false }
        var salt: String?
        var hash: String?
        if let code, !code.isEmpty {
            let newSalt = UUID().uuidString
            salt = newSalt
            hash = hash(code: code, salt: newSalt)
        }
        change(account: account) { $0.append(SkygramLocalFolder(id: UUID().uuidString, name: title, color: 0, peers: [peer], passwordSalt: salt, passwordHash: hash)) }
        return true
    }

    private static func hash(code: String, salt: String, iterations: Int = 12000) -> String {
        var digest = Data((salt + code).utf8)
        for _ in 0 ..< iterations {
            digest = Data(SHA256.hash(data: digest))
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func setPassword(_ code: String?, id: String, account: Int64) {
        var salt: String?
        var hash: String?
        if let code, !code.isEmpty {
            let newSalt = UUID().uuidString
            salt = newSalt
            hash = self.hash(code: code, salt: newSalt)
        }
        change(account: account) { folders in
            guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
            folders[index].passwordSalt = salt
            folders[index].passwordHash = hash
        }
    }

    public static func isProtected(id: String, account: Int64) -> Bool {
        return folders(account: account).first(where: { $0.id == id })?.isProtected ?? false
    }

    public static func verify(code: String, id: String, account: Int64) -> Bool {
        guard let folder = folders(account: account).first(where: { $0.id == id }), let salt = folder.passwordSalt, let stored = folder.passwordHash else {
            return false
        }
        return hash(code: code, salt: salt) == stored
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
