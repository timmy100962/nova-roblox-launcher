import Foundation

struct FlagBackup: Codable {
    var original: Data?
    var applied: Data
}

enum RobloxFlags {
    static var sharedFile: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Preferences/com.roblox.Roblox/ClientAppSettings.json")
    }
    static func backupFile(_ directory: URL) -> URL { directory.appendingPathComponent("roblox-flags-backup.json") }
    static func backup(_ directory: URL) -> FlagBackup? {
        guard let data = try? Data(contentsOf: backupFile(directory)) else { return nil }
        return try? JSONDecoder().decode(FlagBackup.self, from: data)
    }
    static func apply(_ preferences: FlagPreferences, directory: URL, file: URL = sharedFile) throws {
        guard [-1,0,1,2,3].contains(preferences.texture), [0,2,4,8].contains(preferences.msaa),
              preferences.texture != -1 || preferences.msaa != 0 else {
            throw RobloxModError.message("Choose a graphics override first.")
        }
        let fm = FileManager.default
        if fm.fileExists(atPath: file.path), try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true {
            throw RobloxModError.message("The settings file is a symbolic link. Nothing was changed.")
        }
        let current = fm.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil
        let oldBackup = backup(directory)
        if let oldBackup, current != oldBackup.applied {
            throw RobloxModError.message("Roblox settings changed outside Nova. Your backup was kept.")
        }
        let original = oldBackup?.original ?? (oldBackup == nil ? current : nil)
        var json: [String: Any] = [:]
        if let original {
            guard let parsed = try JSONSerialization.jsonObject(with: original) as? [String: Any] else {
                throw RobloxModError.message("Existing Roblox settings are not a JSON object.")
            }
            json = parsed
        }
        if preferences.texture >= 0 {
            json["DFFlagTextureQualityOverrideEnabled"] = true
            json["DFIntTextureQualityOverride"] = preferences.texture
        }
        if preferences.msaa > 0 { json["FIntDebugForceMSAASamples"] = preferences.msaa }
        let applied = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
        let backup = FlagBackup(original: original, applied: applied)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(backup).write(to: backupFile(directory), options: .atomic)
        do { try applied.write(to: file, options: .atomic) }
        catch {
            if let oldBackup { try? JSONEncoder().encode(oldBackup).write(to: backupFile(directory), options: .atomic) }
            else { try? fm.removeItem(at: backupFile(directory)) }
            throw error
        }
    }
    static func restore(directory: URL, file: URL = sharedFile) throws {
        guard let saved = backup(directory) else { throw RobloxModError.message("No Nova flag backup was found.") }
        guard let current = try? Data(contentsOf: file), current == saved.applied else {
            throw RobloxModError.message("Roblox settings changed outside Nova. Restore the saved backup manually.")
        }
        if let original = saved.original { try original.write(to: file, options: .atomic) }
        else { try FileManager.default.removeItem(at: file) }
        try FileManager.default.removeItem(at: backupFile(directory))
    }
}
