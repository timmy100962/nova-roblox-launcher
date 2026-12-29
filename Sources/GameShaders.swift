import AppKit
import Metal
import QuartzCore
import ScreenCaptureKit

/// Draws a picture of the Roblox window through a shader. Used live over the game and for the previews.
final class GameShaderGPU: @unchecked Sendable {
    static let shared = GameShaderGPU()
    let device: MTLDevice
    let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private struct Uniforms { var pixel: SIMD2<Float>, mode: Float, strength: Float }
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Vertex { float4 position [[position]]; float2 uv; };
    struct Uniforms { float2 pixel; float mode; float strength; };
    constexpr sampler smooth(filter::linear, address::clamp_to_edge);
    vertex Vertex gameVertex(uint id [[vertex_id]]) {
        float2 p = float2((id << 1) & 2, id & 2);
        Vertex v; v.position = float4(p * 2.0 - 1.0, 0, 1); v.uv = float2(p.x, 1.0 - p.y); return v;
    }
    float luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }
    float2 spiral(int i, float count, float radius) {
        float a = float(i) * 2.399963;
        return float2(cos(a), sin(a)) * sqrt((float(i) + 0.5) / count) * radius;
    }
    float vignette(float2 uv, float amount) { return 1.0 - amount * smoothstep(0.35, 0.85, length(uv - 0.5)); }
    float3 glow(texture2d<float> game, float2 uv, float2 px, float radius) {
        float3 sum = 0;
        for (int i = 0; i < 16; i++) {
            float3 c = game.sample(smooth, uv + spiral(i, 16, radius) * px).rgb;
            sum += c * smoothstep(0.55, 1.0, luma(c));
        }
        return sum / 16.0;
    }
    fragment float4 gameFragment(Vertex v [[stage_in]], texture2d<float> game [[texture(0)]], constant Uniforms &u [[buffer(0)]]) {
        float4 source = game.sample(smooth, v.uv);
        float3 c = source.rgb, o = c;
        float2 uv = v.uv, px = u.pixel;
        int mode = int(u.mode);
        if (mode == 1) {            // Deep Shadows
            float here = luma(c), crease = 0, cast = 0;
            for (int i = 0; i < 20; i++)
                crease += smoothstep(0.03, 0.35, luma(game.sample(smooth, uv + spiral(i, 20, 26) * px).rgb) - here);
            for (int i = 1; i <= 14; i++) {
                float edge = abs(luma(game.sample(smooth, uv - float2(0.62, 0.78) * float(i) * 2.2 * px).rgb) - here);
                cast = max(cast, smoothstep(0.10, 0.28, edge) * (1.0 - float(i) / 15.0));
            }
            o = c * (1.0 - 0.6 * crease / 20.0) * (1.0 - 0.42 * cast);
            o = mix(o, o * o * (3.0 - 2.0 * o), 0.55) * vignette(uv, 0.38);
        } else if (mode == 2) {     // Everything Glass
            float2 slope = 0, edge = 0;
            for (int i = 0; i < 2; i++) {
                float2 r = px * (i == 0 ? 7.0 : 1.2);
                slope += edge = float2(luma(game.sample(smooth, uv + float2(r.x, 0)).rgb) - luma(game.sample(smooth, uv - float2(r.x, 0)).rgb),
                                luma(game.sample(smooth, uv + float2(0, r.y)).rgb) - luma(game.sample(smooth, uv - float2(0, r.y)).rgb));
            }
            if (length(slope) > 0.6) slope *= 0.6 / length(slope);
            float2 bend = slope * 26.0 * px;
            float3 seen = float3(game.sample(smooth, uv + bend).r, game.sample(smooth, uv + bend * 1.25).g, game.sample(smooth, uv + bend * 1.5).b);
            float3 mirrored = game.sample(smooth, float2(uv.x, 1.0 - uv.y) + bend * 3.0).rgb;
            float rim = smoothstep(0.03, 0.35, length(edge));
            float shine = pow(max(0.0, dot(normalize(float3(-slope * 5.0, 1.0)), normalize(float3(-0.5, -0.7, 0.6)))), 12.0);
            float streak = smoothstep(0.86, 1.0, sin((uv.x + uv.y * 0.55) * 15.0)) * 0.07;
            o = mix(seen, float3(0.74, 0.91, 1.0) * (0.28 + 0.8 * luma(seen)), 0.34);
            o = mix(o, mirrored, 0.10) + float3(0.78, 0.94, 1.0) * (rim * 0.34 + shine * 0.3 + streak);
        } else if (mode == 3) {     // Cinematic
            o = mix(c * float3(0.86, 1.02, 1.12), c * float3(1.14, 1.02, 0.86), smoothstep(0.15, 0.75, luma(c)));
            o = mix(o, o * o * (3.0 - 2.0 * o), 0.6) * vignette(uv, 0.42);
        } else if (mode == 4) {     // Golden Hour
            o = c * float3(1.16, 1.0, 0.76) + glow(game, uv, px, 30) * float3(1.0, 0.72, 0.36) * 0.7;
            o *= vignette(uv, 0.2);
        } else if (mode == 5) {     // Moonlight
            o = mix(float3(luma(c)), c, 0.45) * float3(0.50, 0.66, 1.0) + glow(game, uv, px, 24) * float3(0.35, 0.5, 0.9) * 0.6;
            o *= vignette(uv, 0.45);
        } else if (mode == 6) {     // Vivid
            float3 soft = 0;
            for (int i = 0; i < 8; i++) soft += game.sample(smooth, uv + spiral(i, 8, 2.5) * px).rgb;
            o = c + (c - soft / 8.0) * 0.9;
            o = mix(float3(luma(o)), o, 1.42);
        }
        // Never brighter than the window's own transparency, so its rounded corners stay clear.
        return float4(clamp(mix(c, o, u.strength), 0.0, source.a), source.a);
    }
    """
    private init?() {
        let d = MTLRenderPipelineDescriptor()
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.source, options: nil) else { return nil }
        d.vertexFunction = library.makeFunction(name: "gameVertex"); d.fragmentFunction = library.makeFunction(name: "gameFragment")
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: d) else { return nil }
        self.device = device; self.queue = queue; self.pipeline = pipeline
    }
    func encode(_ game: MTLTexture, to target: MTLTexture, look: GameShaderPreferences, scale: CGFloat, in commands: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare; pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        // Effect sizes are in points, so they look the same on Retina and normal screens.
        var u = Uniforms(pixel: SIMD2(Float(scale) / Float(game.width), Float(scale) / Float(game.height)),
                         mode: look.shader.index, strength: Float(min(1, max(0, look.strength))))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(game, index: 0)
        encoder.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }
    /// One still picture, for the previews.
    func image(_ image: CGImage, look: GameShaderPreferences) -> CGImage? {
        let w = image.width, h = image.height, row = w * 4, area = MTLRegionMake2D(0, 0, w, h)
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]; desc.storageMode = .shared
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: row,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info), let pixels = ctx.data,
              let input = device.makeTexture(descriptor: desc), let output = device.makeTexture(descriptor: desc),
              let commands = queue.makeCommandBuffer() else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        input.replace(region: area, mipmapLevel: 0, withBytes: pixels, bytesPerRow: row)
        encode(input, to: output, look: look, scale: 1, in: commands)
        commands.commit(); commands.waitUntilCompleted()
        guard commands.status == .completed else { return nil }
        output.getBytes(pixels, bytesPerRow: row, from: area, mipmapLevel: 0)
        return ctx.makeImage()
    }
}

/// Receives pictures of the Roblox window from macOS and draws them, filtered, into `layer`.
final class GameShaderStream: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let layer = CAMetalLayer()
    let work = DispatchQueue(label: "nova.game-shader", qos: .userInteractive)
    private let gpu: GameShaderGPU
    private let scale: CGFloat
    private var cache: CVMetalTextureCache?
    private var look: GameShaderPreferences
    private let stopped: @Sendable (Error) -> Void
    init(gpu: GameShaderGPU, look: GameShaderPreferences, scale: CGFloat, stopped: @escaping @Sendable (Error) -> Void) {
        self.gpu = gpu; self.look = look; self.scale = scale; self.stopped = stopped
        super.init()
        CVMetalTextureCacheCreate(nil, nil, gpu.device, nil, &cache)
        layer.device = gpu.device; layer.pixelFormat = .bgra8Unorm
        // Not opaque, or macOS treats Roblox as covered and it can stop drawing.
        layer.isOpaque = false
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB); layer.contentsScale = scale
    }
    func use(_ look: GameShaderPreferences) { work.async { self.look = look } }
    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        // Frames without a picture only say that nothing changed.
        guard type == .screen, sample.isValid, let buffer = sample.imageBuffer, let cache else { return }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        var wrapped: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, buffer, nil, .bgra8Unorm, w, h, 0, &wrapped)
        layer.drawableSize = CGSize(width: w, height: h)
        guard let wrapped, let game = CVMetalTextureGetTexture(wrapped),
              let drawable = layer.nextDrawable(), let commands = gpu.queue.makeCommandBuffer() else { return }
        gpu.encode(game, to: drawable.texture, look: look, scale: scale, in: commands)
        commands.addCompletedHandler { _ in _ = wrapped } // Keeps the picture alive until the GPU is done with it.
        commands.present(drawable); commands.commit()
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) { stopped(error) }
}

struct RobloxWindow {
    let id: CGWindowID, bounds: CGRect
    /// The largest window these apps have on screen, in AppKit coordinates.
    static func largest(of pids: Set<pid_t>) -> RobloxWindow? {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let primary = NSScreen.screens.first else { return nil }
        return windows.compactMap { w -> RobloxWindow? in
            guard let pid = w[kCGWindowOwnerPID as String] as? NSNumber, pids.contains(pid.int32Value),
                  (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0, let id = w[kCGWindowNumber as String] as? NSNumber,
                  let dict = w[kCGWindowBounds as String] as? [String: Any],
                  let r = CGRect(dictionaryRepresentation: dict as CFDictionary), r.width >= 400, r.height >= 300 else { return nil }
            return RobloxWindow(id: id.uint32Value, bounds: CGRect(x: r.minX, y: primary.frame.maxY - r.maxY, width: r.width, height: r.height))
        }.max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }
}

/// A small blocky landscape that the previews are drawn on.
enum GameShaderScene {
    static func image(width w: Int = 480, height h: Int = 270) -> CGImage? {
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        func color(_ hex: UInt32) -> CGColor {
            CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        func fill(_ hex: UInt32, _ points: [CGPoint]) { c.setFillColor(color(hex)); c.addLines(between: points); c.fillPath() }
        func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ front: UInt32, _ side: UInt32, _ top: UInt32) {
            let d = width * 0.28, r = x + width, t = y + height
            c.setFillColor(color(front)); c.fill(CGRect(x: x, y: y, width: width, height: height))
            fill(side, [CGPoint(x: r, y: y), CGPoint(x: r + d, y: y + d * 0.6), CGPoint(x: r + d, y: t + d * 0.6), CGPoint(x: r, y: t)])
            fill(top, [CGPoint(x: x, y: t), CGPoint(x: x + d, y: t + d * 0.6), CGPoint(x: r + d, y: t + d * 0.6), CGPoint(x: r, y: t)])
        }
        c.scaleBy(x: CGFloat(w) / 480, y: CGFloat(h) / 270)
        c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [color(0xBFE6FF), color(0x4D9BE8)] as CFArray, locations: nil)!,
                             start: CGPoint(x: 0, y: 95), end: CGPoint(x: 0, y: 270), options: [.drawsBeforeStartLocation])
        c.setFillColor(color(0xFFF6D2)); c.fillEllipse(in: CGRect(x: 385, y: 205, width: 38, height: 38))
        c.setFillColor(color(0x5FB85A)); c.fill(CGRect(x: 0, y: 0, width: 480, height: 98))
        c.setFillColor(color(0x55A951))
        for x in stride(from: 0.0, to: 480, by: 80) { c.fill(CGRect(x: x, y: 0, width: 40, height: 98)) }
        box(40, 78, 92, 104, 0xD9694C, 0xA94A33, 0xF08C6E)
        c.setFillColor(color(0xFCE9A8))
        for x in [54.0, 94.0] { for y in [104.0, 144.0] { c.fill(CGRect(x: x, y: y, width: 22, height: 22)) } }
        box(178, 84, 60, 64, 0x6E7FD6, 0x5160AE, 0x93A2F0); box(300, 70, 74, 40, 0xE0B84D, 0xB28F33, 0xF6D47A)
        box(410, 92, 12, 44, 0x8A5A36, 0x6C4426, 0x9F6D46)
        c.setFillColor(color(0x3F9148)); c.fillEllipse(in: CGRect(x: 382, y: 126, width: 74, height: 60))
        box(247, 14, 7, 18, 0x3E8E46, 0x2F6E36, 0x3E8E46); box(257, 14, 7, 18, 0x3E8E46, 0x2F6E36, 0x3E8E46)
        box(246, 32, 20, 24, 0x2F6FD0, 0x2456A3, 0x4C8AE6); box(248, 56, 16, 14, 0xF3CF92, 0xD0AD73, 0xFFE2B4)
        return c.makeImage()
    }
}
