import Foundation

public enum AyuGramSettingsBackupError: Error {
    case unreadable
    case wrongFormat
    case newerVersion
    case writeFailed
}

public struct AyuGramSettingsBackupSummary {
    public let settings: Int
    public let files: Int
    public let skippedFiles: Int
}

public enum AyuGramSettingsBackup {
    public static let fileExtension = "ayugramconfig"
    private static let format = "ayugram.settings"
    private static let version = 1
    private static let maxFileSize = 60 * 1024 * 1024
    private static let maxTotalSize = 250 * 1024 * 1024
    private static let fileDirectories = ["AyuGramAppearance", "AyuBadges", "AyuFonts", "AyuRoundDesign", "AyuCustomIcon", "ayugram-plugins"]
    private static let skippedSubdirectories = ["AyuFonts/Bundled"]

    private static let excludedSimpleKeys: Set<String> = [
        SGSimpleSettings.Keys.regDateCache.rawValue,
        SGSimpleSettings.Keys.primaryUserId.rawValue,
        SGSimpleSettings.Keys.status.rawValue,
        SGSimpleSettings.Keys.dismissedSGSuggestions.rawValue,
        SGSimpleSettings.Keys.canUseStealthMode.rawValue,
        SGSimpleSettings.Keys.duckyAppIconAvailable.rawValue,
        SGSimpleSettings.Keys.canUseNY.rawValue,
        SGSimpleSettings.Keys.lastAccountFolders.rawValue
    ]

    private static let blockedFragments: [String] = [
        "token", "secret", "pkce", "verifier", "password", "passcode", "apikey", "api_key",
        "pushrelay", "moderation", "ayugram.stats.", "ayugram.release.", "ayugram.team.",
        "pendinglaunches", "lastautherror", "assistant.key", "assistant.guide", "assistant.gemini",
        "assistant.servedmodel", "assistant.serverhelp", "assistant.store", "badges.supporters",
        "hiddenchats", "sessionguard.snooze", "updates.ignoredbuild", "customicon.server",
        "ayu.localtext", "spotify.clientid", "ayugram.ghostexceptions.", "ayugram.status.", "ayugram.fakestatus."
    ]

    private static let allowedPrefixes: [String] = ["swiftgram.", "ayugram.", "ayu."]

    static func isTransferable(_ key: String, value: Any, group: Bool) -> Bool {
        if key.hasPrefix("skygram.") {
            return !group && SkygramSettingsProfiles.canTransfer(key, value: value)
        }
        let lower = key.lowercased()
        for fragment in blockedFragments where lower.contains(fragment) {
            return false
        }
        if excludedSimpleKeys.contains(key) {
            return false
        }
        if SGSimpleSettings.Keys(rawValue: key) != nil {
            return true
        }
        if key.hasSuffix("Exceptions"), SGSimpleSettings.Keys(rawValue: String(key.dropLast("Exceptions".count))) != nil {
            return true
        }
        for prefix in allowedPrefixes where lower.hasPrefix(prefix) {
            return true
        }
        return false
    }

    private static var groupDefaults: UserDefaults? {
        return UserDefaults(suiteName: APP_GROUP_IDENTIFIER)
    }

    private static func storedValues(_ defaults: UserDefaults, domain: String?, group: Bool) -> [String: Any] {
        let source: [String: Any]
        if let domain, let persistent = defaults.persistentDomain(forName: domain) {
            source = persistent
        } else {
            source = defaults.dictionaryRepresentation()
        }
        var result: [String: Any] = [:]
        for (key, value) in source where isTransferable(key, value: value, group: group) {
            if PropertyListSerialization.propertyList(value, isValidFor: .binary) {
                result[key] = value
            }
        }
        return result
    }

    private static var applicationSupport: URL? {
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    }

    private static func collectFiles() -> (files: [String: Data], skipped: Int) {
        guard let base = applicationSupport else {
            return ([:], 0)
        }
        var files: [String: Data] = [:]
        var skipped = 0
        var total = 0
        let manager = FileManager.default
        for directory in fileDirectories {
            let root = base.appendingPathComponent(directory, isDirectory: true)
            guard let enumerator = manager.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey], options: [.skipsHiddenFiles]) else {
                continue
            }
            for case let url as URL in enumerator {
                guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), values.isRegularFile == true else {
                    continue
                }
                let relative = directory + "/" + url.path.replacingOccurrences(of: root.path + "/", with: "")
                if skippedSubdirectories.contains(where: { relative.hasPrefix($0 + "/") }) {
                    continue
                }
                let size = values.fileSize ?? 0
                if size > maxFileSize || total + size > maxTotalSize {
                    skipped += 1
                    continue
                }
                guard let data = try? Data(contentsOf: url) else {
                    skipped += 1
                    continue
                }
                total += data.count
                files[relative] = data
            }
        }
        return (files, skipped)
    }

    public static func export(includeFiles: Bool, build: String) throws -> (URL, AyuGramSettingsBackupSummary) {
        var standard = storedValues(.standard, domain: Bundle.main.bundleIdentifier, group: false)
        // Explicit inheritance clears stale per-surface choices on the target device.
        standard["skygram.designMix.enabled"] = standard["skygram.designMix.enabled"] ?? false
        for part in ["tabBar", "messages", "chatList", "profile", "music", "player", "chatTitle", "composer", "menu", "reactions", "navigation"] {
            let key = "skygram.designMix." + part
            if standard[key] == nil { standard[key] = "inherit" }
        }
        var group: [String: Any] = [:]
        if let groupDefaults {
            group = storedValues(groupDefaults, domain: APP_GROUP_IDENTIFIER, group: true)
        }
        let collected: (files: [String: Data], skipped: Int) = includeFiles ? collectFiles() : (files: [:], skipped: 0)
        let payload: [String: Any] = [
            "format": format,
            "version": version,
            "build": build,
            "created": Date(),
            "standard": standard,
            "group": group,
            "files": collected.files
        ]
        guard let data = try? PropertyListSerialization.data(fromPropertyList: payload, format: .binary, options: 0) else {
            throw AyuGramSettingsBackupError.writeFailed
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SkygramSettings-" + UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("NortGram-\(formatter.string(from: Date())).\(fileExtension)")
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            throw AyuGramSettingsBackupError.writeFailed
        }
        return (url, AyuGramSettingsBackupSummary(settings: standard.count + group.count, files: collected.files.count, skippedFiles: collected.skipped))
    }

    private static func isSafeRelativePath(_ path: String) -> Bool {
        if path.isEmpty || path.hasPrefix("/") || path.contains("\\") {
            return false
        }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if parts.count < 2 || parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) {
            return false
        }
        guard fileDirectories.contains(parts[0]) else {
            return false
        }
        return !skippedSubdirectories.contains(where: { path.hasPrefix($0 + "/") })
    }

    public static func read(_ url: URL) throws -> [String: Any] {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= maxTotalSize + 16 * 1024 * 1024,
              let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            throw AyuGramSettingsBackupError.unreadable
        }
        guard let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil), let payload = object as? [String: Any], payload["format"] as? String == format else {
            throw AyuGramSettingsBackupError.wrongFormat
        }
        guard let fileVersion = payload["version"] as? Int, fileVersion > 0 else {
            throw AyuGramSettingsBackupError.wrongFormat
        }
        if fileVersion > version {
            throw AyuGramSettingsBackupError.newerVersion
        }
        return payload
    }

    public static func describe(_ payload: [String: Any]) -> AyuGramSettingsBackupSummary {
        let standard = (payload["standard"] as? [String: Any])?.filter { isTransferable($0.key, value: $0.value, group: false) }.count ?? 0
        let group = (payload["group"] as? [String: Any])?.filter { isTransferable($0.key, value: $0.value, group: true) }.count ?? 0
        let files = (payload["files"] as? [String: Data])?.keys.filter { isSafeRelativePath($0) }.count ?? 0
        return AyuGramSettingsBackupSummary(settings: standard + group, files: files, skippedFiles: 0)
    }

    public static func apply(_ payload: [String: Any]) -> AyuGramSettingsBackupSummary {
        var settings = 0
        var files = 0
        var skipped = 0
        if let standard = payload["standard"] as? [String: Any] {
            for (key, value) in standard where isTransferable(key, value: value, group: false) {
                if key.hasPrefix("skygram.designMix."), value as? String == "inherit" {
                    UserDefaults.standard.removeObject(forKey: key)
                } else if key == "skygram.tapSound.preset", value as? Int == 4, UserDefaults.standard.string(forKey: "skygram.tapSound.customFile") == nil {
                    UserDefaults.standard.set(1, forKey: key)
                } else {
                    UserDefaults.standard.set(value, forKey: key)
                }
                settings += 1
            }
        }
        if let group = payload["group"] as? [String: Any], let groupDefaults {
            for (key, value) in group where isTransferable(key, value: value, group: true) {
                groupDefaults.set(value, forKey: key)
                settings += 1
            }
        }
        var restoredBytes = 0
        if let stored = payload["files"] as? [String: Data], let base = applicationSupport {
            let manager = FileManager.default
            for (path, data) in stored {
                guard isSafeRelativePath(path), data.count <= maxFileSize, data.count <= maxTotalSize - restoredBytes else {
                    skipped += 1
                    continue
                }
                let url = base.appendingPathComponent(path)
                guard url.standardizedFileURL.path.hasPrefix(base.standardizedFileURL.path + "/") else {
                    skipped += 1
                    continue
                }
                try? manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                do {
                    try data.write(to: url, options: .atomic)
                    restoredBytes += data.count
                    files += 1
                } catch {
                    skipped += 1
                }
            }
        }
        UserDefaults.standard.synchronize()
        groupDefaults?.synchronize()
        AyuGramSending.reloadFromStore()
        AyuGramTabBarLayout.reloadFromStore()
        NotificationCenter.default.post(name: SkygramSchedule.changed, object: nil)
        SkygramSettingsProfiles.notify()
        return AyuGramSettingsBackupSummary(settings: settings, files: files, skippedFiles: skipped)
    }
}
