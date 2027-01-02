import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct ManagedRobloxRecord: Codable {
    let versionID: UUID
    let profile: RobloxModProfile
    let created: Date
}

enum RobloxModError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}

/// Builds a separate copy. It never writes to the installed Roblox application.
enum RobloxModBuilder {
    static let installed = URL(fileURLWithPath: "/Applications/Roblox.app", isDirectory: true)
    static func root(_ directory: URL) -> URL { directory.appendingPathComponent("ManagedRoblox", isDirectory: true) }
    static func recordURL(_ directory: URL) -> URL { root(directory).appendingPathComponent("current.json") }
    static func appURL(_ directory: URL, _ id: UUID) -> URL {
        root(directory).appendingPathComponent(id.uuidString, isDirectory: true).appendingPathComponent("Roblox.app", isDirectory: true)
    }
    /// Roblox turns old versions away, so a copy has to be made again after an update.
    static func isCurrent(_ copy: URL, source: URL = installed) -> Bool {
        func version(_ app: URL) -> String? { NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleVersion"] as? String }
        return version(copy).map { $0 == version(source) } ?? false
    }
    static var running: [URL] { NSRunningApplication.runningApplications(withBundleIdentifier: "com.roblox.RobloxPlayer").compactMap(\.bundleURL) }
    /// Roblox stays in the menu bar after you close its window. Then it is running, but there is nothing to see or lose.
    static func onlyInMenuBar(_ pids: [pid_t], windows: [[String: Any]]) -> Bool {
        !pids.isEmpty && !windows.contains { w in
            (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0 && pids.contains((w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0)
        }
    }
    static var onlyInMenuBar: Bool {
        // All windows, so one that is minimized or on another desktop counts too.
        guard let windows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] else { return false }
        return onlyInMenuBar(NSRunningApplication.runningApplications(withBundleIdentifier: "com.roblox.RobloxPlayer").map(\.processIdentifier), windows: windows)
    }
    /// Closes a Roblox that is only in the menu bar, or any when `all` is set. False if one with a window is open, or it doesn't close.
    @MainActor static func quit(all: Bool = false) async -> Bool {
        if running.isEmpty { return true }
        guard all || onlyInMenuBar else { return false }
        // The menu bar helper first, or it would start Roblox again.
        for id in ["com.roblox.RobloxPlayer.MenuBar", "com.roblox.RobloxPlayer"] { NSRunningApplication.runningApplications(withBundleIdentifier: id).forEach { $0.terminate() } }
        for _ in 0..<50 where !running.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
        return running.isEmpty
    }
    /// Deletes earlier copies, which Nova names with a UUID. Copies that are open are left for next time.
    static func removeOldBuilds(_ directory: URL, keeping id: UUID, running: [URL]) {
        let inUse = Set(running.map { $0.deletingLastPathComponent().lastPathComponent })
        for name in (try? FileManager.default.contentsOfDirectory(atPath: root(directory).path)) ?? []
        where UUID(uuidString: name) != nil && name != id.uuidString && !inUse.contains(name) {
            try? FileManager.default.removeItem(at: root(directory).appendingPathComponent(name))
        }
    }
    static func record(_ directory: URL) -> ManagedRobloxRecord? {
        guard let bytes = try? Data(contentsOf: recordURL(directory)) else { return nil }
        return try? JSONDecoder().decode(ManagedRobloxRecord.self, from: bytes)
    }
    static func run(_ executable: String, _ arguments: [String]) throws -> String {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: executable); p.arguments = arguments
        p.standardOutput = pipe; p.standardError = pipe
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self)
        guard p.terminationStatus == 0 else {
            throw RobloxModError.message("\(URL(fileURLWithPath: executable).lastPathComponent) failed: \(output.prefix(260))")
        }
        return output
    }
    static func pngIsValid(_ data: Data) -> Bool {
        guard data.count <= 2_000_000, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source), type as String == UTType.png.identifier,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int else { return false }
        return w > 0 && h > 0 && w <= 1024 && h <= 1024
    }
    private static func safeFile(_ relative: String, root: URL) throws -> URL {
        let result = root.appendingPathComponent(relative)
        let canonicalRoot = root.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        let canonical = result.resolvingSymlinksInPath().standardizedFileURL.path
        guard canonical.hasPrefix(canonicalRoot), !relative.split(separator: "/").contains("..") else {
            throw RobloxModError.message("A resource path is unsafe.")
        }
        let values = try result.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw RobloxModError.message("A resource is missing or is not a regular file: \(relative)")
        }
        return result
    }
    static func replaceResource(_ relative: String, data: Data, resources: URL) throws {
        guard RobloxPacks.allowed(relative) else { throw RobloxModError.message("Unsupported resource path.") }
        try data.write(to: safeFile(relative, root: resources), options: .atomic)
    }
    /// `tip` says whether it clicks with the arrow's tip or with its middle. Without it, Nova looks at the picture.
    static func cursorAt64(_ data: Data, tip: Bool? = nil) throws -> Data {
        guard pngIsValid(data), let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let ctx = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw RobloxModError.message("Could not resize the cursor.")
        }
        let scale = min(64 / CGFloat(image.width), 64 / CGFloat(image.height))
        let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: (64 - w) / 2, y: (64 - h) / 2, width: w, height: h))
        // Roblox points with the middle of the picture, so an arrow's tip has to go there.
        if tip != false, let tip = arrowTip(ctx, sure: tip == true) {
            let small = 32 / max(tip.bounds.width, tip.bounds.height)
            guard let arrow = ctx.makeImage() else { throw RobloxModError.message("Could not resize the cursor.") }
            ctx.clear(CGRect(x: 0, y: 0, width: 64, height: 64))
            ctx.draw(arrow, in: CGRect(x: 32 - tip.point.x * small, y: 32 - (64 - tip.point.y) * small, width: 64 * small, height: 64 * small))
        }
        guard let result = ctx.makeImage(),
              let png = NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:]) else {
            throw RobloxModError.message("Could not encode the cursor.")
        }
        return png
    }
    /// Where a 64 pixel cursor's tip is, from the top left. Nil if the picture already points with its middle, like a crosshair or a Roblox cursor does.
    private static func arrowTip(_ ctx: CGContext, sure: Bool) -> (point: CGPoint, bounds: CGRect)? {
        guard let bytes = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        func solid(_ x: Int, _ y: Int) -> Bool { bytes[y * ctx.bytesPerRow + x * 4 + 3] > 100 }
        var spots: [(x: Int, y: Int)] = []
        for y in 0..<64 { for x in 0..<64 where solid(x, y) { spots.append((x, y)) } }
        guard let top = spots.first?.y, let left = spots.map(\.x).min(), let right = spots.map(\.x).max(), let bottom = spots.last?.y else { return nil }
        if (26...38).contains(top), left >= 20 { return nil } // Made for Roblox: it starts at the middle.
        let mirrored = spots.filter { solid(63 - $0.x, $0.y) }.count
        if !sure, Double(mirrored) > Double(spots.count) * 0.88 { return nil } // The same on both sides: a dot, ring or star.
        let row = spots.filter { $0.y <= top + 1 }.map(\.x)
        return (CGPoint(x: Double(row.reduce(0, +)) / Double(row.count) + 0.5, y: Double(top)), CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1))
    }
    /// Whether Nova takes this picture for an arrow, which clicks with its tip.
    static func hasTip(_ data: Data) -> Bool {
        guard let plain = try? cursorAt64(data, tip: false), let moved = try? cursorAt64(data) else { return false }
        return plain != moved
    }
    static func cursorPNG(_ hex: String) throws -> Data {
        let n = UInt32((HexColor.normalize(hex) ?? "#9B7BFF").dropFirst(), radix: 16) ?? 0
        let color = NSColor(srgbRed: CGFloat((n >> 16) & 255)/255, green: CGFloat((n >> 8) & 255)/255, blue: CGFloat(n & 255)/255, alpha: 1)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { throw RobloxModError.message("Could not create cursor.") }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 7,y: 57)); path.line(to: NSPoint(x: 12,y: 10))
        path.line(to: NSPoint(x: 24,y: 23)); path.line(to: NSPoint(x: 34,y: 5))
        path.line(to: NSPoint(x: 42,y: 10)); path.line(to: NSPoint(x: 32,y: 27))
        path.line(to: NSPoint(x: 53,y: 30)); path.close()
        color.setFill(); path.fill()
        NSColor.white.setStroke(); path.lineWidth = 3; path.lineJoinStyle = .round; path.stroke()
        ctx.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .png, properties: [:]) else { throw RobloxModError.message("Could not encode cursor.") }
        return data
    }
    static func build(profile: RobloxModProfile, directory: URL, source: URL = installed, assetsRoot: URL? = nil) throws -> ManagedRobloxRecord {
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path) else { throw RobloxModError.message("Install Roblox in Applications first.") }
        _ = try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", source.path])
        let signature = try run("/usr/bin/codesign", ["-dv", "--verbose=2", source.path])
        // Roblox's own, or one that was already signed again on this Mac. The copy gets a local signature, and the installed one keeps its own.
        let official = (try? run("/usr/bin/codesign", ["--verify", "-R=anchor apple generic and certificate leaf[subject.OU] = \"2CFABCH843\"", source.path])) != nil
        guard official || signature.contains("Signature=adhoc") else {
            throw RobloxModError.message("The Roblox in Applications isn't signed by Roblox, so Nova won't copy it. Get it again from roblox.com.")
        }
        guard profile.hasEnabledMods else {
            throw RobloxModError.message("Enable at least one Roblox mod first.")
        }
        if profile.fontEnabled {
            guard let font = profile.fontData, !font.isEmpty, font.count <= 12_000_000,
                  ["ttf","otf"].contains(profile.fontExtension) else { throw RobloxModError.message("Choose a valid TTF or OTF font.") }
        }
        if profile.soundEnabled {
            guard let sound = profile.soundData, sound.count <= 8_000_000, sound.starts(with: Data("OggS".utf8)) else {
                throw RobloxModError.message("Choose a valid OGG sound.")
            }
        }
        let id = UUID()
        let app = appURL(directory, id)
        let parent = app.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        var completed = false
        defer { if !completed { try? fm.removeItem(at: parent) } }
        // APFS cloning keeps the copy inexpensive when supported.
        do { _ = try run("/bin/cp", ["-cR", source.path, app.path]) }
        catch {
            if fm.fileExists(atPath: app.path) { try fm.removeItem(at: app) }
            try fm.copyItem(at: source, to: app)
        }
        let resources = app.appendingPathComponent("Contents/Resources", isDirectory: true)
        try RobloxPacks.apply(profile.packIDs, directory: directory, resources: resources)
        if let id = profile.sky {
            guard let sky = RobloxSky(rawValue: id) else { throw RobloxModError.message("Choose a sky again.") }
            try sky.apply(resources: resources)
        }
        if let style = profile.loadingStyle, style != .original {
            try replaceResource("content/textures/ui/LoadingBKG.png", data: RobloxLoadingArt.render(profile), resources: resources)
        }
        if profile.cursorEnabled {
            let raw = try profile.cursorData ?? cursorPNG(profile.cursorColor)
            let image = try cursorAt64(raw, tip: profile.cursorTip)
            for name in ["content/textures/ArrowCursor.png", "content/textures/ArrowFarCursor.png",
                         "content/textures/Cursors/KeyboardMouse/ArrowCursor.png",
                         "content/textures/Cursors/KeyboardMouse/ArrowFarCursor.png"] {
                let file = try safeFile(name, root: resources)
                try image.write(to: file, options: .atomic)
            }
        }
        if let look = profile.shiftLock {
            guard let image = look.png else { throw RobloxModError.message("Could not draw the crosshair.") }
            try replaceResource("content/textures/MouseLockedCursor.png", data: image, resources: resources)
        }
        if profile.many == true {
            let file = app.appendingPathComponent("Contents/Info.plist")
            guard var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any] else { throw RobloxModError.message("Could not read Roblox's settings.") }
            info["LSMultipleInstancesProhibited"] = false
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: file, options: .atomic)
        }
        if profile.fpsMode == true || profile.plainTextures == true { try RobloxFPS.flatten(resources) }
        if let style = profile.emoji {
            let file = try safeFile("content/fonts/TwemojiMozilla.ttf", root: resources)
            guard let font = EmojiFont.recolor(try Data(contentsOf: file), style) else { throw RobloxModError.message("This Roblox version has different emojis, so Nova can't color them.") }
            try font.write(to: file, options: .atomic)
        }
        for (name, sound) in profile.sounds ?? [:] {
            guard SoundSpot(rawValue: name) != nil, ModSound.fits(sound.data) else { throw RobloxModError.message("Choose the movement sounds again.") }
            try sound.data.write(to: safeFile("content/sounds/\(name)", root: resources), options: .atomic)
        }
        if profile.fpsMode == true {
            let settings = try RobloxFPS.writeFlags(app)
            _ = try run("/usr/bin/codesign", ["--force", "--sign", "-", settings.path]) // It sits next to the program, so it needs its own signature.
        }
        if profile.soundEnabled, let sound = profile.soundData {
            let target = profile.soundTarget ?? "ouch.ogg"
            guard ["ouch.ogg", "oof.ogg"].contains(target) else { throw RobloxModError.message("Unsupported sound target.") }
            try sound.write(to: safeFile("content/sounds/\(target)", root: resources), options: .atomic)
        }
        if profile.fontEnabled, let font = profile.fontData {
            let fonts = resources.appendingPathComponent("content/fonts", isDirectory: true)
            let families = fonts.appendingPathComponent("families", isDirectory: true)
            let files = try fm.contentsOfDirectory(at: families, includingPropertiesForKeys: nil).filter { $0.pathExtension.lowercased() == "json" }
            guard !files.isEmpty else { throw RobloxModError.message("This Roblox version has no local font families.") }
            let newName = "NovaCustomFont.\(profile.fontExtension)"
            let destination = fonts.appendingPathComponent(newName)
            guard !fm.fileExists(atPath: destination.path) else { throw RobloxModError.message("A custom font already exists in this copy.") }
            try font.write(to: destination, options: .atomic)
            for file in files {
                let checked = try safeFile("content/fonts/families/\(file.lastPathComponent)", root: resources)
                var json = try JSONSerialization.jsonObject(with: Data(contentsOf: checked)) as? [String: Any] ?? [:]
                guard var faces = json["faces"] as? [[String: Any]] else { continue }
                for index in faces.indices { faces[index]["assetId"] = "rbxasset://fonts/\(newName)" }
                json["faces"] = faces
                try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]).write(to: checked, options: .atomic)
            }
        }
        _ = try run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
        _ = try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        let result = ManagedRobloxRecord(versionID: id, profile: profile, created: Date())
        try JSONEncoder().encode(result).write(to: recordURL(directory), options: .atomic)
        completed = true
        return result
    }
}

/// Changes the colors in an emoji font. The drawings stay the same.
enum EmojiFont {
    static func recolor(_ font: Data, _ style: EmojiStyle) -> Data? {
        var b = [UInt8](font)
        func short(_ i: Int) -> Int { Int(b[i]) << 8 | Int(b[i + 1]) }
        func long(_ i: Int) -> Int { short(i) << 16 | short(i + 2) }
        func put(_ v: UInt32, _ i: Int) { for k in 0..<4 { b[i + k] = UInt8(truncatingIfNeeded: v >> UInt32(24 - 8 * k)) } }
        func sum(_ from: Int, _ count: Int) -> UInt32 {
            var total: UInt32 = 0
            for i in from..<min(from + count, b.count) { total = total &+ UInt32(b[i]) << UInt32(24 - 8 * ((i - from) % 4)) }
            return total
        }
        guard b.count > 12, b.count >= 12 + short(4) * 16 else { return nil }
        var tables: [String: (entry: Int, start: Int, size: Int)] = [:]
        for i in 0..<short(4) { let e = 12 + i * 16; tables[String(decoding: b[e..<e + 4], as: UTF8.self)] = (e, long(e + 8), long(e + 12)) }
        guard let colors = tables["CPAL"], let head = tables["head"], colors.size >= 12, colors.start + colors.size <= b.count, head.size >= 12, head.start + head.size <= b.count else { return nil }
        let first = colors.start + long(colors.start + 8), count = short(colors.start + 6)
        guard count > 0, first + count * 4 <= colors.start + colors.size else { return nil }
        for i in 0..<count { // Blue, green, red, and how solid it is.
            let at = first + i * 4, c = style.color(Double(b[at + 2]) / 255, Double(b[at + 1]) / 255, Double(b[at]) / 255)
            for (k, v) in [c.2, c.1, c.0].enumerated() { b[at + k] = UInt8((min(1, max(0, v)) * 255).rounded()) }
        }
        // Fonts carry sums over their own bytes.
        put(sum(colors.start, colors.size), colors.entry + 4); put(0, head.start + 8); put(0xB1B0AFBA &- sum(0, b.count), head.start + 8)
        return Data(b)
    }
}
