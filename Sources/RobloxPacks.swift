import AppKit
import Foundation
import ImageIO

struct RobloxPack: Codable, Identifiable {
    var id: String
    var name: String
    var files: [String]
    var credit: String? = nil
    var page: Int? { GameBanana.pageID(credit) }
}

enum RobloxPacks {
    static func root(_ directory: URL) -> URL { directory.appendingPathComponent("RobloxModPacks", isDirectory: true) }
    static func folder(_ directory: URL, _ id: String) throws -> URL {
        guard UUID(uuidString: id) != nil else { throw RobloxModError.message("Invalid pack ID.") }
        return root(directory).appendingPathComponent(id, isDirectory: true)
    }
    static func allowed(_ path: String) -> Bool {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count >= 3, !parts.contains(".."), !parts.contains("."),
              !path.hasPrefix("/"), !path.contains("\\") else { return false }
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        return (path.hasPrefix("content/textures/") && ext == "png") ||
               (path.hasPrefix("content/sounds/") && ["ogg","mp3"].contains(ext)) ||
               (path.hasPrefix("content/sky/") && ext == "jpg") ||
               (path.hasPrefix("PlatformContent/pc/textures/") && ["tex","dds"].contains(ext))
    }
    /// The file as Roblox needs it, or nil if it isn't what its name says. Many sky mods hold PNGs, so those become the format of Roblox's own sky.
    static func ready(_ path: String, _ data: Data, side: Int? = nil) -> Data? {
        let png = data.starts(with: [0x89, 0x50, 0x4E, 0x47]), jpg = data.starts(with: [0xFF, 0xD8, 0xFF])
        switch URL(fileURLWithPath: path).pathExtension.lowercased() {
        case "png": return png ? data : nil
        case "jpg": return jpg ? data : nil
        case "ogg": return data.starts(with: Data("OggS".utf8)) ? data : nil
        case "mp3": return data.starts(with: Data("ID3".utf8)) || (data.count > 2 && data[data.startIndex] == 0xFF && data[data.startIndex + 1] & 0xE0 == 0xE0) ? data : nil
        default:
            let dds = data.starts(with: Data("DDS ".utf8))
            return dds && side == nil ? data : dds || png || jpg ? RobloxSkyGPU.shared?.texture(data, size: side) : nil
        }
    }
    /// The size to give every side of a sky, or nil if they already match. Sides of different sizes would not fit together.
    private static func skySide(_ files: [(String, URL)]) -> Int? {
        let sizes = files.filter { $0.0.contains("/sky/sky512_") }.compactMap { file -> CGSize? in
            guard let source = CGImageSourceCreateWithURL(file.1 as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
            return CGSize(width: w, height: h)
        }
        guard let most = sizes.map({ max($0.width, $0.height) }).max(), sizes.contains(where: { $0.width != most || $0.height != most }) else { return nil }
        return Int(most)
    }
    static func list(_ directory: URL) -> [RobloxPack] {
        guard let dirs = try? FileManager.default.contentsOfDirectory(at: root(directory), includingPropertiesForKeys: nil) else { return [] }
        return dirs.compactMap { dir in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("pack.json")) else { return nil }
            return try? JSONDecoder().decode(RobloxPack.self, from: data)
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    static func importFolder(_ source: URL, directory: URL, credit: String? = nil) throws -> RobloxPack {
        let fm = FileManager.default
        let base = source.standardizedFileURL
        guard let enumerator = fm.enumerator(at: base, includingPropertiesForKeys: [.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey], options: [.skipsHiddenFiles]) else {
            throw RobloxModError.message("Could not read the pack folder.")
        }
        var files: [(String, URL)] = []
        var total = 0
        for case let file as URL in enumerator {
            let values = try file.resourceValues(forKeys: [.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
            if values.isSymbolicLink == true { enumerator.skipDescendants(); continue }
            if values.isDirectory == true { continue }
            let relative = String(file.standardizedFileURL.path.dropFirst(base.path.count + 1))
            guard values.isRegularFile == true, allowed(relative) else { continue }
            total += values.fileSize ?? 0
            guard total <= 64_000_000, files.count < 250 else { throw RobloxModError.message("Pack limit is 250 files and 64 MB.") }
            files.append((relative,file))
        }
        guard !files.isEmpty else {
            throw RobloxModError.message("Choose a folder with a content or PlatformContent folder inside, like Roblox has.")
        }
        let id = UUID().uuidString
        let target = try folder(directory,id)
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        var done = false
        defer { if !done { try? fm.removeItem(at: target) } }
        var kept: [String] = []
        let side = skySide(files)
        for (relative,file) in files {
            guard let bytes = try ready(relative, Data(contentsOf: file), side: relative.contains("/sky/sky512_") ? side : nil) else { continue }
            let dest = target.appendingPathComponent("files").appendingPathComponent(relative)
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: dest); kept.append(relative)
        }
        guard !kept.isEmpty else { throw RobloxModError.message("The files in this mod are damaged or not the kind Roblox uses.") }
        let pack = RobloxPack(id: id, name: String(source.lastPathComponent.prefix(60)), files: kept.sorted(), credit: credit)
        try JSONEncoder().encode(pack).write(to: target.appendingPathComponent("pack.json"), options: .atomic)
        done = true
        return pack
    }
    /// Deletes a pack that was imported or downloaded.
    static func remove(_ id: String, directory: URL) throws { try FileManager.default.removeItem(at: folder(directory, id)) }
    static func apply(_ ids: [String], directory: URL, resources: URL) throws {
        let packs = list(directory)
        for id in ids {
            guard let pack = packs.first(where: { $0.id == id }) else { throw RobloxModError.message("An enabled pack is missing.") }
            let folder = try folder(directory,id).appendingPathComponent("files", isDirectory: true)
            for relative in pack.files {
                guard allowed(relative) else { throw RobloxModError.message("Invalid pack path.") }
                guard FileManager.default.fileExists(atPath: resources.appendingPathComponent(relative).path) else { continue } // Roblox no longer has this file.
                let source = folder.appendingPathComponent(relative)
                let actual = source.resolvingSymlinksInPath().standardizedFileURL.path
                let values = try source.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey])
                guard actual.hasPrefix(folder.resolvingSymlinksInPath().standardizedFileURL.path + "/"),
                      values.isRegularFile == true, values.isSymbolicLink != true else {
                    throw RobloxModError.message("An enabled pack contains an unsafe file.")
                }
                var bytes = try Data(contentsOf: source)
                // Many cursor mods have the tip in the corner, but Roblox clicks with the middle of the picture.
                if relative.hasSuffix("/ArrowCursor.png") || relative.hasSuffix("/ArrowFarCursor.png"), RobloxModBuilder.hasTip(bytes) { bytes = try RobloxModBuilder.cursorAt64(bytes) }
                guard bytes.count <= 32_000_000 else { throw RobloxModError.message("Pack file is too large.") }
                try RobloxModBuilder.replaceResource(relative, data: bytes, resources: resources)
            }
        }
    }
}
