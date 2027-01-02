import CoreGraphics
import Foundation
import Metal

/// Draws a sky over the one in the game, for one stream of pictures.
final class SkyPainter: @unchecked Sendable {
    let faces: MTLTexture
    let finder = SkyFinder()
    fileprivate(set) var near: MTLTexture?, inside: MTLTexture?, painted: MTLTexture?
    private let skies: GameSkies?
    /// How much of the picture the window's title takes.
    var top = 0.0
    init(faces: MTLTexture, skies: GameSkies? = nil) { self.faces = faces; self.skies = skies }
    func forget() { finder.forget(); skies?.soon() }
    /// Looks at one picture. False when there's no sky to draw on.
    func look(_ bytes: UnsafeRawPointer, width: Int, height: Int, row: Int, scale: CGFloat, device: MTLDevice) -> Bool {
        if let skies, finder.match == nil { skies.search(device: device); finder.known = skies.all }
        guard width >= 200, height >= 200, finder.look(bytes.assumingMemoryBound(to: UInt8.self), width: width, height: height, row: row, scale: max(1, Int(scale)), top: top) else { return false }
        // New ones each time, because the GPU may still be reading the last ones.
        func texture(_ format: MTLPixelFormat, _ data: UnsafeRawPointer, _ size: Int) -> MTLTexture? {
            let t = device.makeTexture(descriptor: .texture2DDescriptor(pixelFormat: format, width: finder.wide, height: finder.high, mipmapped: false))
            t?.replace(region: MTLRegionMake2D(0, 0, finder.wide, finder.high), mipmapLevel: 0, withBytes: data, bytesPerRow: finder.wide * size); return t
        }
        near = texture(.rgba16Unorm, finder.near, 8); inside = texture(.r8Unorm, finder.inside, 1)
        return near != nil && inside != nil
    }
    /// Somewhere to put the picture when a shader goes over it too.
    func canvas(like t: MTLTexture) -> MTLTexture? {
        if painted?.width != t.width || painted?.height != t.height {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: t.width, height: t.height, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
            painted = t.device.makeTexture(descriptor: d)
        }
        return painted
    }
    /// The six sides, as the DXT1 pictures Nova makes for Roblox, in one texture.
    static func texture(_ sides: [Data], device: MTLDevice) -> MTLTexture? {
        func word(_ data: Data, _ i: Int) -> Int { Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self) }) }
        guard sides.count == 6, device.supportsBCTextureCompression, sides.allSatisfy({ $0.count > 128 && word($0, 3) == word(sides[0], 3) }) else { return nil }
        let size = word(sides[0], 3), levels = word(sides[0], 7), d = MTLTextureDescriptor()
        d.textureType = .type2DArray; d.pixelFormat = .bc1_rgba; d.width = size; d.height = size; d.arrayLength = 6; d.mipmapLevelCount = levels
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        for (slice, side) in sides.enumerated() {
            var offset = 128
            for level in 0..<levels {
                let s = size >> level, row = max(1, s / 4) * 8, bytes = row * max(1, s / 4)
                guard offset + bytes <= side.count else { return nil }
                side.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, s, s), mipmapLevel: level, slice: slice, withBytes: $0.baseAddress! + offset, bytesPerRow: row, bytesPerImage: bytes) }
                offset += bytes
            }
        }
        return t
    }
}

/// The sky that is picked on the Skies page: one of Nova's, or the one in a downloaded mod.
struct LiveSky: Equatable, Sendable {
    let sky: RobloxSky?, pack: URL?
    init?(_ mods: RobloxModProfile, directory: URL) {
        sky = mods.sky.flatMap(RobloxSky.init)
        let packs = sky != nil || mods.packIDs.isEmpty ? [] : RobloxPacks.list(directory).filter { p in RobloxSky.faces.allSatisfy { p.files.contains(RobloxSky.path($0)) } }
        pack = mods.packIDs.last { id in packs.contains { $0.id == id } }.flatMap { try? RobloxPacks.folder(directory, $0).appendingPathComponent("files") } // The last one wins in a copy too.
        if sky == nil && pack == nil { return nil }
    }
    func sides() -> [Data]? {
        guard let gpu = RobloxSkyGPU.shared else { return nil }
        let sides = RobloxSky.faces.enumerated().compactMap { index, face -> Data? in
            if let sky { return try? gpu.face(sky, UInt32(index)) }
            return pack.flatMap { try? Data(contentsOf: $0.appendingPathComponent(RobloxSky.path(face))) }.flatMap { gpu.texture($0, size: 1024) }
        }
        return sides.count == 6 ? sides : nil
    }
}
