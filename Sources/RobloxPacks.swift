import AppKit
import Foundation

struct RobloxPack: Codable, Identifiable {
    var id: String
    var name: String
    var files: [String]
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
               (path.hasPrefix("content/sounds/") && ["ogg","mp3"].contains(ext))
    }
    static func list(_ directory: URL) -> [RobloxPack] {
        guard let dirs = try? FileManager.default.contentsOfDirectory(at: root(directory), includingPropertiesForKeys: nil) else { return [] }
        return dirs.compactMap { dir in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("pack.json")) else { return nil }
            return try? JSONDecoder().decode(RobloxPack.self, from: data)
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    static func importFolder(_ source: URL, directory: URL) throws -> RobloxPack {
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
            guard total <= 32_000_000, files.count < 250 else { throw RobloxModError.message("Pack limit is 250 files and 32 MB.") }
            files.append((relative,file))
        }
        guard !files.isEmpty else {
            throw RobloxModError.message("Choose a folder containing content/textures PNGs or content/sounds OGG/MP3 files.")
        }
        let id = UUID().uuidString
        let target = try folder(directory,id)
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        var done = false
        defer { if !done { try? fm.removeItem(at: target) } }
        for (relative,file) in files {
            let dest = target.appendingPathComponent("files").appendingPathComponent(relative)
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: file, to: dest)
        }
        let pack = RobloxPack(id: id, name: String(source.lastPathComponent.prefix(60)), files: files.map(\.0).sorted())
        try JSONEncoder().encode(pack).write(to: target.appendingPathComponent("pack.json"), options: .atomic)
        done = true
        return pack
    }
    static func apply(_ ids: [String], directory: URL, resources: URL) throws {
        let packs = list(directory)
        for id in ids {
            guard let pack = packs.first(where: { $0.id == id }) else { throw RobloxModError.message("An enabled pack is missing.") }
            let folder = try folder(directory,id).appendingPathComponent("files", isDirectory: true)
            for relative in pack.files {
                guard allowed(relative) else { throw RobloxModError.message("Invalid pack path.") }
                let source = folder.appendingPathComponent(relative)
                let actual = source.resolvingSymlinksInPath().standardizedFileURL.path
                let values = try source.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey])
                guard actual.hasPrefix(folder.resolvingSymlinksInPath().standardizedFileURL.path + "/"),
                      values.isRegularFile == true, values.isSymbolicLink != true else {
                    throw RobloxModError.message("An enabled pack contains an unsafe file.")
                }
                let bytes = try Data(contentsOf: source)
                guard bytes.count <= 32_000_000 else { throw RobloxModError.message("Pack file is too large.") }
                try RobloxModBuilder.replaceResource(relative, data: bytes, resources: resources)
            }
        }
    }
}
