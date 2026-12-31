import AppKit
import ImageIO
import Metal
import os
import simd

/// One sky a game brought along, as six pictures in Nova's order: front, left, back, right, up, down.
final class GameSky: @unchecked Sendable {
    static let side = 128, turns = 128, rises = 64
    let names: [String]
    /// Big, so only a sky that was found in the picture gets it. The search asks first, away from the drawing.
    private(set) lazy var faces: MTLTexture? = big()
    /// When Roblox downloaded it.
    let saved: Date
    private let pictures: () -> [CGImage], device: MTLDevice
    /// The same six pictures, small, and all of it on one map with every direction. Red, green and blue from 0 to 255.
    fileprivate let small = Grid(6 * 128 * 128, SIMD4<Float>()), soft = Grid(6 * 32 * 32, SIMD4<Float>()), map = Grid(128 * 64, SIMD4<Float>())
    /// Brightness at a third, and the tint. Games change how light their sky is more than how blue it is.
    @inline(__always) fileprivate static func tint(_ c: SIMD4<Float>) -> SIMD4<Float> { let y = c.x * 0.3 + c.y * 0.59 + c.z * 0.11; return SIMD4(y / 3, c.x - y, c.z - y, 0) }

    init?(_ pictures: @autoclosure @escaping () -> [CGImage], names: [String], saved: Date = .distantPast, device: MTLDevice) {
        self.pictures = pictures; self.names = names; self.saved = saved; self.device = device
        let six = pictures()
        guard six.count == 6 else { return nil }
        for (slice, picture) in six.enumerated() { for (grid, side) in [(small, 128), (soft, 32)] {
            guard let p = Self.pixels(picture, side) else { return nil }
            for i in 0..<side * side { grid.at[slice * side * side + i] = SIMD4<Float>(p[i]) * SIMD4(1, 1, 1, 0) }
        } }
        for y in 0..<Self.rises { for x in 0..<Self.turns {
            let up = (Float(y) + 0.5) / Float(Self.rises) * .pi - .pi / 2, around = (Float(x) + 0.5) / Float(Self.turns) * 2 * .pi
            map.at[y * Self.turns + x] = Self.color(soft, 32, SIMD3(sin(around) * cos(up), sin(up), -cos(around) * cos(up)))
        } }
    }
    private func big() -> MTLTexture? {
        let six = pictures()
        guard six.count == 6, let first = six.first, let queue = device.makeCommandQueue() else { return nil }
        let size = min(1024, first.width), d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: size, height: size, mipmapped: true)
        d.textureType = .type2DArray; d.arrayLength = 6
        guard let faces = device.makeTexture(descriptor: d), let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { return nil }
        for (slice, picture) in six.enumerated() {
            guard let big = Self.pixels(picture, size) else { return nil }
            faces.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, slice: slice, withBytes: big, bytesPerRow: size * 4, bytesPerImage: size * size * 4)
        }
        blit.generateMipmaps(for: faces); blit.endEncoding(); commands.commit(); commands.waitUntilCompleted()
        return faces
    }
    /// The picture at another size, as red, green, blue and nothing.
    static func pixels(_ image: CGImage, _ size: Int, clear: Bool = false) -> [SIMD4<UInt8>]? {
        var all = [SIMD4<UInt8>](repeating: .zero, count: size * size)
        return all.withUnsafeMutableBytes { bytes in
            guard let c = CGContext(data: bytes.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: (clear ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue) else { return false }
            c.interpolationQuality = .high; c.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size)); return true
        } ? all : nil
    }
    /// Which picture shows a direction, and where in it from -1 to 1. The same way round as Roblox joins them, and as `skyFragment` does.
    @inline(__always) static func spot(_ d: SIMD3<Float>) -> (face: Int, at: SIMD2<Float>) {
        let s = abs(d)
        if s.y >= s.x && s.y >= s.z { return (d.y > 0 ? 4 : 5, SIMD2(-d.z, d.y > 0 ? -d.x : d.x) / s.y) }
        if s.x >= s.z { return (d.x > 0 ? 1 : 3, SIMD2(d.x > 0 ? d.z : -d.z, -d.y) / s.x) }
        return (d.z < 0 ? 0 : 2, SIMD2(d.z < 0 ? d.x : -d.x, -d.y) / s.z)
    }
    static func direction(_ face: Int, _ p: SIMD2<Float>) -> SIMD3<Float> {
        switch face {
        case 0: return SIMD3(p.x, -p.y, -1)
        case 1: return SIMD3(1, -p.y, p.x)
        case 2: return SIMD3(-p.x, -p.y, 1)
        case 3: return SIMD3(-1, -p.y, -p.x)
        case 4: return SIMD3(-p.y, 1, -p.x)
        default: return SIMD3(p.y, -1, -p.x)
        }
    }
    @inline(__always) fileprivate static func color(_ grid: Grid<SIMD4<Float>>, _ side: Int, _ d: SIMD3<Float>) -> SIMD4<Float> {
        let (face, at) = spot(d), p = simd_clamp((at * 0.5 + 0.5) * Float(side) - 0.5, SIMD2(repeating: 0), SIMD2(repeating: Float(side) - 1.001))
        let x = Int(p.x), y = Int(p.y), fx = p.x - Float(x), fy = p.y - Float(y), c = grid.at + face * side * side + y * side + x
        let a = c[0] + (c[1] - c[0]) * fx, b = c[side] + (c[side + 1] - c[side]) * fx
        return a + (b - a) * fy
    }

    // MARK: Which six pictures are a sky

    /// The colors along a picture's four sides, just inside it: left, right, top, bottom.
    typealias Rim = [SIMD4<Float>]
    private static let along = 48
    static func rim(_ image: CGImage) -> Rim? {
        // Effects are see-through somewhere. A sky never is.
        guard let p = pixels(image, 128, clear: true), !p.contains(where: { $0.w < 250 }) else { return nil }
        func color(_ c: SIMD4<UInt8>) -> SIMD4<Float> { SIMD4<Float>(c) }
        let places = (0..<along).map { 4 + $0 * 119 / (along - 1) }
        return places.map { color(p[$0 * 128 + 1]) } + places.map { color(p[$0 * 128 + 126]) } + places.map { color(p[128 + $0]) } + places.map { color(p[126 * 128 + $0]) }
    }
    /// Where the twelve edges of the box meet: spots on the rim of one picture, and the same spots on the rim of its neighbor.
    private static let edges: [(a: Int, b: Int, spots: [(Int, Int)])] = {
        var list: [(a: Int, b: Int, spots: [(Int, Int)])] = []
        func index(_ p: SIMD2<Float>) -> Int {
            let side = abs(p.x) > abs(p.y) ? (p.x < 0 ? 0 : 1) : (p.y < 0 ? 2 : 3), t = side < 2 ? p.y : p.x
            return side * along + min(along - 1, max(0, Int((((t * 0.5 + 0.5) * 128 - 4) / 119 * Float(along - 1)).rounded())))
        }
        for a in 0..<6 { for side in 0..<4 {
            var spots: [(Int, Int)] = [], other = a
            for i in 0..<along {
                let t = ((4 + Float(i) * 119 / Float(along - 1)) / 128) * 2 - 1, out: Float = side % 2 == 0 ? -1.01 : 1.01
                let next = spot(direction(a, side < 2 ? SIMD2(out, t) : SIMD2(t, out))); other = next.face
                spots.append((side * along + i, index(next.at)))
            }
            if other > a { list.append((a, other, spots)) }
        } }
        return list
    }()
    /// Picks six pictures whose edges all continue on each other, in Nova's order. Nil when none do.
    /// The one below is -1 when it isn't there, because many games leave it out or use a plain color.
    static func box(_ rims: [Rim]) -> (order: [Int], off: Float)? {
        guard rims.count >= 5 else { return nil }
        let n = rims.count, costs = edges.map { e in (0..<n * n).map { k -> Float in
            if k / n == k % n { return 999 }
            let a = rims[k / n], b = rims[k % n]
            return e.spots.reduce(Float(0)) { let d = abs(a[$1.0] - b[$1.1]); return $0 + d.x + d.y + d.z } / Float(e.spots.count * 3)
        } }
        // How much there is to see along each edge.
        let detail = edges.map { e in rims.map { rim -> Float in
            let line = e.spots.map { rim[$0.0] }, middle = line.reduce(SIMD4<Float>(), +) / Float(line.count)
            return line.reduce(Float(0)) { let d = abs($1 - middle); return $0 + d.x + d.y + d.z } / Float(line.count * 3)
        } }
        let around = edges.indices.filter { edges[$0].b < 4 }, above = edges.indices.filter { edges[$0].b == 4 }, below = edges.indices.filter { edges[$0].b == 5 }
        var best: (order: [Int], off: Float)?, least = Float.infinity
        for i in 0..<n {
            var order = [i, -1, -1, -1, -1, -1]
            func cost(_ list: [Int]) -> Float { list.reduce(Float(0)) { $0 + costs[$1][order[edges[$1].a] * n + order[edges[$1].b]] } / Float(list.count) }
            for face in [1, 3, 2, 4, 5] {
                // Only the edges to pictures that are already there.
                let list = edges.indices.filter { e in let (a, b) = (edges[e].a, edges[e].b); return (a == face && order[b] >= 0) || (b == face && order[a] >= 0) }, used = order
                let costly = (0..<n).filter { !used.contains($0) }.map { j -> (Int, Float) in order[face] = j; return (j, cost(list)) }
                order[face] = costly.min { $0.1 < $1.1 }?.0 ?? -1
            }
            guard order[4] >= 0 else { continue }
            // The one below only decides when the one above has the same color all around and fits every way.
            let total = cost(around + above), under = order[5] < 0 ? 14 : min(14, cost(below)), worth = total + under * 0.1
            // Blank pictures fit together too. Around a sky, every edge has something on it that goes on next door.
            guard total < 14, worth < least, around.allSatisfy({ e in let d = detail[e][order[edges[e].a]]; return d > 1 && cost([e]) < d * 0.6 }) else { continue }
            if under >= 14 { order[5] = -1 }
            best = (order, total); least = worth
        }
        return best
    }
    /// A picture in one color, the average along the bottom of the four sides.
    static func plain(under sides: [Rim]) -> CGImage? {
        let spots = sides.flatMap { $0.suffix(along) }, c = spots.reduce(SIMD4<Float>(), +) / Float(max(1, spots.count)) / 255
        guard let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(srgbRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        return context.makeImage()
    }
}

/// Finds the skies of games among the pictures Roblox downloaded. Nova only reads them.
final class GameSkies: @unchecked Sendable {
    static let shared = GameSkies()
    private let folder: URL, lock = NSLock(), queue = DispatchQueue(label: "nova.game-sky", qos: .utility)
    private var list: [GameSky] = [], next = Date.distantPast, pause = 5.0
    private struct Picture { let url: URL, saved: Date, size: Int, rim: GameSky.Rim }
    private var pictures: [String: Picture?] = [:] // Only used on `queue`.
    init(folder: URL = FileManager.default.temporaryDirectory.appendingPathComponent("Roblox/rbx-storage", isDirectory: true)) { self.folder = folder }
    /// The newest first.
    var all: [GameSky] { lock.withLock { list } }
    /// A game was joined, so its sky will be there soon.
    func soon() { lock.withLock { pause = 5; next = min(next, Date().addingTimeInterval(5)) } }
    /// Looks again in the background: every few seconds at first, and less and less often while nothing new shows up.
    func search(device: MTLDevice) {
        let now = Date()
        guard lock.withLock({ if now < next { return false }; next = now.addingTimeInterval(600); return true }) else { return }
        queue.async { [self] in
            let before = all.count; find(device: device)
            lock.withLock { pause = list.count == before ? min(15, pause * 1.4) : 5; next = Date().addingTimeInterval(pause) }
        }
    }
    private static func image(_ url: URL) -> CGImage? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), let start = begin(data.prefix(4000)), let source = CGImageSourceCreateWithData(data.subdata(in: start..<data.count) as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
    /// Roblox puts a few lines of its own before the picture.
    private static func begin(_ head: Data) -> Int? { [Data([0x89, 0x50, 0x4E, 0x47]), Data([0xFF, 0xD8, 0xFF])].compactMap { head.range(of: $0)?.lowerBound }.min() }
    /// Looks at everything, however old: macOS doesn't say which pictures a game opened, only when each was opened for the first time.
    func find(device: MTLDevice) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        var fresh = false
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys)) else { return }
        var new: [(url: URL, saved: Date)] = []
        for case let url as URL in files {
            let name = url.lastPathComponent
            guard pictures[name] == nil, let v = try? url.resourceValues(forKeys: keys), v.isRegularFile == true, (v.fileSize ?? 0) > 1000, let saved = v.contentModificationDate else { continue }
            new.append((url, saved)); pictures[name] = .some(nil)
        }
        // Opening a thousand pictures takes a while, so three threads share it. More would slow the game down.
        let results = NSLock(), ways = 3
        DispatchQueue.concurrentPerform(iterations: ways) { way in
            for i in stride(from: way, to: new.count, by: ways) { autoreleasepool {
                let (url, saved) = new[i], name = url.lastPathComponent
                // The size is in the first bytes, so most files don't have to be opened up.
                guard let handle = try? FileHandle(forReadingFrom: url), let head = try? handle.read(upToCount: 4000), let at = Self.begin(head) else { return }
                try? handle.close()
                if head[at] == 0x89, at + 24 <= head.count {
                    func number(_ i: Int) -> Int { head[(at + i)..<(at + i + 4)].reduce(0) { $0 << 8 | Int($1) } }
                    guard number(16) == number(20), number(16) >= 256 else { return }
                }
                guard let image = Self.image(url) else { results.withLock { pictures[name] = nil }; return } // Roblox may still be writing it.
                guard image.width == image.height, image.width >= 256, let rim = GameSky.rim(image) else { return }
                results.withLock { pictures[name] = Picture(url: url, saved: saved, size: image.width, rim: rim); fresh = true }
            } }
        }
        guard fresh else { return }
        // Roblox downloads all six at about the same time.
        var found: [(sky: [Picture?], saved: Date)] = []
        for (_, same) in Dictionary(grouping: pictures.values.compactMap { $0 }, by: \.size) {
            var rest = same.sorted { $0.saved > $1.saved }
            while let last = rest.first {
                let group = rest.prefix { last.saved.timeIntervalSince($0.saved) < 5 }
                if let box = GameSky.box(group.map(\.rim)) {
                    let six = box.order.map { $0 < 0 ? nil : group[$0] }
                    found.append((six, six[0]!.saved)); rest.removeAll { p in six.contains { $0?.url == p.url } }
                } else { rest.removeFirst(max(1, group.count / 2)) } // Half, so six on both sides of the cut aren't missed.
            }
        }
        // shortcut: the newest 24. With more, trying them all in a game takes too long, so remember which sky a game had if players run into this.
        let old = all, skies = found.sorted { $0.saved > $1.saved }.prefix(24).compactMap { item -> GameSky? in
            let names = item.sky.map { $0?.url.lastPathComponent ?? "plain" }
            return old.first { $0.names == names } ?? GameSky(item.sky.compactMap { $0.map { Self.image($0.url) } ?? GameSky.plain(under: item.sky.prefix(4).compactMap { $0?.rim }) }, names: names, saved: item.saved, device: device)
        }
        lock.withLock { list = skies }
    }
}

/// How a known sky shows in a picture: where the camera looks, how wide it sees, and what the game does to the colors.
struct SkyMatch {
    var sky: GameSky, camera: SkyCamera, slope: Double
    var gain = SIMD4<Float>(repeating: 1), bias = SIMD4<Float>()
    /// How far off a color may be, which is learned from the game, and how well everything fits together.
    var fair: Float = 20, score: Float = 0, fit: Float = 0
    /// Which part of the picture it was found in.
    var part: Int?
}

/// Lines up a known sky with what a game shows.
final class SkyMatcher: @unchecked Sendable {
    /// A picture as squares, each with its average color as blue, green, red, and how much it changes inside.
    struct Squares { let mean: UnsafePointer<SIMD4<Int16>>, range: UnsafePointer<UInt8>, wide: Int, high: Int, top: Float }
    private struct Sample { var x, y: Float, color: SIMD4<Float> }
    private var samples: [Sample] = [], few: [Sample] = [], hits = Grid(0, UInt8(0)), sums = Grid(0, SIMD8<Float>()), wanted = Grid(0, SIMD4<Float>()), stack = Grid(0, Int32(0))
    private var shape = (0, 0)

    /// Where the middle of a square is, as slopes for a view that sees one up and one down. `top` is the part of the picture with the window's title.
    @inline(__always) private static func place(_ x: Int, _ y: Int, _ s: Squares) -> (Float, Float) {
        let height = Float(s.high) * (1 - s.top)
        return ((2 * Float(x) + 1 - Float(s.wide)) / height, (1 + s.top - (2 * Float(y) + 1) / Float(s.high)) / (1 - s.top))
    }
    @inline(__always) private static func rgb(_ m: SIMD4<Int16>) -> SIMD4<Float> { SIMD4(Float(m.z), Float(m.y), Float(m.x), 0) }
    /// The top of the picture in four parts that overlap. Over the whole picture, a little sky between walls gets lost.
    private static let parts = 4
    private func gather(_ s: Squares, part: Int? = nil) {
        samples.removeAll(keepingCapacity: true); few.removeAll(keepingCapacity: true)
        let from = Int((s.top * Float(s.high)).rounded(.up)), step = part == nil ? 3 : 2
        let left = part.map { s.wide * $0 / 5 } ?? 0, right = part.map { s.wide * ($0 + 2) / 5 } ?? s.wide, end = part == nil ? s.high : s.high * 37 / 100
        for y in stride(from: from + 1, to: end, by: step) { for x in stride(from: left + 1, to: right, by: step) where s.range[y * s.wide + x] < 90 {
            let (px, py) = Self.place(x, y, s); samples.append(Sample(x: px, y: py, color: Self.rgb(s.mean[y * s.wide + x])))
        } }
        guard part != nil else { return }
        for y in stride(from: from + 2, to: end - 1, by: 4) { for x in stride(from: left + 1, to: right - 1, by: 4) {
            var sum = SIMD4<Float>(); for j in -1...1 { for i in -1...1 { sum += Self.rgb(s.mean[(y + j) * s.wide + x + i]) } }
            let (px, py) = Self.place(x, y, s); few.append(Sample(x: px, y: py, color: sum / 9))
        } }
    }
    /// Moves the camera until the sky lies on what is in the picture. What isn't sky counts less and less.
    private func fit(_ m: SkyMatch, rounds: Int, soft: Int, loose: Bool, quick: Bool = false) -> SkyMatch {
        let samples = quick ? few : samples
        var m = m, yaw = Float(m.camera.yaw), pitch = Float(m.camera.pitch), slope = Float(m.slope); let begin = slope
        for round in 0..<rounds {
            let side = round < soft ? 32 : 128, grid = round < soft ? m.sky.soft : m.sky.small, step: Float = round < soft ? 0.02 : 0.006
            let near = loose ? max(10, 44 * pow(0.78, Float(round))) : max(9, 24 * pow(0.7, Float(round))), sy = sin(yaw), cy = cos(yaw), sp = sin(pitch), cp = cos(pitch)
            let sp2 = sin(pitch + step), cp2 = cos(pitch + step), sy2 = sin(yaw + step), cy2 = cos(yaw + step)
            @inline(__always) func at(_ x: Float, _ y: Float, _ sy: Float, _ cy: Float, _ sp: Float, _ cp: Float) -> SIMD4<Float> {
                let ahead = cp - y * sp; return GameSky.color(grid, side, SIMD3(x * cy + ahead * sy, y * cp + sp, x * sy - ahead * cy))
            }
            var h = simd_float3x3(diagonal: SIMD3(repeating: 1)), v = SIMD3<Float>(), n: Float = 0
            var s1 = SIMD4<Float>(), c1 = s1, ss = s1, sc = s1, cc = s1, rr = s1
            for s in samples {
                let x = s.x * slope, y = s.y * slope, old = at(x, y, sy, cy, sp, cp), r = old * m.gain + m.bias - s.color, far = dot(r, r) / (near * near)
                if far > 9 { continue }
                let w = 1 / ((1 + far) * (1 + far))
                n += w; s1 += old * w; c1 += s.color * w; ss += old * old * w; sc += old * s.color * w; cc += s.color * s.color * w; rr += r * r * w
                let a = (at(x, y, sy2, cy2, sp, cp) - old) * m.gain, b = (at(x, y, sy, cy, sp2, cp2) - old) * m.gain, c = (at(x * (1 + step), y * (1 + step), sy, cy, sp, cp) - old) * m.gain
                let ab = dot(a, b), ac = dot(a, c), bc = dot(b, c)
                h += simd_float3x3(SIMD3(dot(a, a), ab, ac) * w, SIMD3(ab, dot(b, b), bc) * w, SIMD3(ac, bc, dot(c, c)) * w)
                v += SIMD3(dot(a, r), dot(b, r), dot(c, r)) * w
            }
            guard n > 20 else { m.score = 0; break }
            m.score = n * Foundation.log(((cc / n - c1 * c1 / n / n).sum() + 12) / (rr.sum() / n + 12)) / Float(samples.count)
            // Held back a little, so a plain part of the sky can't send the camera off.
            h += simd_float3x3(diagonal: SIMD3(n * 0.02, n * 0.02, n * 0.03))
            let move = simd_clamp(h.inverse * v * step, SIMD3(-0.12, -0.12, -0.08), SIMD3(0.12, 0.12, 0.08))
            yaw -= move.x; pitch = min(1.55, max(-1.55, pitch - move.y)); slope = min(1.8, max(begin * 0.6, 0.12, slope * (1 - move.z)))
            // The game may show the sky lighter, darker or tinted. Without contrast to go by, the colors stay as they are.
            let hold = n * (loose ? 400 : 120), gain = (sc - s1 * c1 / n + hold * m.gain) / (ss - s1 * s1 / n + hold)
            m.gain = simd_clamp(gain, SIMD4(repeating: 0.3), SIMD4(repeating: 1.6)); m.bias = c1 / n - m.gain * s1 / n; m.gain.w = 1; m.bias.w = 0
        }
        m.camera = SkyCamera(yaw: Double(yaw), pitch: Double(pitch)); m.slope = Double(slope); return m
    }
    /// The most likely places for the camera when nothing is known yet.
    private func guesses(_ sky: GameSky, _ slope: Double, gain: SIMD4<Float>, bias: SIMD4<Float>) -> [SkyMatch] {
        let turns = GameSky.turns, rises = GameSky.rises, pitches = 26, ways = turns / 2, count = few.count
        let scores = Grid(pitches * ways, Float(0)), one = Grid(count * pitches * ways, Float(0)), shown = Grid(sky.map.count, SIMD4<Float>()), map = shown.at, wide = Float(slope), total = Float(pitches * ways)
        // The map as this game shows it.
        for i in 0..<shown.count { shown.at[i] = GameSky.tint(sky.map.at[i] * gain + bias) }
        few.withUnsafeBufferPointer { few in
            for i in 0..<count {
                let s = few[i], color = GameSky.tint(s.color), x = s.x * wide, y = s.y * wide, long = 1 / (x * x + y * y + 1).squareRoot(), row = one.at + i * pitches * ways; var sum: Float = 0
                for p in 0..<pitches {
                    let pitch = Float(p) * 0.105 - 1.2, sp = sin(pitch), cp = cos(pitch), around = atan2(x, cp - y * sp), up = asin(max(-1, min(1, (y * cp + sp) * long)))
                    let line = map + min(rises - 1, max(0, Int((up / .pi + 0.5) * Float(rises)))) * turns, first = Int((around / (2 * .pi) * Float(turns)).rounded(.down)) + turns
                    for w in 0..<ways {
                        let r = line[(first + w * 2) & (turns - 1)] - color, near = 1 / (1 + dot(r, r) / 500)
                        row[p * ways + w] = near * near; sum += near * near
                    }
                }
                // A gray floor looks a bit like clouds wherever the camera points, so what always fits says little.
                let share = 1 / (0.04 + sum / total)
                for j in 0..<pitches * ways { scores.at[j] += row[j] * share }
            }
        }
        var list: [SkyMatch] = [], taken: [(Int, Int)] = []
        for i in (0..<scores.count).sorted(by: { scores.at[$0] > scores.at[$1] }).prefix(600) {
            let p = i / ways, w = i % ways
            if taken.contains(where: { abs($0.0 - p) < 2 && min(abs($0.1 - w), ways - abs($0.1 - w)) < 2 }) { continue }
            taken.append((p, w))
            list.append(SkyMatch(sky: sky, camera: SkyCamera(yaw: (Double(w) * 2 + 0.5) / Double(turns) * 2 * .pi, pitch: Double(p) * 0.105 - 1.2), slope: slope, gain: gain, bias: bias))
            if list.count == 24 { break }
        }
        return list
    }
    /// Marks the squares that show this sky. Returns how much of the picture that is, how much of what changes in it the sky explains, and how far off the colors are.
    func mark(_ m: SkyMatch, _ s: Squares, into marks: UnsafeMutablePointer<UInt8>) -> (share: Double, fit: Float, off: Float) {
        let w = s.wide, h = s.high
        if shape != (w, h) { shape = (w, h); hits = Grid(w * h, 0); wanted = Grid(w * h, .zero); stack = Grid(w * h, 0); sums = Grid((w + 1) * (h + 1), .zero) }
        let hits = hits.at, wanted = wanted.at, sums = sums.at, from = Int((s.top * Float(h)).rounded(.up)), slope = Float(m.slope)
        let sy = Float(sin(m.camera.yaw)), cy = Float(cos(m.camera.yaw)), sp = Float(sin(m.camera.pitch)), cp = Float(cos(m.camera.pitch))
        for i in 0..<w * h { marks[i] = 0; hits[i] = 0 }
        for y in from..<h { for x in 0..<w {
            let (px, py) = Self.place(x, y, s), qx = px * slope, qy = py * slope, ahead = cp - qy * sp
            wanted[y * w + x] = simd_clamp(GameSky.color(m.sky.small, 128, SIMD3(qx * cy + ahead * sy, qy * cp + sp, qx * sy - ahead * cy)) * m.gain + m.bias, SIMD4(repeating: 0), SIMD4(repeating: 255))
        } }
        // How many squares around each one fit, and whether they get lighter and darker in the same places as the sky does.
        for y in 0..<h {
            var row = SIMD8<Float>()
            for x in 0..<w {
                let i = y * w + x
                if y >= from {
                    let a = wanted[i], c = Self.rgb(s.mean[i]), next = x + 1 < w ? wanted[i + 1] : a, below = y + 1 < h ? wanted[i + w] : a
                    let slack = min(24, abs(next - a).max() + abs(below - a).max()), off = abs(a - c).max() // Next to a cloud's edge, a tiny shift changes a lot.
                    let fits = off < m.fair + slack && Float(s.range[i]) < 34 + slack * 3
                    hits[i] = fits ? 1 : 0
                    let p = a.x * 0.3 + a.y * 0.59 + a.z * 0.11 - 128, q = c.x * 0.3 + c.y * 0.59 + c.z * 0.11 - 128
                    row += fits ? SIMD8(1, p, q, p * p, q * q, p * q, 1, 0) : SIMD8(0, 0, 0, 0, 0, 0, 1, 0)
                }
                sums[(y + 1) * (w + 1) + x + 1] = sums[y * (w + 1) + x + 1] + row
            }
        }
        @inline(__always) func around(_ x: Int, _ y: Int, _ r: Int) -> SIMD8<Float> {
            let x0 = max(0, x - r), y0 = max(0, y - r), x1 = min(w, x + r + 1), y1 = min(h, y + r + 1)
            return sums[y1 * (w + 1) + x1] - sums[y0 * (w + 1) + x1] - sums[y1 * (w + 1) + x0] + sums[y0 * (w + 1) + x0]
        }
        var all = SIMD8<Float>(), far: Float = 0
        for y in from..<h { for x in 0..<w where hits[y * w + x] != 0 {
            let close = around(x, y, 2); guard close[0] > close[6] * 0.55 else { continue }
            let a = around(x, y, 6), n = a[0], pp = a[3] / n - a[1] * a[1] / n / n, qq = a[4] / n - a[2] * a[2] / n / n, pq = a[5] / n - a[1] * a[2] / n / n
            // A plain wall can have a cloud's color, but not its shape.
            if pp > 30, pq < 0.55 * (pp * max(qq, 1)).squareRoot() || qq < pp * 0.2 { continue }
            let c = wanted[y * w + x]; if pp > 30 { hits[y * w + x] = 2 }
            marks[y * w + x] = pp <= 30 && c.z < c.x + 10 ? 3 : 1 // Flat and gray counts only as a part of more sky.
        } }
        // The real sky ends where something stands in front of it, so the color jumps there. A patch of gray floor that only looks like a cloud fades into more floor.
        let stack = stack.at
        for start in from * w..<w * h where marks[start] == 1 || marks[start] == 3 {
            var count = 1, next = 0, edge = 0, faint = 0, plain = marks[start] == 3 ? 1 : 0
            stack[0] = Int32(start); marks[start] = 255
            while next < count {
                let i = Int(stack[next]), x = i % w, c = Self.rgb(s.mean[i]); next += 1
                // A square on an edge has half of each side's color, so the jump shows in full only one further.
                @inline(__always) func reach(_ n: Int, _ step: Int, _ inside: Bool) {
                    let jump = Self.rgb(s.mean[n]) - c, on = n + step
                    if marks[n] != 0, marks[n] != 2, abs(jump - (wanted[n] - wanted[i])).max() < 14, !inside || marks[on] == 0 || marks[on] == 2 || abs(Self.rgb(s.mean[on]) - c - (wanted[on] - wanted[i])).max() < 14 { if marks[n] == 1 || marks[n] == 3 { if marks[n] == 3 { plain += 1 }; marks[n] = 255; stack[count] = Int32(n); count += 1 } }
                    else { edge += 1; if abs(jump).max() < 8 { faint += 1 } }
                }
                if x > 0 { reach(i - 1, -1, x > 1) }; if x < w - 1 { reach(i + 1, 1, x < w - 2) }; if i >= (from + 1) * w { reach(i - w, -w, i >= (from + 2) * w) }; if i < w * (h - 1) { reach(i + w, w, i < w * (h - 2)) }
            }
            if count < 12 || faint * 2 > edge || plain * 2 > count { for n in 0..<count { marks[Int(stack[n])] = 2 } }
        }
        // A small hole with sky all around it is sky too, unless its color is far off, like a bird's or a name tag's.
        for start in from * w..<w * h where marks[start] < 4 {
            var count = 1, next = 0, open = false
            stack[0] = Int32(start); marks[start] = 4
            while next < count {
                let i = Int(stack[next]), x = i % w; next += 1
                func reach(_ n: Int) { if marks[n] < 4 { marks[n] = 4; stack[count] = Int32(n); count += 1 } }
                if x == 0 || x == w - 1 || i >= w * (h - 1) { open = true }
                if x > 0 { reach(i - 1) }; if x < w - 1 { reach(i + 1) }; if i >= (from + 1) * w { reach(i - w) }; if i < w * (h - 1) { reach(i + w) }
            }
            if !open, count <= 60 { for n in 0..<count { let i = Int(stack[n]); if abs(wanted[i] - Self.rgb(s.mean[i])).max() < m.fair * 2 + 16 { marks[i] = 5 } } }
        }
        for i in from * w..<w * h where marks[i] == 5 { marks[i] = 255 }
        for y in from..<h { for x in 0..<w {
            guard marks[y * w + x] == 255 else { marks[y * w + x] = 0; continue }
            let c = wanted[y * w + x], p = c.x * 0.3 + c.y * 0.59 + c.z * 0.11 - 128, m2 = s.mean[y * w + x], q = Float(m2.z) * 0.3 + Float(m2.y) * 0.59 + Float(m2.x) * 0.11 - 128
            // How far off the colors are is learned where clouds have a shape. A wall that got in would allow for more wall.
            let shaped: Float = hits[y * w + x] == 2 ? 1 : 0.02
            all += SIMD8(1, p, q, p * p, q * q, p * q, (p - q) * (p - q), shaped); far += abs(c - Self.rgb(m2)).max() * shaped
        } }
        let n = max(1, all[0]), qq = all[4] / n - all[2] * all[2] / n / n
        return (Double(all[0]) / Double(w * (h - from)), (qq + 4) / (all[6] / n + 4), far / max(0.02, all[7]))
    }
    /// Follows the sky from the last picture. Fills `marks` and returns nil when it isn't there.
    func follow(_ s: Squares, _ last: SkyMatch, marks: UnsafeMutablePointer<UInt8>) -> SkyMatch? {
        gather(s)
        var m = fit(last, rounds: 7, soft: 2, loose: false)
        let now = mark(m, s, into: marks)
        // In a plain part of the sky there is little to explain. Anywhere else a wrong spot shows at once.
        guard now.share > 0.004, now.off < m.fair * 0.6, now.fit > 3 || now.off < m.fair * 0.35 else { return nil }
        m.fair += (min(20, max(9, now.off * 2.5 + 5)) - m.fair) * 0.1; m.fit = now.fit; return m
    }
    /// Looks for a sky again around where it should be, all in one picture. After a quick turn, or after looking at the ground, that guess is some degrees off,
    /// and a search in every direction takes so long that the old sky flashes.
    func again(_ s: Squares, _ last: SkyMatch, marks: UnsafeMutablePointer<UInt8>) -> SkyMatch? {
        var spots: [SkyMatch] = []
        for part in 0..<Self.parts {
            gather(s, part: part); var best: SkyMatch?
            for up in -2...2 { for side in -2...2 {
                var m = last; m.camera.yaw += Double(side) * 0.15; m.camera.pitch += Double(up) * 0.15; m.score = 0
                m = fit(m, rounds: 6, soft: 6, loose: true, quick: true)
                if m.score > best?.score ?? 1 { best = m }
            } }
            if var m = best { m = fit(m, rounds: 14, soft: 0, loose: false); m.part = part; spots.append(m) }
        }
        for var m in spots.sorted(by: { $0.score > $1.score }).prefix(2) where clear(&m, s, marks) { return m }
        return nil
    }
    /// Takes over a spot that was found in a picture from a moment ago.
    func take(_ s: Squares, _ found: SkyMatch, marks: UnsafeMutablePointer<UInt8>) -> SkyMatch? {
        gather(s, part: found.part)
        var m = fit(fit(found, rounds: 6, soft: 4, loose: true), rounds: 16, soft: 0, loose: false)
        if clear(&m, s, marks) { return m }
        Self.log.notice("Not kept: sky \(m.sky.names[0].prefix(4), privacy: .public), score \(m.score)"); return nil
    }
    /// Whether a spot is surely the sky. In 206 real pictures and 168 made-up ones of a game like RIVALS, wrong spots that explained enough of the picture scored up to 1.73,
    /// and up to 1.93 with a made-up sky that has large plain clouds. Right ones that could be told apart scored over 2.2 and explained 30 or more.
    private func clear(_ m: inout SkyMatch, _ s: Squares, _ marks: UnsafeMutablePointer<UInt8>) -> Bool {
        guard m.score > 2.2 else { return false }
        m.fair = 20; m.fair = min(20, max(9, mark(m, s, into: marks).off * 2.5 + 5))
        let now = mark(m, s, into: marks)
        m.fit = now.fit; return now.share > 0.02 && now.fit > 12
    }
    private static let log = Logger(subsystem: "NovaLauncher", category: "sky")
    /// Looks in every direction for one sky, a different one each `turn`. That takes a few pictures long, so it runs next to the game, and `result` has the answer.
    /// `last` is how the sky showed before it was lost.
    func search(_ s: Squares, last: SkyMatch?, known: [GameSky], turn: Int, wait: Bool) {
        guard free, let sky = last?.sky ?? (known.isEmpty ? nil : known[turn % known.count]) else { return }
        // The next picture of the game goes in the same place, so this works on a copy.
        let count = s.wide * s.high, mean = Grid(count, SIMD4<Int16>()), range = Grid(count, UInt8(0))
        mean.at.update(from: s.mean, count: count); range.at.update(from: s.range, count: count)
        let copy = Squares(mean: mean.at, range: range.at, wide: s.wide, high: s.high, top: s.top)
        lock.withLock { busy = true; answer = nil }
        let work = { [self] in
            let results = NSLock(), helpers = helpers; var top: SkyMatch? // The helpers have to exist before the parts start: made by all of them at once, they crashed Nova.
            DispatchQueue.concurrentPerform(iterations: Self.parts) { part in
                let m = helpers[part], marks = Grid(count, UInt8(0)); var starts: [SkyMatch] = []
                m.gather(copy, part: part)
                // Most games see 70 degrees up and down, and RIVALS about 116. Many games make their sky paler than its pictures.
                for slope in last.map({ [$0.slope] }) ?? [70.0, 95, 116].map({ tan($0 * .pi / 360) }) {
                    for (gain, bias) in last.map({ [($0.gain, $0.bias)] }) ?? [(.one, .zero), (SIMD4(0.55, 0.55, 0.55, 1), SIMD4(83, 83, 83, 0))] {
                        starts += m.guesses(sky, slope, gain: gain, bias: bias).map { m.fit($0, rounds: 7, soft: 7, loose: true, quick: true) }.sorted { $0.score > $1.score }.prefix(4)
                    }
                }
                for var spot in starts.sorted(by: { $0.score > $1.score }).prefix(8).map({ m.fit($0, rounds: 12, soft: 0, loose: false) }).sorted(by: { $0.score > $1.score }).prefix(3) where m.clear(&spot, copy, marks.at) {
                    spot.part = part; results.withLock { if spot.score > top?.score ?? 0 { top = spot } }
                }
            }
            withExtendedLifetime((mean, range)) {}
            if let top { Self.log.notice("Found sky \(sky.names[0].prefix(4), privacy: .public), score \(top.score), view \(atan(top.slope) * 360 / .pi)") }
            else if turn % 40 == 0 { Self.log.notice("No sky, \(known.count) known") }
            if top?.sky.faces == nil { top = nil }
            lock.withLock { busy = false; answer = top }
        }
        if wait { work() } else { Self.queue.async(execute: work) }
    }
    private lazy var helpers = (0..<Self.parts).map { _ in SkyMatcher() }
    private static let queue = DispatchQueue(label: "nova.sky-search", qos: .userInitiated)
    private let lock = NSLock()
    private var busy = false, answer: SkyMatch?
    var free: Bool { lock.withLock { !busy } }
    /// The spot the last search found, once.
    var result: SkyMatch? { lock.withLock { defer { answer = nil }; return answer } }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
