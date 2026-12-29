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
    static var running: [URL] { NSRunningApplication.runningApplications(withBundleIdentifier: "com.roblox.RobloxPlayer").compactMap(\.bundleURL) }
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
    private static func run(_ executable: String, _ arguments: [String]) throws -> String {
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
    private static func cursorAt64(_ data: Data) throws -> Data {
        guard pngIsValid(data), let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let ctx = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw RobloxModError.message("Could not resize the cursor.")
        }
        let scale = min(64 / CGFloat(image.width), 64 / CGFloat(image.height))
        let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 64-h, width: w, height: h))
        guard let result = ctx.makeImage(),
              let png = NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:]) else {
            throw RobloxModError.message("Could not encode the cursor.")
        }
        return png
    }
    private static func cursorPNG(_ hex: String) throws -> Data {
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
        guard signature.contains("Signature=adhoc") else {
            throw RobloxModError.message("This Roblox build has a developer signature. Nova will not replace that signature.")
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
        if let preset = profile.texturePreset {
            try BuiltInAssets.applyTexture(preset, resources: resources, root: assetsRoot)
        }
        if let style = profile.loadingStyle, style != .original {
            try replaceResource("content/textures/ui/LoadingBKG.png", data: RobloxLoadingArt.render(profile), resources: resources)
        }
        if profile.cursorEnabled {
            let raw = try profile.cursorData ?? cursorPNG(profile.cursorColor)
            let image = try cursorAt64(raw)
            for name in ["content/textures/ArrowCursor.png", "content/textures/ArrowFarCursor.png",
                         "content/textures/Cursors/KeyboardMouse/ArrowCursor.png",
                         "content/textures/Cursors/KeyboardMouse/ArrowFarCursor.png"] {
                let file = try safeFile(name, root: resources)
                try image.write(to: file, options: .atomic)
            }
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
