import Foundation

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
    public static var showAsTabs: Bool {
        get { UserDefaults.standard.object(forKey: "skygram.folderTabs") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "skygram.folderTabs")
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    // Negative ids belong to the presentation layer only. -1 is Telegram's All Chats sentinel.
    public static func tabFolders(account: Int64) -> [(Int32, SkygramLocalFolder)] {
        guard showAsTabs else { return [] }
        var used = Set<Int32>()
        return folders(account: account).filter { !$0.isProtected }.map { folder in
            let hash = folder.id.utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
            var id = -2 - Int32(hash & 0x3fffffff)
            while !used.insert(id).inserted { id -= 1 }
            return (id, folder)
        }
    }

    public static var showInChatList: Bool {
        get { UserDefaults.standard.object(forKey: "skygram.folderShortcut") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "skygram.folderShortcut")
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    public static let didChange = Notification.Name("SkygramLocalFoldersDidChange")
    private static let lock = NSLock()
    private static var counts: [Int64: Int] = [:]

    public static func count(account: Int64) -> Int {
        lock.lock()
        defer { lock.unlock() }
        if let count = counts[account] { return count }
        let count = read(account).count
        counts[account] = count
        return count
    }
    private static func key(_ account: Int64) -> String { "skygram.localFolders.v1.\(account)" }
    private static func read(_ account: Int64) -> [SkygramLocalFolder] {
        var result = UserDefaults.standard.data(forKey: key(account)).flatMap { try? JSONDecoder().decode([SkygramLocalFolder].self, from: $0) } ?? []
        for index in result.indices { result[index].peers.removeAll { $0 == 0 } }
        return result
    }
    public static func folders(account: Int64) -> [SkygramLocalFolder] {
        lock.lock()
        defer { lock.unlock() }
        return read(account)
    }
    public static func protectedPeers(account: Int64) -> Set<Int64> {
        var peers = Set<Int64>()
        for folder in folders(account: account) where folder.isProtected { peers.formUnion(folder.peers) }
        return peers
    }
    private static func change(account: Int64, _ edit: (inout [SkygramLocalFolder]) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        var folders = read(account)
        edit(&folders)
        guard let data = try? JSONEncoder().encode(folders) else { return }
        UserDefaults.standard.set(data, forKey: key(account))
        counts[account] = folders.count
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
            hash = SkygramLocalFolders.hash(code: code, salt: newSalt)
        }
        change(account: account) { $0.append(SkygramLocalFolder(id: UUID().uuidString, name: title, color: 0, peers: peer == 0 ? [] : [peer], passwordSalt: salt, passwordHash: hash)) }
        return true
    }

    private static func hash(code: String, salt: String, iterations: Int = 12000) -> String {
        var digest = Data((salt + code).utf8)
        for _ in 0 ..< iterations {
            digest = sha256(digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Self-contained SHA-256: CryptoKit is unavailable to the portable CI checks and adds nothing here.
    private static func sha256(_ input: Data) -> Data {
        let k: [UInt32] = [
            0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
            0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
            0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
            0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
            0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
            0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
            0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
            0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
        ]
        var h: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
        var message = [UInt8](input)
        let bitLength = UInt64(message.count) * 8
        message.append(0x80)
        while message.count % 64 != 56 {
            message.append(0)
        }
        for shift in stride(from: 56, through: 0, by: -8) {
            message.append(UInt8((bitLength >> UInt64(shift)) & 0xff))
        }
        var w = [UInt32](repeating: 0, count: 64)
        for chunk in stride(from: 0, to: message.count, by: 64) {
            for index in 0 ..< 16 {
                let base = chunk + index * 4
                w[index] = (UInt32(message[base]) << 24) | (UInt32(message[base + 1]) << 16) | (UInt32(message[base + 2]) << 8) | UInt32(message[base + 3])
            }
            for index in 16 ..< 64 {
                let s0 = rotr(w[index - 15], 7) ^ rotr(w[index - 15], 18) ^ (w[index - 15] >> 3)
                let s1 = rotr(w[index - 2], 17) ^ rotr(w[index - 2], 19) ^ (w[index - 2] >> 10)
                w[index] = w[index - 16] &+ s0 &+ w[index - 7] &+ s1
            }
            var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7]
            for index in 0 ..< 64 {
                let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                let ch = (e & f) ^ (~e & g)
                let temp1 = hh &+ s1 &+ ch &+ k[index] &+ w[index]
                let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let temp2 = s0 &+ maj
                hh = g; g = f; f = e; e = d &+ temp1
                d = c; c = b; b = a; a = temp1 &+ temp2
            }
            h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ d
            h[4] = h[4] &+ e; h[5] = h[5] &+ f; h[6] = h[6] &+ g; h[7] = h[7] &+ hh
        }
        var result = Data()
        for value in h {
            result.append(UInt8((value >> 24) & 0xff))
            result.append(UInt8((value >> 16) & 0xff))
            result.append(UInt8((value >> 8) & 0xff))
            result.append(UInt8(value & 0xff))
        }
        return result
    }

    private static func rotr(_ value: UInt32, _ amount: UInt32) -> UInt32 {
        return (value >> amount) | (value << (32 - amount))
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
    public static func updateSelection(_ selected: [Int64], replacing previous: Set<Int64>, id: String, account: Int64) {
        change(account: account) { folders in
            guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
            let chosen = Set(selected)
            folders[index].peers.removeAll { previous.contains($0) && !chosen.contains($0) }
            var existing = Set(folders[index].peers)
            for peer in selected where peer != 0 && !previous.contains(peer) && existing.insert(peer).inserted {
                folders[index].peers.append(peer)
            }
        }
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
    public static func rename(_ name: String, id: String, account: Int64) {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 50 else { return }
        change(account: account) { folders in
            guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
            folders[index].name = title
        }
    }
    public static func move(id: String, by offset: Int, account: Int64) {
        change(account: account) { folders in
            guard let index = folders.firstIndex(where: { $0.id == id }), folders.indices.contains(index + offset) else { return }
            folders.swapAt(index, index + offset)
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
