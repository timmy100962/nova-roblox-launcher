import CryptoKit
import Foundation

struct ModFile: Identifiable, Equatable {
    let id: Int, name: String, size: Int, md5: String
    var url: URL { URL(string: "https://gamebanana.com/dl/\(id)")! }
}
struct ModPage: Equatable {
    let id: Int, name: String, author: String, files: [ModFile]
    var credit: String { "\(name) by \(author) · gamebanana.com/mods/\(id)" }
}

/// Reads mod pages from GameBanana's public API. No account is needed.
enum GameBanana {
    static let robloxGame = 2879
    static let site = URL(string: "https://gamebanana.com/games/2879")!
    static func modID(_ text: String) -> Int? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let link = URLComponents(string: text.contains("://") ? text : "https://" + text), ["http", "https"].contains(link.scheme?.lowercased()),
              ["gamebanana.com", "www.gamebanana.com"].contains(link.host?.lowercased()) else { return nil }
        let parts = link.path.split(separator: "/")
        guard parts.first == "mods", let id = parts.dropFirst().compactMap({ Int($0) }).first, id > 0 else { return nil }
        return id
    }
    /// The page a pack came from, which stands at the end of its credit line.
    static func pageID(_ credit: String?) -> Int? { credit?.components(separatedBy: " · ").last.flatMap(modID) }
    static func pageURL(_ id: Int) -> URL { URL(string: "https://gamebanana.com/apiv11/Mod/\(id)/ProfilePage")! }
    static func page(_ data: Data, id: Int) throws -> ModPage {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let name = json["_sName"] as? String else {
            throw RobloxModError.message("GameBanana doesn't show this mod. It may be private or deleted.")
        }
        guard (json["_aGame"] as? [String: Any])?["_idRow"] as? Int == robloxGame else { throw RobloxModError.message("This mod is for a different game, not Roblox.") }
        if let ratings = json["_aContentRatings"] as? [String: Any], !ratings.isEmpty { throw RobloxModError.message("GameBanana marks this mod as not for everyone, so Nova won't install it.") }
        let all = json["_aFiles"] as? [[String: Any]] ?? []
        let files = all.compactMap { file -> ModFile? in
            guard file["_sAvResult"] as? String == "clean", file["_sAnalysisResult"] as? String == "ok",
                  let id = file["_idRow"] as? Int, let name = file["_sFile"] as? String, let size = file["_nFilesize"] as? Int, size > 0 else { return nil }
            return ModFile(id: id, name: name, size: size, md5: file["_sMd5Checksum"] as? String ?? "")
        }
        guard !files.isEmpty else { throw RobloxModError.message(all.isEmpty ? "This mod has no file to download." : "GameBanana hasn't marked this mod's file as clean, so Nova won't download it.") }
        return ModPage(id: id, name: name, author: (json["_aSubmitter"] as? [String: Any])?["_sName"] as? String ?? "someone", files: files)
    }
}

/// The list of files at the end of a zip. With it, Nova can take one sky out of a 400 MB collection without downloading the rest.
struct ZipEntry: Equatable {
    let name: String, method: Int, packed: Int, offset: Int
    private static func number(_ d: Data, _ at: Int, _ bytes: Int) -> Int { (0..<bytes).reduce(0) { $0 | Int(d[d.startIndex + at + $1]) << (8 * $1) } }
    /// Where the list is. `tail` is the end of a file that is `total` long.
    static func list(tail: Data, total: Int) -> Range<Int>? {
        guard let mark = tail.range(of: Data([0x50, 0x4B, 5, 6]), options: .backwards) else { return nil }
        let end = tail[mark.lowerBound...]
        guard end.count >= 22 else { return nil }
        let size = number(end, 12, 4), start = number(end, 16, 4)
        guard size > 0, start + size <= total, start != 0xFFFF_FFFF else { return nil }
        return start..<(start + size)
    }
    static func read(_ list: Data) -> [ZipEntry] {
        var result: [ZipEntry] = [], rest = list
        while rest.count >= 46, number(rest, 0, 4) == 0x0201_4B50, result.count < 5000 {
            let name = number(rest, 28, 2), size = 46 + name + number(rest, 30, 2) + number(rest, 32, 2)
            guard rest.count >= size else { break }
            result.append(ZipEntry(name: String(decoding: rest.dropFirst(46).prefix(name), as: UTF8.self), method: number(rest, 10, 2), packed: number(rest, 20, 4), offset: number(rest, 42, 4)))
            rest = rest.dropFirst(size)
        }
        return result
    }
    /// The bytes to ask for: the file, plus room for its own small header.
    var range: Range<Int> { offset..<(offset + 30 + name.utf8.count + 1024 + packed) }
    func content(_ data: Data) throws -> Data {
        guard data.count > 30, Self.number(data, 0, 4) == 0x0403_4B50 else { throw RobloxModError.message("This part of the mod could not be read.") }
        let body = data.dropFirst(30 + Self.number(data, 26, 2) + Self.number(data, 28, 2)).prefix(packed)
        guard body.count == packed, method == 0 || method == 8 else { throw RobloxModError.message("This part of the mod could not be read.") }
        return method == 0 ? Data(body) : try (Data(body) as NSData).decompressed(using: .zlib) as Data
    }
}

/// One thing you can turn on. A mod can hold many, like a pack with 50 skies.
struct ModLook: Identifiable {
    let id = UUID()
    var name: String
    var files: [(path: String, source: URL)]
}

enum ModFiles {
    static let archives: Set<String> = ["zip", "rar", "7z"]
    static func isArchive(_ name: String) -> Bool { archives.contains((name as NSString).pathExtension.lowercased()) && !(name as NSString).lastPathComponent.hasPrefix(".") && !name.contains("__MACOSX") }
    static let fonts: Set<String> = ["ttf", "otf"]
    static func isFont(_ name: String) -> Bool { fonts.contains((name as NSString).pathExtension.lowercased()) && !(name as NSString).lastPathComponent.hasPrefix(".") }
    /// The font in a download. The plain one, if there are bold or slanted ones too.
    static func font(in folder: URL) -> URL? {
        // Some sites add the same TTF again, only renamed to OTF, so the TTF goes first.
        func rank(_ path: String) -> (Int, Int, Int, String) { let name = (path as NSString).lastPathComponent.lowercased(); return (name.contains("regular") ? 0 : 1, name.count, name.hasSuffix(".ttf") ? 0 : 1, path) }
        let all = FileManager.default.enumerator(atPath: folder.path)?.compactMap { $0 as? String } ?? []
        return all.filter { isFont($0) && !$0.contains("__MACOSX") }.min { rank($0) < rank($1) }.map(folder.appendingPathComponent)
    }
    static func title(_ name: String) -> String {
        let text = ((name as NSString).lastPathComponent as NSString).deletingPathExtension.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? "Mod" : String(text.prefix(60))
    }
    /// Where a mod's file goes in Roblox. People pack them in many ways: with Roblox's own folders, with half of them, or just loose files.
    /// `look` tells files of different looks in one download apart.
    static func place(_ relative: String) -> (look: String, paths: [String])? {
        let parts = relative.split(separator: "/").map(String.init), low = parts.map { $0.lowercased() }
        guard let file = parts.last, !parts.contains(".."), !low.contains("__macosx"), !file.hasPrefix(".") else { return nil }
        func key(_ i: Int) -> String { parts.prefix(i).joined(separator: "/") }
        func after(_ i: Int) -> String { parts.dropFirst(i).joined(separator: "/") }
        var stem = (file as NSString).deletingPathExtension.lowercased(), copy = ""
        let ext = (file as NSString).pathExtension.lowercased()
        if let number = stem.range(of: #" ?\(\d+\)$"#, options: .regularExpression) { copy = stem[number].trimmingCharacters(in: CharacterSet(charactersIn: " ()")); stem.removeSubrange(number) }
        if stem.range(of: "^(sky|indoor)512_[a-z]{2}\\d$", options: .regularExpression) != nil { copy = String(stem.removeLast()) } // Some makers number whole sets this way.
        var found: (look: String, paths: [String])?
        if stem.range(of: "^(sky|indoor)512_(bk|dn|ft|lf|rt|up)$", options: .regularExpression) != nil, ["tex", "dds", "png", "jpg", "jpeg"].contains(ext) {
            // The folders around it, up to the first one Roblox knows, say which look it is.
            let end = low.dropLast().firstIndex { ["platformcontent", "textures", "sky"].contains($0) } ?? parts.count - 1
            found = (key(end) + (copy.isEmpty ? "" : " " + copy), ["PlatformContent/pc/textures/sky/\(stem).tex"])
        } else if let i = low.firstIndex(of: "platformcontent"), low.count > i + 3, low[i + 1] == "pc", low[i + 2] == "textures" {
            found = (key(i), ["PlatformContent/pc/textures/" + after(i + 3)])
        } else if let i = low.lastIndex(of: "content"), low.count > i + 2, ["textures", "sounds", "sky"].contains(low[i + 1]) {
            found = (key(i), ["content/\(low[i + 1])/" + after(i + 2)])
        } else if let i = low.firstIndex(of: "textures"), low.count > i + 1 {
            found = (key(i), ["content/textures/" + after(i + 1)])
        } else {
            let names = ["arrowcursor.png": "ArrowCursor.png", "arrowfarcursor.png": "ArrowFarCursor.png", "ibeamcursor.png": "IBeamCursor.png", "mouselockedcursor.png": "MouseLockedCursor.png",
                         "ouch.ogg": "ouch.ogg", "oof.ogg": "oof.ogg", "sun.jpg": "sun.jpg", "moon.jpg": "moon.jpg"]
            // Skies are also passed around as six loose files, like bk.tex or mysky_bk.tex.
            if let side = stem.range(of: "(^|[_-])(bk|dn|ft|lf|rt|up)$", options: .regularExpression), ["tex", "dds"].contains(ext) || (side.lowerBound == stem.startIndex && ["png", "jpg", "jpeg"].contains(ext)) {
                return (key(parts.count - 1) + "/" + stem[..<side.lowerBound] + copy, ["PlatformContent/pc/textures/sky/sky512_\(stem.suffix(2)).tex"])
            }
            guard let name = names["\(stem).\(ext)"] else { return nil }
            found = (key(parts.count - 1) + (copy.isEmpty ? "" : " " + copy), [(ext == "ogg" ? "content/sounds/" : ext == "jpg" ? "content/sky/" : "content/textures/") + name])
        }
        guard let found, found.paths.allSatisfy(RobloxPacks.allowed) else { return nil }
        return found
    }
    /// `nested` also opens the archives inside, but not the ones inside those.
    static func looks(in folder: URL, title: String, nested: Bool = true) throws -> [ModLook] {
        var order: [String] = [], groups: [String: [String: URL]] = [:], inner: [URL] = [], loose: Set<String> = []
        guard let all = FileManager.default.enumerator(atPath: folder.path) else { return [] }
        for case let path as String in all where all.fileAttributes?[.type] as? FileAttributeType == .typeRegular { // Links are left out.
            let file = folder.appendingPathComponent(path)
            if isArchive(path) { inner.append(file); continue }
            guard let place = place(path) else { continue }
            if groups[place.look] == nil { order.append(place.look); groups[place.look] = [:] }
            if place.paths[0].contains("/sky512_"), !path.lowercased().contains("sky512_") { loose.insert(place.look) }
            for target in place.paths where groups[place.look]![target] == nil { groups[place.look]![target] = file }
        }
        order.removeAll { loose.contains($0) && groups[$0]!.keys.filter { $0.contains("/sky512_") }.count < 6 } // With a side missing, it probably isn't a sky.
        var result = order.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { key -> ModLook in
            var files = groups[key]!
            // Roblox reads the cursors in the newer folder. Older mods only have the old one.
            for name in ["ArrowCursor.png", "ArrowFarCursor.png", "IBeamCursor.png"] {
                let new = "content/textures/Cursors/KeyboardMouse/\(name)"
                if files[new] == nil, let old = files["content/textures/\(name)"] { files[new] = old }
            }
            let plain: Set<String> = ["mods", "modifications", "files", "roblox", "cursors", "content"]
            let folder = key.split(separator: "/").last { !plain.contains($0.lowercased()) }.map { ModFiles.title(String($0) + ".x") }
            return ModLook(name: order.count == 1 ? title : folder ?? title, files: files.map { ($0.key, $0.value) }.sorted { $0.0 < $1.0 })
        }
        // A few loose sides next to a whole sky are leftovers.
        func sides(_ look: ModLook) -> Int { look.files.filter { $0.path.contains("/sky512_") }.count }
        if result.contains(where: { sides($0) == 6 }) { result.removeAll { (1..<6).contains(sides($0)) } }
        if result.count == 1 { result[0].name = title }
        guard nested else { return result }
        for archive in inner.sorted(by: { $0.path.localizedStandardCompare($1.path) == .orderedAscending }).prefix(100) {
            let target = folder.appendingPathComponent("inner-\(UUID().uuidString)", isDirectory: true)
            guard (try? unpack(archive, to: target)) != nil else { continue } // One broken file shouldn't hide the others.
            result += try looks(in: target, title: ModFiles.title(archive.path), nested: false)
        }
        return result
    }
    /// macOS's own tar opens zip, rar and 7z. Nothing from the mod is ever run.
    static func unpack(_ archive: URL, to folder: URL) throws {
        let utf8 = ["LC_ALL=en_US.UTF-8"] // Or names with accents fail.
        guard let list = try? RobloxModBuilder.run("/usr/bin/env", utf8 + ["/usr/bin/tar", "-tvf", archive.path]) else { throw RobloxModError.message("This download could not be opened. It may be damaged or have a password.") }
        let sizes = list.split(separator: "\n").compactMap { line -> Int? in let f = line.split(separator: " ", omittingEmptySubsequences: true); return f.count > 8 ? Int(f[4]) : nil }
        let total = sizes.reduce(0, +)
        guard sizes.count <= 5000, total <= 1_500_000_000 else { throw RobloxModError.message("This mod is too big when unpacked.") }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try needRoom(total, at: folder)
        // No single file may grow past 512 MB, whatever the list said.
        _ = try RobloxModBuilder.run("/usr/bin/env", utf8 + ["/bin/sh", "-c", "ulimit -f 1048576; exec /usr/bin/tar -xf \"$1\" -C \"$2\"", "sh", archive.path, folder.path])
    }
    static func needRoom(_ bytes: Int, at folder: URL) throws {
        let free = try folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? 0
        guard free > Int64(bytes) + 1_000_000_000 else { throw RobloxModError.message("Your Mac doesn't have enough free space for this mod.") }
    }
    /// Saves a look as a mod pack. Files that `roblox` doesn't have are left out, because Roblox would never read them.
    static func install(_ look: ModLook, credit: String?, directory: URL, roblox: URL) throws -> RobloxPack {
        let fm = FileManager.default
        let files = look.files.filter { fm.fileExists(atPath: roblox.appendingPathComponent($0.path).path) }
        guard !files.isEmpty else { throw RobloxModError.message("This mod changes files that Roblox on Mac doesn't have.") }
        let temp = fm.temporaryDirectory.appendingPathComponent("NovaMod-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: temp) }
        let folder = temp.appendingPathComponent(look.name.replacingOccurrences(of: "/", with: "-"), isDirectory: true)
        for file in files {
            let target = folder.appendingPathComponent(file.path)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: file.source, to: target)
        }
        return try RobloxPacks.importFolder(folder, directory: directory, credit: credit)
    }
}

/// Downloads from GameBanana only.
final class ModTransfer: Sendable {
    /// The only site that may answer.
    private let site: String, name: String
    init(site: String = "gamebanana.com", name: String = "GameBanana") { self.site = site; self.name = name }
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 60; c.httpCookieStorage = nil // The time limit is for a stalled download, not a slow one.
        return URLSession(configuration: c)
    }()
    private func check(_ response: URLResponse?, part: Bool) throws {
        guard let http = response as? HTTPURLResponse, http.url?.scheme == "https", let host = http.url?.host, host == site || host.hasSuffix("." + site) else {
            throw RobloxModError.message("The download came from a different site, so Nova stopped it.")
        }
        guard http.statusCode == (part ? 206 : 200) else { throw RobloxModError.message(http.statusCode == 404 ? "\(name) can't find this file." : "\(name) didn't answer (\(http.statusCode)). Try again in a minute.") }
    }
    private static func request(_ url: URL, _ range: Range<Int>?) -> URLRequest {
        var r = URLRequest(url: url)
        if let range { r.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range") }
        return r
    }
    func data(_ url: URL, range: Range<Int>? = nil) async throws -> Data {
        let (data, response) = try await session.data(for: Self.request(url, range))
        try check(response, part: range != nil); return data
    }
    func file(_ url: URL, range: Range<Int>? = nil, to target: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let box = Box()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
                let task = session.downloadTask(with: Self.request(url, range)) { [self] file, response, error in
                    box.watch = nil
                    done.resume(with: Result {
                        if let error { throw (error as? URLError)?.code == .cancelled ? CancellationError() : error }
                        try check(response, part: range != nil)
                        guard let file else { throw CocoaError(.fileNoSuchFile) }
                        try FileManager.default.moveItem(at: file, to: target)
                    })
                }
                box.task = task
                box.watch = task.progress.observe(\.fractionCompleted) { p, _ in progress(p.fractionCompleted) }
                task.resume()
                if Task.isCancelled { task.cancel() }
            }
        } onCancel: { box.task?.cancel() }
    }
    private final class Box: @unchecked Sendable { var task: URLSessionTask?, watch: NSKeyValueObservation? }

    /// The inner downloads of a big collection, or nil if the whole file is needed.
    func parts(of file: ModFile) async -> [ZipEntry]? {
        guard file.size > 20_000_000, file.name.lowercased().hasSuffix(".zip"), let tail = try? await data(file.url, range: max(0, file.size - 70_000)..<file.size),
              let where_ = ZipEntry.list(tail: tail, total: file.size) else { return nil }
        let start = file.size - tail.count
        guard let list = where_.lowerBound >= start ? tail.dropFirst(where_.lowerBound - start).prefix(where_.count) : try? await data(file.url, range: where_) else { return nil }
        let inner = ZipEntry.read(Data(list)).filter { ModFiles.isArchive($0.name) && $0.packed < 150_000_000 }
        return inner.count > 1 ? inner : nil
    }
    static func matches(_ file: URL, md5: String) -> Bool {
        guard !md5.isEmpty, let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return false }
        return Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined() == md5.lowercased()
    }
}
