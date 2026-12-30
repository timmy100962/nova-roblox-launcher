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

/// Switches off the sky a game brings, so Roblox shows plain gray there. It is on Roblox's public list of settings players may change.
enum LiveSkyFlag {
    static let flags: [String: Any] = ["FFlagDebugSkyGray": true]
    /// Whether the copy that is running was built with it.
    static func isOn(_ app: URL) -> Bool {
        guard let data = try? Data(contentsOf: RobloxFPS.flagFile(app)), let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return all["FFlagDebugSkyGray"] as? Bool == true
    }
}

/// Lower quality for more frames. It only touches Nova's own copy of Roblox.
enum RobloxFPS {
    /// All of these are on Roblox's public list of settings players may change. Roblox ignores every other one.
    static let flags: [String: Any] = [
        "DFFlagTextureQualityOverrideEnabled": true, "DFIntTextureQualityOverride": 0,
        "DFIntDebugFRMQualityLevelOverride": 1, "FIntDebugForceMSAASamples": 1,
        "FIntFRMMaxGrassDistance": 0, "FIntFRMMinGrassDistance": 0,
        "DFIntCSGLevelOfDetailSwitchingDistance": 0, "DFIntCSGLevelOfDetailSwitchingDistanceL12": 0,
        "DFIntCSGLevelOfDetailSwitchingDistanceL23": 0, "DFIntCSGLevelOfDetailSwitchingDistanceL34": 0
    ]
    static let textures = ["studs.dds", "plastic/diffuse.dds", "plastic/normal.dds", "plastic/normaldetail.dds"] + (1...25).map { String(format: "water/normal_%02d.dds", $0) }

    static func flatten(_ resources: URL) throws {
        for name in textures {
            let path = "PlatformContent/pc/textures/\(name)", file = resources.appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: file.path) else { continue } // Roblox may drop a texture in an update.
            if let plain = try flat(Data(contentsOf: file)) { try RobloxModBuilder.replaceResource(path, data: plain, resources: resources) }
        }
    }
    /// The same picture in one color. The smallest copy inside the file is already its average, so that block is used everywhere.
    static func flat(_ data: Data) -> Data? {
        let data = Data(data), kind = data.count > 128 ? data[84..<88] : Data()
        guard data.starts(with: Data("DDS ".utf8)), let block = [Data("DXT1".utf8): 8, Data("DXT5".utf8): 16][kind], (data.count - 128) % block == 0 else { return nil }
        let average = data.suffix(block)
        var result = Data(data.prefix(128)); result.reserveCapacity(data.count)
        for _ in 0..<((data.count - 128) / block) { result.append(average) }
        return result
    }
    static func flagFile(_ app: URL) -> URL { app.appendingPathComponent("Contents/MacOS/ClientSettings/ClientAppSettings.json") }
    static func writeFlags(_ app: URL, _ flags: [String: Any] = flags) throws -> URL {
        let file = flagFile(app)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var all = (try? JSONSerialization.jsonObject(with: Data(contentsOf: file))) as? [String: Any] ?? [:]
        all.merge(flags) { _, new in new }
        try JSONSerialization.data(withJSONObject: all, options: [.sortedKeys]).write(to: file, options: .atomic)
        return file
    }
}
