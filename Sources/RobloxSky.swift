import Foundation
import Metal
import ImageIO

/// Skies that Nova draws itself. Nothing is downloaded, and every one is drawn at full size on this Mac when a copy is built.
enum RobloxSky: String, CaseIterable, Identifiable {
    case stars, milkyWay, galaxy, purple, ocean, ember, blackHole, planet, aurora, sunset, candy, clear
    var id: String { rawValue }
    var index: UInt32 { UInt32(Self.allCases.firstIndex(of: self)!) }
    var name: String {
        switch self {
        case .stars: return "Deep Space"
        case .milkyWay: return "Milky Way"
        case .galaxy: return "Spiral Galaxy"
        case .purple: return "Purple Nebula"
        case .ocean: return "Ocean Nebula"
        case .ember: return "Ember Nebula"
        case .blackHole: return "Black Hole"
        case .planet: return "Ringed Planet"
        case .aurora: return "Northern Lights"
        case .sunset: return "Sunset"
        case .candy: return "Cotton Candy"
        case .clear: return "Clear Day"
        }
    }
    /// The six pictures Roblox uses for its default sky, in the order the shader numbers them.
    static let faces = ["ft", "lf", "bk", "rt", "up", "dn"]
    static func path(_ face: String) -> String { "PlatformContent/pc/textures/sky/sky512_\(face).tex" }
    /// Roblox's own pictures are 1024 wide. Twice that keeps stars sharp on big screens.
    static let size = 2048

    func apply(resources: URL) throws {
        guard let gpu = RobloxSkyGPU.shared else { throw RobloxModError.message("This Mac can't draw the sky.") }
        for (index, face) in Self.faces.enumerated() {
            try RobloxModBuilder.replaceResource(Self.path(face), data: gpu.face(self, UInt32(index)), resources: resources)
        }
    }
}

final class RobloxSkyGPU: @unchecked Sendable {
    static let shared = RobloxSkyGPU()
    private let device: MTLDevice, queue: MTLCommandQueue, blocks, view, picture: MTLComputePipelineState
    private struct Uniforms { var style, face, size, height: UInt32 }
    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.source, options: nil),
              let blocks = library.makeFunction(name: "skyBlocks").flatMap({ try? device.makeComputePipelineState(function: $0) }),
              let view = library.makeFunction(name: "skyView").flatMap({ try? device.makeComputePipelineState(function: $0) }),
              let picture = library.makeFunction(name: "pictureBlocks").flatMap({ try? device.makeComputePipelineState(function: $0) }) else { return nil }
        self.device = device; self.queue = queue; self.blocks = blocks; self.view = view; self.picture = picture
    }
    private func run(_ pipeline: MTLComputePipelineState, _ uniforms: Uniforms, width: Int, height: Int, stride: Int, input: MTLBuffer? = nil) -> Data? {
        var u = uniforms
        guard let buffer = device.makeBuffer(length: width * height * stride, options: .storageModeShared) else { return nil }
        // In strips, so the screen never waits long for the GPU.
        for top in Swift.stride(from: 0, to: height, by: 128) {
            guard let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else { return nil }
            var first = UInt32(top)
            encoder.setComputePipelineState(pipeline)
            encoder.setBuffer(buffer, offset: 0, index: 0)
            encoder.setBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.setBytes(&first, length: 4, index: 2)
            if let input { encoder.setBuffer(input, offset: 0, index: 3) }
            encoder.dispatchThreads(MTLSize(width: width, height: min(128, height - top), depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
            encoder.endEncoding(); commands.commit(); commands.waitUntilCompleted()
            guard commands.status == .completed else { return nil }
        }
        return Data(bytes: buffer.contents(), count: width * height * stride)
    }
    /// One side of the sky as a DXT1 picture with smaller copies, the format Roblox ships its own sky in.
    func face(_ sky: RobloxSky, _ face: UInt32, size: Int = RobloxSky.size) throws -> Data {
        let levels = size.trailingZeroBitCount + 1
        var data = Self.header(size, levels: levels)
        for level in 0..<levels {
            let side = size >> level, count = max(1, side / 4)
            guard let bytes = run(blocks, Uniforms(style: sky.index, face: face, size: UInt32(side), height: 0), width: count, height: count, stride: 8) else {
                throw RobloxModError.message("The sky could not be drawn.")
            }
            data.append(bytes)
        }
        return data
    }
    /// Turns another picture into the same format. `size` is how wide it has to be, or nil for its own width.
    func texture(_ file: Data, size wanted: Int? = nil) -> Data? {
        guard let source = CGImageSourceCreateWithData(file as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width <= 8192, image.height <= 8192 else { return nil }
        var size = 4
        while size < min(RobloxSky.size, wanted ?? max(image.width, image.height)) { size *= 2 }
        let levels = size.trailingZeroBitCount + 1
        var data = Self.header(size, levels: levels)
        for level in 0..<levels {
            let side = size >> level, count = max(1, side / 4)
            guard let pixels = device.makeBuffer(length: side * side * 4, options: .storageModeShared),
                  let c = CGContext(data: pixels.contents(), width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            c.interpolationQuality = .high; c.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            guard let bytes = run(picture, Uniforms(style: 0, face: 0, size: UInt32(side), height: 0), width: count, height: count, stride: 8, input: pixels) else { return nil }
            data.append(bytes)
        }
        return data
    }
    static func header(_ size: Int, levels: Int) -> Data {
        var words = [UInt32](repeating: 0, count: 32)
        words[0] = 0x2053_4444 // "DDS "
        words[1] = 124; words[2] = 0xA1007; words[3] = UInt32(size); words[4] = UInt32(size)
        words[5] = UInt32(size * size / 2); words[7] = UInt32(levels)
        words[19] = 32; words[20] = 4; words[21] = 0x3154_5844 // "DXT1"
        words[27] = 0x401008
        return words.withUnsafeBufferPointer { Data(buffer: $0) } // Macs are little-endian, like the format.
    }
    /// What the sky looks like from the ground, for the picker.
    func preview(_ sky: RobloxSky, width: Int = 480, height: Int = 270) -> CGImage? {
        guard let pixels = run(view, Uniforms(style: sky.index, face: 0, size: UInt32(width), height: UInt32(height)), width: width, height: height, stride: 4),
              let provider = CGDataProvider(data: pixels as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Uniforms { uint style, face, size, height; };

    float3 hash3(float3 p) {
        p = fract(p * float3(0.1031, 0.1030, 0.0973)); p += dot(p, p.yxz + 33.33);
        return fract((p.xxy + p.yxx) * p.zyx);
    }
    float noise(float3 p) {
        float3 c = floor(p), f = p - c, w = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
        float v[8];
        for (int i = 0; i < 8; i++) {
            float3 o = float3(i & 1, i >> 1 & 1, i >> 2);
            v[i] = dot(hash3(c + o) * 2.0 - 1.0, f - o);
        }
        float4 x = mix(float4(v[0], v[2], v[4], v[6]), float4(v[1], v[3], v[5], v[7]), w.x);
        return mix(mix(x.x, x.y, w.y), mix(x.z, x.w, w.y), w.z);
    }
    // Both give about 0 to 1.
    float cloud(float3 p, int octaves) {
        float sum = 0, size = 0.5;
        for (int i = 0; i < octaves; i++) { sum += size * noise(p); p = p * 2.03 + 17.1; size *= 0.5; }
        return saturate(sum * 1.1 + 0.5);
    }
    float ridge(float3 p, int octaves) {
        float sum = 0, size = 0.5;
        for (int i = 0; i < octaves; i++) { sum += size * (1.0 - abs(noise(p)) * 2.0); p = p * 2.07 + 9.7; size *= 0.5; }
        return saturate(sum);
    }
    float3 warmth(float t) { return t < 0.5 ? mix(float3(0.55, 0.70, 1.0), float3(1.0), t * 2.0) : mix(float3(1.0), float3(1.0, 0.72, 0.45), t * 2.0 - 1.0); }

    // `amount` is how many of the spots hold a star. `px` is how wide one pixel is, so stars never flicker or disappear.
    float3 layer(float3 d, float scale, float amount, float px, float power) {
        float3 p = d * scale, base = floor(p - 0.5), sum = 0;
        for (int i = 0; i < 8; i++) {
            float3 cell = base + float3(i & 1, i >> 1 & 1, i >> 2), a = hash3(cell + 3.1);
            if (a.x > amount) continue;
            float3 at = cell + 0.25 + 0.5 * hash3(cell + 71.7);
            if (abs(length(at) - scale) > 0.35) continue; // Only cells on the sphere, or a star is cut off where its cell ends.
            float away = length(d - normalize(at)), bright = pow(a.y, power), r = px * (0.62 + 0.75 * bright);
            sum += warmth(a.z) * ((0.018 + 2.6 * bright) * exp(-away * away / (r * r)) + 0.10 * bright * bright * exp(-away / (r * 3.4))) * smoothstep(0.40, 0.25, away * scale);
        }
        return sum;
    }
    float3 stars(float3 d, float px, float amount) {
        float small = min(1.0, 0.0011 / px); // Small pictures would otherwise be all stars.
        return layer(d, 24.0, 0.09 * amount, px * 1.5, 5.0) * 1.5 + layer(d, 80.0, 0.17 * amount, px, 8.0) * mix(0.5, 1.0, small) + layer(d, 190.0, 0.30 * amount, px * 0.85, 6.0) * 0.55 * small;
    }
    void around(float3 g, thread float3 &right, thread float3 &up) { right = normalize(cross(g, float3(0, 1, 0))); up = cross(right, g); }
    constant float3 spot = float3(0.10, 0.36, -0.93); // Where the big thing in the sky is: in front, above the horizon.

    float3 deep(float3 d, float px) {
        float haze = cloud(d * 1.7 + 4.0, 5), other = cloud(d * 2.3 + 40.0, 5);
        float3 c = float3(0.0025, 0.004, 0.011) + float3(0.010, 0.020, 0.055) * pow(haze, 3.0) * 1.6 + float3(0.035, 0.012, 0.050) * pow(other, 4.0) * 1.8;
        return c + stars(d, px, 1.25);
    }
    float3 milky(float3 d, float px) {
        float3 n = normalize(float3(0.62, 0.52, 0.38)), core = normalize(float3(0.30, 0.18, -0.90));
        core = normalize(core - n * dot(core, n));
        float bend = (cloud(d * 2.2 + 3.0, 4) - 0.5) * 0.22, b = dot(d, n) + bend, toward = smoothstep(-0.5, 1.0, dot(d, core));
        float wide = exp(-b * b * mix(26.0, 13.0, toward)), thin = exp(-b * b * mix(130.0, 55.0, toward));
        float puff = cloud(d * 5.0 + 11.0, 6), fine = cloud(d * 14.0 + 2.0, 5);
        float lane = smoothstep(0.50, 0.80, ridge(d * 3.1 + 7.0, 6) * 0.72 + cloud(d * 6.5, 5) * 0.42) * exp(-pow(b + 0.02, 2.0) * 85.0);
        float3 c = float3(0.003, 0.005, 0.012);
        c += wide * (0.35 + puff) * mix(float3(0.022, 0.045, 0.125), float3(0.085, 0.052, 0.115), toward);
        c += thin * (0.25 + 1.5 * puff * fine) * mix(float3(0.10, 0.14, 0.30), float3(0.66, 0.40, 0.27), toward) * (0.55 + 1.1 * toward);
        c += thin * pow(cloud(d * 9.0 + 60.0, 4), 7.0) * float3(2.2, 0.35, 0.75);
        c *= 1.0 - 0.90 * lane;
        return c + stars(d, px, 1.0 + 1.1 * wide) * (1.0 - 0.55 * lane) + layer(d, 330.0, 0.95 * wide, px * 0.8, 6.0) * 0.25 * wide * (1.0 - lane) * min(1.0, 0.0011 / px);
    }
    float3 spiral(float3 d, float px) {
        float3 c = deep(d, px) * 0.85, right, up, g = normalize(spot); around(g, right, up);
        float front = dot(d, g);
        if (front < 0.25) return c;
        float2 p = float2(dot(d, right), dot(d, up)) / front;
        p = float2(p.x * 0.906 + p.y * 0.423, p.y * 0.906 - p.x * 0.423); p.y /= 0.52; // Seen from the side a little.
        float r = length(p) / 0.62, a = atan2(p.y, p.x), rough = cloud(float3(p * 5.0, 1.0), 6) - 0.5, turn = 2.0 * a - 5.4 * log(r + 0.045) + rough * 2.2;
        float arm = pow(0.5 + 0.5 * cos(turn), 2.2), dust = pow(0.5 + 0.5 * cos(turn + 1.05), 5.0), fall = exp(-r * 2.9) * smoothstep(1.55, 0.7, r);
        float grain = cloud(float3(p * 17.0, 4.0), 6), knots = pow(cloud(float3(p * 26.0, 8.0), 4), 6.0);
        float3 glow = (0.16 + arm * (0.35 + 1.6 * grain)) * fall * mix(float3(1.25, 0.86, 0.60), float3(0.42, 0.62, 1.35), smoothstep(0.05, 0.42, r));
        glow *= 1.0 - 0.72 * dust * smoothstep(0.05, 0.16, r) * (0.5 + grain);
        glow += arm * fall * knots * float3(9.0, 2.0, 4.4) * smoothstep(0.12, 0.3, r);
        glow += float3(1.7, 1.25, 0.85) * (exp(-r * r * 190.0) * 1.5 + exp(-r * 15.0) * 0.75);
        float grains = smoothstep(1.3, 0.1, r);
        return c * (1.0 - 0.6 * saturate(fall * 3.0)) + glow * 1.35 + layer(d, 420.0, 0.95 * grains * (0.25 + arm), px * 0.75, 5.0) * 0.30 * grains * min(1.0, 0.0011 / px);
    }
    float3 nebula(float3 d, float px, float3 low, float3 mid, float3 high, float seed) {
        float3 q = d * 1.25 + seed, w = float3(cloud(q + 1.7, 5), cloud(q + 9.2, 5), cloud(q + 4.1, 5)) - 0.5;
        float body = cloud(q * 1.25 + w * 2.6, 7), shape = cloud(q * 0.8 + w * 1.1 + 20.0, 4), fil = ridge(q * 2.2 + w * 3.4 + 3.0, 7);
        float gas = smoothstep(0.34, 0.86, body * 0.72 + shape * 0.42), dark = smoothstep(0.52, 0.86, ridge(q * 1.7 + w * 2.0 + 31.0, 6));
        float3 c = float3(0.004, 0.004, 0.012) + low * (0.10 + 0.9 * gas) * 0.20;
        c += mix(low, mid, smoothstep(0.35, 0.80, body)) * gas * gas * 0.50;
        c += mid * pow(fil, 5.0) * gas * 0.75;
        c += high * pow(gas, 6.0) * pow(fil, 3.0) * 1.15;
        c *= 1.0 - 0.88 * dark * (0.35 + 0.65 * gas);
        return c + stars(d, px, 1.1) * (1.0 - 0.45 * dark);
    }
    // Light really bends here: each ray is followed around the hole, which is what folds the disc up over the top.
    float3 hole(float3 d, float px) {
        float3 g = normalize(spot), right, up; around(g, right, up);
        float front = dot(d, g);
        if (front < 0.55) return deep(d, px);
        float3 eye = float3(0, 1.75, 17.5), look = normalize(-eye), side = float3(1, 0, 0), top = cross(side, look);
        side = normalize(side + top * 0.22); top = cross(side, look);
        float3 v = normalize(look * front + side * dot(d, right) + top * dot(d, up)), p = eye, c = 0;
        float spin = length_squared(cross(p, v)), left = 1.0; bool lost = false;
        for (int i = 0; i < 420; i++) {
            float r = length(p), h = clamp(r * 0.055, 0.025, 0.6);
            v += -1.5 * spin * p / pow(r, 5.0) * h;
            float3 next = p + v * h;
            if (p.y * next.y < 0.0) {
                float3 at = mix(p, next, p.y / (p.y - next.y)); float q = length(at);
                if (q > 2.6 && q < 9.4) {
                    float a = atan2(at.z, at.x), t = (q - 2.6) / 6.8;
                    float bands = cloud(float3(q * 3.4, cos(a + 5.0 / q) * 1.6, sin(a + 5.0 / q) * 1.6), 5), streak = cloud(float3(q * 13.0, cos(a) * 2.0, sin(a) * 2.0), 3);
                    float solid = smoothstep(0.0, 0.05, t) * smoothstep(1.0, 0.45, t) * (0.25 + 1.25 * bands * (0.5 + streak));
                    float speed = 1.0 + 0.62 * at.x / q / sqrt(q * 0.42); // The side turning toward you is brighter.
                    float3 hot = mix(float3(1.0, 0.86, 0.66), float3(1.0, 0.36, 0.07), smoothstep(0.0, 0.55, t));
                    c += left * hot * solid * pow(speed, 3.0) * mix(3.4, 0.55, smoothstep(0.0, 0.7, t));
                    left *= 1.0 - saturate(solid * 0.85);
                }
            }
            p = next;
            if (length_squared(p) < 1.0) { lost = true; break; }
            if (length_squared(p) > 700.0) break;
        }
        if (!lost) {
            float3 back = normalize(g * dot(v, look) + right * dot(v, side) + up * dot(v, top));
            c += left * mix(deep(back, px), deep(d, px), smoothstep(0.62, 0.55, front));
        }
        return c;
    }
    float3 ringed(float3 d, float px) {
        float3 c = nebula(d, px, float3(0.03, 0.05, 0.14), float3(0.05, 0.10, 0.20), float3(0.16, 0.20, 0.30), 12.0) * 0.75;
        float3 g = normalize(spot), sun = normalize(float3(-0.72, 0.42, 0.50)), n = normalize(float3(0.34, 0.92, 0.04)), o = -g * 10.0;
        float b = dot(o, d), size = 2.35, k = b * b - (dot(o, o) - size * size), hit = 1e9, edge = px * 10.0;
        float near = sqrt(max(0.0, dot(o, o) - b * b)); // How close this ray passes to the middle.
        if (k > 0.0 && b < 0.0) {
            hit = -b - sqrt(k);
            float3 s = (o + d * hit) / size; float up = dot(s, n), wobble = cloud(s * 3.0 + 5.0, 5) - 0.5;
            float band = cloud(float3(up * 7.0 + wobble * 0.55, 2.0, 7.0), 5), fine = cloud(float3(up * 26.0 + wobble * 1.8, 5.0, 1.0), 4);
            float3 skin = mix(float3(0.42, 0.20, 0.13), float3(0.98, 0.76, 0.52), smoothstep(0.25, 0.75, band * 0.75 + fine * 0.28));
            skin = mix(skin, float3(0.72, 0.34, 0.24), 0.65 * smoothstep(0.06, 0.0, length(float2((up + 0.32) * 1.9, dot(s, normalize(cross(n, g))) - 0.12)) - 0.11));
            float light = smoothstep(-0.10, 0.95, dot(s, sun)), t = -dot(s, n) / dot(sun, n);
            if (t > 0.0) { float q = length(s + sun * t); light *= 1.0 - 0.60 * smoothstep(1.30, 1.36, q) * smoothstep(2.25, 2.2, q); }
            float rim = pow(1.0 - saturate(dot(s, -d)), 3.0);
            float3 lit = skin * light * 1.05 + float3(0.30, 0.42, 0.75) * rim * light * 0.7 + skin * 0.006;
            c = mix(c, lit, smoothstep(0.0, edge, size - near));
        } else if (b < 0.0) c += float3(0.25, 0.35, 0.65) * exp(-(near - size) * 7.0) * 0.16 * saturate(dot(normalize(o - d * b), sun) + 0.45);
        float t = -dot(o, n) / dot(d, n);
        if (t > 0.0 && t < hit) {
            float3 at = o + d * t; float q = length(at) / size;
            if (q > 1.28 && q < 2.28) {
                float grooves = cloud(float3(q * 34.0, 0.5, 3.0), 5), wide = cloud(float3(q * 7.0, 9.0, 1.0), 3);
                float solid = smoothstep(1.28, 1.36, q) * smoothstep(2.28, 2.20, q) * (0.30 + 0.95 * grooves) * (0.45 + wide) * (1.0 - 0.92 * smoothstep(0.035, 0.015, abs(q - 1.93)));
                float across = dot(at, sun), away = length(at - sun * across), shade = across < 0.0 ? smoothstep(size * 0.97, size * 1.03, away) : 1.0;
                c = mix(c, mix(float3(0.80, 0.66, 0.52), float3(0.92, 0.88, 0.84), grooves) * (0.03 + 0.85 * shade), saturate(solid));
            }
        }
        return c;
    }
    float3 aurora(float3 d, float px) {
        float mirror = smoothstep(0.0, 0.16, -d.y); d.y = abs(d.y);
        float3 c = mix(float3(0.010, 0.034, 0.052), float3(0.002, 0.005, 0.016), smoothstep(0.0, 0.55, d.y)) + stars(d, px, 1.0) * smoothstep(0.02, 0.25, d.y);
        float3 sum = 0; float jitter = hash3(d * 900.0).x;
        for (int i = 0; i < 56; i++) {
            float h = (float(i) + jitter) / 56.0;
            float2 at = d.xz / (d.y + 0.22) * (1.0 + h * 0.42);
            float3 q = float3(at * 0.62, 2.0);
            float2 sway = float2(noise(float3(at * 0.9, 8.0)), noise(float3(at * 0.9, 21.0))) * 1.5; float sheet = 1.0 - abs(noise(float3(at * float2(0.50, 0.95) + sway, 6.0))) * 2.0;
            float line = pow(saturate(sheet), 26.0) * smoothstep(0.36, 0.62, cloud(q * 0.9 + 30.0, 3)), rays = 0.20 + 1.3 * pow(cloud(float3(at * 7.0, 3.0), 3), 1.6);
            sum += mix(mix(float3(0.10, 1.00, 0.46), float3(0.08, 0.72, 0.78), smoothstep(0.1, 0.5, h)), float3(0.62, 0.16, 0.85), smoothstep(0.45, 1.0, h)) * line * rays * exp(-h * 2.1) * smoothstep(0.0, 0.05, h);
        }
        c += sum * 0.105 * smoothstep(0.02, 0.22, d.y);
        c += float3(0.008, 0.045, 0.036) * exp(-d.y * 7.0);
        return c * mix(1.0, 0.38, mirror);
    }
    float3 dusk(float3 d, float px, float3 top, float3 middle, float3 low, float3 light, float3 shade, float starry, float cover) {
        float mirror = smoothstep(0.0, 0.16, -d.y); d.y = abs(d.y);
        float3 sun = normalize(float3(0.12, 0.075, -1.0)); float near = saturate(dot(d, sun));
        float3 c = mix(low, middle, smoothstep(0.0, 0.26, d.y)); c = mix(c, top, smoothstep(0.16, 0.85, d.y));
        c += light * (pow(near, 9.0) * 0.30 + pow(near, 70.0) * 0.55 + smoothstep(0.99935, 0.99965, near) * 3.0 * (1.0 - mirror) * step(0.1, starry)); // Roblox adds its own sun to the day skies.
        c += stars(d, px, 0.8) * starry * smoothstep(0.35, 0.9, d.y);
        float2 at = d.xz / (d.y + 0.10); float3 p = float3(at * 0.55, 3.0), w = float3(cloud(p * 1.3 + 5.0, 4) - 0.5) * 0.9;
        float body = cloud(p + w, 7), toward = cloud(p + w + float3(normalize(sun.xz) * 0.16, 0.0), 6);
        float thick = smoothstep(1.02 - cover, 1.28 - cover, body) * smoothstep(0.0, 0.10, d.y), lit = saturate(0.55 + (body - toward) * 3.6);
        float3 puff = mix(shade, light, lit * (0.42 + 0.58 * pow(near, 2.0))) + light * pow(near, 14.0) * 0.5 * (1.0 - thick * 0.6);
        c = mix(c, puff, thick * 0.92);
        c = mix(c, low + light * pow(near, 6.0) * 0.25, exp(-d.y * 16.0) * 0.75);
        return c * mix(1.0, 0.72, mirror);
    }
    float3 sky(uint style, float3 d, float px) {
        float3 c;
        switch (style) {
            case 0: c = deep(d, px) * 1.25; break;
            case 1: c = milky(d, px) * 1.25; break;
            case 2: c = spiral(d, px) * 1.2; break;
            case 3: c = nebula(d, px, float3(0.16, 0.05, 0.42), float3(0.72, 0.16, 0.78), float3(1.0, 0.72, 0.95), 0.0) * 1.2; break;
            case 4: c = nebula(d, px, float3(0.02, 0.10, 0.30), float3(0.04, 0.52, 0.66), float3(0.72, 1.0, 0.92), 47.0) * 1.2; break;
            case 5: c = nebula(d, px, float3(0.26, 0.04, 0.05), float3(0.95, 0.30, 0.08), float3(1.0, 0.86, 0.52), 83.0) * 1.2; break;
            case 6: c = hole(d, px) * 1.1; break;
            case 7: c = ringed(d, px) * 1.15; break;
            case 8: c = aurora(d, px) * 1.3; break;
            case 9: c = dusk(d, px, float3(0.035, 0.055, 0.20), float3(0.42, 0.17, 0.30), float3(1.0, 0.36, 0.10), float3(1.0, 0.62, 0.28), float3(0.17, 0.09, 0.20), 0.6, 0.56); break;
            case 10: c = dusk(d, px, float3(0.16, 0.34, 0.80), float3(0.66, 0.46, 0.86), float3(1.0, 0.56, 0.66), float3(1.0, 0.80, 0.84), float3(0.56, 0.36, 0.70), 0.0, 0.62); break;
            default: c = dusk(d, px, float3(0.06, 0.24, 0.74), float3(0.20, 0.48, 0.92), float3(0.60, 0.80, 0.98), float3(1.0, 0.98, 0.94), float3(0.62, 0.70, 0.82), 0.0, 0.50); break;
        }
        c = max(c, 0.0); c = style < 9 ? 1.0 - exp(-c * 1.5) : c / (1.0 + max(0.0, max(c.r, max(c.g, c.b)) - 0.92)); // Bright spots stay soft.
        c = pow(saturate(c), 1.0 / 2.2);
        if (style < 9) { c = saturate(mix(float3(dot(c, float3(0.30, 0.59, 0.11))), c, 1.22)); c = mix(c, c * c * (3.0 - 2.0 * c), 0.62); } // Deep blacks and rich color for space.
        return c;
    }
    // How Roblox's six pictures join up, measured on its own sky.
    float3 toward(uint face, float2 p) {
        switch (face) {
            case 0: return float3(p.x, -p.y, -1);
            case 1: return float3(1, -p.y, p.x);
            case 2: return float3(-p.x, -p.y, 1);
            case 3: return float3(-1, -p.y, -p.x);
            case 4: return float3(-p.y, 1, -p.x);
            default: return float3(p.y, -1, -p.x);
        }
    }
    uint pack(float3 c) { uint3 v = uint3(round(saturate(c) * float3(31, 63, 31))); return v.r << 11 | v.g << 5 | v.b; }
    float3 unpack(uint c) { return float3(c >> 11 & 31, c >> 5 & 63, c & 31) / float3(31, 63, 31); }

    // Sixteen pixels as one DXT1 block: two colors along the line the pixels spread out on, and which mix of them each pixel gets.
    uint2 squeeze(thread float3 *c) {
        float3 mean = 0, low = 1, high = 0;
        for (int i = 0; i < 16; i++) { mean += c[i] / 16.0; low = min(low, c[i]); high = max(high, c[i]); }
        float3 axis = high - low;
        for (int k = 0; k < 4; k++) { float3 next = 0; for (int i = 0; i < 16; i++) next += dot(c[i] - mean, axis) * (c[i] - mean); float n = length(next); if (n < 1e-7) break; axis = next / n; }
        axis = length(axis) > 1e-6 ? normalize(axis) : float3(0.577);
        float from = 1e9, to = -1e9;
        for (int i = 0; i < 16; i++) { float t = dot(c[i] - mean, axis); from = min(from, t); to = max(to, t); }
        uint a = pack(mean + axis * to), b = pack(mean + axis * from);
        if (a < b) { uint s = a; a = b; b = s; }
        uint bits = 0;
        if (a != b) {
            float3 x = unpack(a), y = unpack(b), colors[4] = { x, y, mix(x, y, 1.0 / 3.0), mix(x, y, 2.0 / 3.0) };
            for (uint i = 0; i < 16; i++) {
                uint best = 0; float least = 1e9;
                for (uint k = 0; k < 4; k++) { float e = length_squared(c[i] - colors[k]); if (e < least) { least = e; best = k; } }
                bits |= best << (i * 2);
            }
        }
        return uint2(a | b << 16, bits);
    }
    kernel void pictureBlocks(device uint2 *out [[buffer(0)]], constant Uniforms &u [[buffer(1)]], constant uint &top [[buffer(2)]], const device uchar4 *image [[buffer(3)]], uint2 at [[thread_position_in_grid]]) {
        at.y += top;
        float3 c[16];
        for (uint i = 0; i < 16; i++) { uint2 p = min(at * 4 + uint2(i & 3, i >> 2), u.size - 1); c[i] = float3(image[p.y * u.size + p.x].rgb) / 255.0; }
        out[at.y * max(1u, u.size / 4) + at.x] = squeeze(c);
    }
    kernel void skyBlocks(device uint2 *out [[buffer(0)]], constant Uniforms &u [[buffer(1)]], constant uint &top [[buffer(2)]], uint2 at [[thread_position_in_grid]]) {
        at.y += top;
        float3 c[16];
        for (uint i = 0; i < 16; i++) {
            uint2 pixel = min(at * 4 + uint2(i & 3, i >> 2), u.size - 1);
            float2 p = (float2(pixel) + 0.5) / float(u.size) * 2.0 - 1.0;
            c[i] = sky(u.style, normalize(toward(u.face, p)), 2.0 / float(u.size));
            c[i] = saturate(c[i] + (hash3(float3(float2(pixel), float(u.face) + 0.5)) - 0.5) / float3(40, 80, 40)); // A little grain hides color steps.
        }
        out[at.y * max(1u, u.size / 4) + at.x] = squeeze(c);
    }
    kernel void skyView(device uchar4 *out [[buffer(0)]], constant Uniforms &u [[buffer(1)]], constant uint &top [[buffer(2)]], uint2 at [[thread_position_in_grid]]) {
        at.y += top;
        float2 p = (float2(at) + 0.5 - float2(u.size, u.height) * 0.5) / (float(u.size) * 0.5) * 0.95;
        float3 d = normalize(float3(p.x, -p.y * 0.94 + 0.34, -0.94 - p.y * 0.34)); // Looking up a bit, like a player would.
        out[at.y * u.size + at.x] = uchar4(uchar3(round(sky(u.style, d, 1.9 / float(u.size)) * 255.0)), 255);
    }
    """
}
