import AppKit
import Metal
import QuartzCore
import ScreenCaptureKit

/// Draws a picture of the Roblox window through a shader. Used live over the game and for the previews.
final class GameShaderGPU: @unchecked Sendable {
    static let shared = GameShaderGPU()
    let device: MTLDevice
    let queue: MTLCommandQueue
    private let look, changes, memory, sky: MTLRenderPipelineState
    private let blank: MTLTexture
    /// `page` is the home page's color, then 1 when it should be replaced. `extra` is how much of the art to show each way, then 1 when menus are watched.
    private struct Uniforms {
        var pixel: SIMD2<Float>, mode: Float, strength: Float, page = SIMD4<Float>(), extra = SIMD4<Float>(1, 1, 0, 0)
        var cards = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
    }
    /// The camera's turn as cosines and sines, the slopes at the picture's edges with the share of the squares it covers, and how small a copy of the sky to use.
    private struct Air { var turn, size, gain, bias: SIMD4<Float>, level: Float, top: Float, oldLevel: Float, known: Float }
    /// The home page's flat color, and the colors of the see-through cards on it.
    struct Page: Equatable { var color: SIMD3<Float>, cards: [SIMD3<Float>] = [] }
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Vertex { float4 position [[position]]; float2 uv; };
    struct Uniforms { float2 pixel; float mode; float strength; float4 page; float4 extra; float4 cards[4]; };
    constexpr sampler smooth(filter::linear, address::clamp_to_edge);
    constexpr sampler wide(filter::linear, mip_filter::linear, address::clamp_to_edge);
    Vertex corner(uint id) {
        float2 p = float2((id << 1) & 2, id & 2);
        Vertex v; v.position = float4(p * 2.0 - 1.0, 0, 1); v.uv = float2(p.x, 1.0 - p.y); return v;
    }
    vertex Vertex gameVertex(uint id [[vertex_id]]) { return corner(id); }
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
    float most(float3 c) { return max(c.r, max(c.g, c.b)); }
    float contrast(texture2d<float> game, float2 uv, float2 px) {
        float3 low = 1, high = 0;
        for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
            float3 c = game.sample(smooth, uv + float2(x, y) * px).rgb;
            low = min(low, c); high = max(high, c);
        }
        return most(high - low);
    }
    // Menus stay in place while the game moves behind them. The first pass finds edges and which of them changed.
    fragment float4 changeFragment(Vertex v [[stage_in]], texture2d<float> game [[texture(0)]], texture2d<float> past [[texture(1)]], constant Uniforms &u [[buffer(0)]]) {
        float edge = step(0.10, contrast(game, v.uv, u.pixel));
        float changed = step(0.03, most(abs(game.sample(smooth, v.uv).rgb - past.sample(smooth, v.uv).rgb)));
        return float4(edge * changed, edge, 0, 0);
    }
    // The second remembers, for every spot, how sure Nova is that it's a menu (now.a). A spot counts as one until it has moved with the game.
    // For the latest change it also keeps the color from before it, how many frames changed (clock.r, 1 when the whole view moved) and how recent it is (clock.g).
    struct Moving { float4 position [[position]]; float2 uv; float spread [[flat]]; };
    // How much of the screen has movement in it: nearly all of it when the player looks around, a little when someone walks by.
    vertex Moving memoryVertex(uint id [[vertex_id]], texture2d<float> changes [[texture(0)]]) {
        Vertex v = corner(id);
        float size = log2(max(1.0, float(changes.get_width()) / 12.0)), moved = 0, all = 0;
        for (int i = 0; i < 96; i++) {
            float2 tile = changes.sample(wide, (float2(i % 12, i / 12) + 0.5) / float2(12, 8), level(size)).rg;
            float edges = step(0.004, tile.g);
            all += edges; moved += edges * step(0.08, tile.r / max(tile.g, 0.0001));
        }
        return { v.position, v.uv, moved / max(all, 1.0) };
    }
    struct Memory { float4 now [[color(0)]]; float4 before [[color(1)]]; float4 clock [[color(2)]]; };
    fragment Memory memoryFragment(Moving v [[stage_in]], texture2d<float> game [[texture(0)]], texture2d<float> past [[texture(1)]],
                                   texture2d<float> earlier [[texture(2)]], texture2d<float> clocks [[texture(3)]], constant Uniforms &u [[buffer(0)]]) {
        float3 c = game.sample(smooth, v.uv).rgb;
        if (u.mode > 0.5) return { float4(c, 1), float4(c, 0), float4(0) };
        float4 old = past.sample(smooth, v.uv), before = earlier.sample(smooth, v.uv);
        float2 clock = clocks.sample(smooth, v.uv).rg;
        float edge = contrast(game, v.uv, u.pixel), sure = old.a, apart = most(abs(c - old.rgb));
        bool turning = v.spread > 0.35, turned = clock.r > 0.995 && clock.g > 0.0; // The view moves now, or did a moment ago.
        if (apart > 0.03) {
            if (turning) clock = float2(1.0, 0.06);
            else if (turned) { before.rgb = old.rgb; clock = float2(0.98, 0.4); } // The view is coming to a stop.
            else {
                if (clock.g == 0.0) { before.rgb = old.rgb; clock.r = 0.0; }
                clock = float2(min(0.98, clock.r + 0.025), 1.0);
            }
            if (turning) sure *= 0.5; // It moved with the game, so it isn't a menu.
        } else {
            clock.g = max(0.0, clock.g - 0.004);
            if (turning) {
                float beside = 0; // Flat parts of a panel belong to the edges around them.
                for (int i = 0; i < 4; i++) beside = max(beside, past.sample(smooth, v.uv + float2(i == 0 ? 3 : i == 1 ? -3 : 0, i == 2 ? 3 : i == 3 ? -3 : 0) * u.pixel).a);
                bool settled = turned ? false : clock.g < 0.9;
                sure = !settled ? sure * 0.97 : edge > 0.16 ? min(1.0, sure + 0.04) : max(sure * 0.97, beside * 0.94);
            } else if (edge > 0.4 && min(c.r, min(c.g, c.b)) > 0.75) sure = max(sure, 0.7); // White letters on a still picture.
        }
        // While the view is still, a part that changed and stopped is a popup. If its old picture came back or it keeps changing, it's the game:
        // someone walked by, or water.
        if (!turning && !turned && clock.g > 0.0 && sure <= 0.905) {
            bool same = most(abs(c - before.rgb)) < 0.06;
            if (same || clock.r > 0.6) sure = 0; else if (apart <= 0.03) sure = 0.9;
        }
        return { float4(mix(old.rgb, c, apart > 0.15 ? 1.0 : 0.35), sure), before, float4(clock, 0, 0) }; // Slow, so a slow drift adds up to a change.
    }
    float menu(texture2d<float> memory, float2 uv) {
        return max(smoothstep(0.05, 0.13, memory.sample(wide, uv, level(3.0)).a), smoothstep(0.05, 0.12, memory.sample(wide, uv, level(4.5)).a));
    }
    // Swaps the home page's flat color and keeps the text, cards and pictures on it.
    float3 repaint(texture2d<float> game, float3 c, constant Uniforms &u, float3 fresh, float2 uv) {
        float3 page = u.page.rgb;
        float2 px = u.pixel;
        float side = luma(page) > 0.5 ? -1.0 : 1.0, apart = most(abs(c - page)), top = 0, near = 0, even = 0, bright = luma(fresh);
        // Dark enough for white text, or light enough for black text in Roblox's light theme.
        fresh = side > 0.0 ? fresh * min(1.0, 0.45 / max(bright, 0.001)) : mix(fresh, float3(1), max(0.0, 0.72 - bright) / max(1.0 - bright, 0.001));
        // Most of the page is plain, so settle that quickly.
        if (apart < 0.012 && most(abs(game.sample(smooth, uv + float2(5, 0) * px).rgb - page)) < 0.012 && most(abs(game.sample(smooth, uv - float2(5, 0) * px).rgb - page)) < 0.012 &&
            most(abs(game.sample(smooth, uv + float2(0, 5) * px).rgb - page)) < 0.012) return c + fresh - page;
        float3 last = c;
        for (int i = 0; i < 16; i++) {
            float3 s = game.sample(smooth, uv + spiral(i, 16, i < 8 ? 2.0 : 7.0) * px).rgb;
            float d = most(abs(s - page));
            if (i < 8) top = max(top, d);
            // Cards have a color Nova knows or are perfectly flat. Dark pictures are neither, so they're left alone.
            float known = step(d, 0.012);
            for (int k = 0; k < 4; k++) known = max(known, u.cards[k].a * step(most(abs(s - u.cards[k].rgb)), 0.006));
            near += known;
            even += max(step(0.05, most(page) - min(page.r, min(page.g, page.b))), step(most(abs(s - page)) - min(abs(s.r - page.r), min(abs(s.g - page.g), abs(s.b - page.b))), 0.02)) *
                    step(most(abs(s - last)), 0.003) * step(d, 0.13) * step(-0.02, min(min((s.r - page.r) * side, (s.g - page.g) * side), (s.b - page.b) * side));
            last = s;
        }
        float text = 1.0 - apart / max(max(top, apart), 0.0001) * smoothstep(0.10, 0.16, max(top, apart));
        return c + (fresh - page) * text * max(smoothstep(0.1, 0.3, near / 16.0), smoothstep(0.9, 1.0, even / 16.0));
    }
    fragment float4 gameFragment(Vertex v [[stage_in]], texture2d<float> game [[texture(0)]], texture2d<float> memory [[texture(1)]],
                                 texture2d<float> art [[texture(2)]], constant Uniforms &u [[buffer(0)]]) {
        float4 source = game.sample(smooth, v.uv);
        float3 c = source.rgb, o = c;
        float2 uv = v.uv, px = u.pixel;
        if (u.page.a > 0.5) {
            o = repaint(game, c, u, art.sample(smooth, (uv - 0.5) * u.extra.xy + 0.5).rgb, uv);
            return float4(clamp(o, 0.0, source.a), source.a);
        }
        int mode = int(u.mode);
        bool watching = u.extra.z > 0.5;
        if (mode == 1) {            // Deep Shadows
            float here = luma(c), crease = 0, cast = 0;
            for (int i = 0; i < 12; i++)
                crease += smoothstep(0.03, 0.35, luma(game.sample(smooth, uv + spiral(i, 12, 26) * px).rgb) - here);
            for (int i = 1; i <= 10; i++) {
                float edge = abs(luma(game.sample(smooth, uv - float2(0.62, 0.78) * float(i) * 3.1 * px).rgb) - here);
                float shade = smoothstep(0.10, 0.28, edge) * (1.0 - float(i) / 11.0);
                if (watching && shade > cast) shade *= 1.0 - menu(memory, uv - float2(0.62, 0.78) * float(i) * 3.1 * px); // Menus cast no shadow.
                cast = max(cast, shade);
            }
            o = c * (1.0 - 0.6 * crease / 12.0) * (1.0 - 0.42 * cast);
            o = mix(o, o * o * (3.0 - 2.0 * o), 0.55) * vignette(uv, 0.38);
        } else if (mode == 2) {     // Everything Glass
            // Each spot takes its color mostly from its calmest corner, which melts detail into smooth shapes with clean edges.
            float3 near[9], calm = 0, around = 0;
            for (int i = 0; i < 9; i++) near[i] = game.sample(smooth, uv + float2(i % 3 - 1, i / 3 - 1) * 2.0 * px).rgb;
            float total = 0;
            for (int q = 0; q < 4; q++) {
                int k = q / 2 * 3 + q % 2;
                float3 a = near[k], b = near[k + 1], d = near[k + 3], e = near[k + 4], mean = (a + b + d + e) / 4.0;
                float spread = dot((a * a + b * b + d * d + e * e) / 4.0 - mean * mean, float3(1));
                float weight = 1.0 / pow(0.002 + max(0.0, spread), 2.0);
                calm += mean * weight; total += weight;
            }
            calm /= total;
            for (int i = 0; i < 8; i++) around += game.sample(smooth, uv + spiral(i, 8, 9.0) * px).rgb / 8.0;
            float2 slope = float2(luma(near[5]) - luma(near[3]), luma(near[7]) - luma(near[1]));
            float3 normal = normalize(float3(-slope * 3.5, 1.0));
            float shine = pow(max(0.0, dot(normal, normalize(float3(-0.45, -0.65, 0.62)))), 9.0);
            float rim = smoothstep(0.02, 0.22, luma(calm) - luma(around));
            o = calm + (calm - around) * 0.55;                                   // Bright outlines and deep edges.
            o = mix(o, o * o * (3.0 - 2.0 * o), 0.25);
            o = mix(float3(luma(o)), o, 1.06) * float3(1.05, 1.0, 0.95);
            o += float3(1.0, 0.96, 0.9) * (shine * 0.30 + rim * 0.12);           // Polished highlights.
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
        float amount = watching ? u.strength * (1.0 - menu(memory, uv)) : u.strength;
        // Never brighter than the window's own transparency, so its rounded corners stay clear.
        return float4(clamp(mix(c, o, amount), 0.0, source.a), source.a);
    }
    struct Air { float4 turn; float4 size; float4 gain; float4 bias; float level; float top; float oldLevel; float known; };
    // Puts another sky where the game's sky is. `near` holds the sky's own color around every spot, and `inside` which squares are all sky.
    // When the game's own sky is known, `before` has its six pictures, so every pixel is compared with exactly what it should be.
    fragment float4 skyFragment(Vertex v [[stage_in]], texture2d<float> game [[texture(0)]], texture2d<float> near [[texture(1)]], texture2d<float> inside [[texture(2)]],
                                texture2d_array<float> faces [[texture(3)]], texture2d_array<float> before [[texture(4)]], constant Air &a [[buffer(0)]]) {
        float4 source = game.sample(smooth, v.uv);
        float2 square = v.uv * a.size.zw;
        float4 around = near.sample(smooth, square);
        if (around.a < 0.01) return source;
        // The same way round as Roblox joins its six pictures.
        float x = (v.uv.x * 2.0 - 1.0) * a.size.x, y = (1.0 + a.top - v.uv.y * 2.0) * a.size.y, ahead = a.turn.z - y * a.turn.w;
        float3 d = float3(x * a.turn.x + ahead * a.turn.y, y * a.turn.z + a.turn.w, x * a.turn.y - ahead * a.turn.x), s = abs(d);
        uint face; float2 p;
        if (s.y >= s.x && s.y >= s.z) { face = d.y > 0 ? 4 : 5; p = float2(-d.z, d.y > 0 ? -d.x : d.x) / s.y; }
        else if (s.x >= s.z) { face = d.x > 0 ? 1 : 3; p = float2(d.x > 0 ? d.z : -d.z, -d.y) / s.x; }
        else { face = d.z < 0 ? 0 : 2; p = float2(d.z < 0 ? d.x : -d.x, -d.y) / s.z; }
        float3 c = source.rgb, old = around.rgb / around.a;
        if (a.known > 0.5) old = saturate(before.sample(wide, p * 0.5 + 0.5, face, level(a.oldLevel)).rgb * a.gain.rgb + a.bias.rgb);
        float apart = most(abs(c - old));
        float edge = saturate((0.17 - apart) / 0.13) * smoothstep(0.02, 0.10, around.a);
        float amount = max(edge, saturate((0.40 - apart) / 0.16) * smoothstep(0.5, 0.95, inside.sample(smooth, square).r));
        float3 fresh = faces.sample(wide, p * 0.5 + 0.5, face, level(a.level)).rgb;
        // On an edge only the old sky's share of the pixel is swapped, so leaves and hair keep their own color.
        float3 o = mix(c + (fresh - old) * amount, fresh, smoothstep(0.7, 1.0, amount));
        return float4(clamp(o, 0.0, source.a), source.a);
    }
    """
    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.source, options: nil) else { return nil }
        func pipeline(_ fragment: String, vertex: String = "gameVertex", _ formats: MTLPixelFormat...) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: vertex); d.fragmentFunction = library.makeFunction(name: fragment)
            for (index, format) in formats.enumerated() { d.colorAttachments[index].pixelFormat = format }
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        guard let look = pipeline("gameFragment", .bgra8Unorm), let sky = pipeline("skyFragment", .bgra8Unorm), let changes = pipeline("changeFragment", .rg8Unorm), let memory = pipeline("memoryFragment", vertex: "memoryVertex", .rgba16Float, .rgba16Float, .rg8Unorm),
              let blank = device.makeTexture(descriptor: .texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false)) else { return nil }
        self.device = device; self.queue = queue; self.look = look; self.changes = changes; self.memory = memory; self.sky = sky; self.blank = blank
    }
    /// Remembers which parts of a game are menus. Each stream has its own.
    final class Watch {
        fileprivate let changes: MTLTexture
        fileprivate var past, next: [MTLTexture]
        var fresh = true
        fileprivate init(changes: MTLTexture, past: [MTLTexture], next: [MTLTexture]) { self.changes = changes; self.past = past; self.next = next }
    }
    func watch(width: Int, height: Int, scale: CGFloat) -> Watch? {
        func texture(_ format: MTLPixelFormat) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: max(1, Int(CGFloat(width) / scale)), height: max(1, Int(CGFloat(height) / scale)), mipmapped: true)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
            return device.makeTexture(descriptor: d)
        }
        let formats: [MTLPixelFormat] = [.rgba16Float, .rgba16Float, .rg8Unorm], past = formats.compactMap(texture), next = formats.compactMap(texture)
        guard let changes = texture(.rg8Unorm), past.count == 3, next.count == 3 else { return nil }
        return Watch(changes: changes, past: past, next: next)
    }
    private func draw<U>(_ pipeline: MTLRenderPipelineState, _ textures: [MTLTexture], _ uniforms: U, to targets: [MTLTexture], changes: MTLTexture? = nil, in commands: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        for (index, target) in targets.enumerated() {
            pass.colorAttachments[index].texture = target
            pass.colorAttachments[index].loadAction = .dontCare; pass.colorAttachments[index].storeAction = .store
        }
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        var u = uniforms
        encoder.setRenderPipelineState(pipeline)
        for (index, texture) in textures.enumerated() { encoder.setFragmentTexture(texture, index: index) }
        if let changes { encoder.setVertexTexture(changes, index: 0) }
        encoder.setFragmentBytes(&u, length: MemoryLayout<U>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }
    private func shrink(_ texture: MTLTexture, in commands: MTLCommandBuffer) {
        guard let blit = commands.makeBlitCommandEncoder() else { return }
        blit.generateMipmaps(for: texture); blit.endEncoding()
    }
    /// In a game, pass `watch` to leave its menus alone, and `sky` to swap the sky it found. On the home page, pass the page's colors and the art to put there instead.
    func encode(_ source: MTLTexture, to target: MTLTexture, look: GameShaderPreferences, scale: CGFloat, watch: Watch? = nil,
                home: (page: Page, art: MTLTexture)? = nil, sky: SkyPainter? = nil, in commands: MTLCommandBuffer) {
        var game = source
        if let sky, let near = sky.near, let inside = sky.inside, let canvas = look.shader == .off ? target : sky.canvas(like: game) {
            let match = sky.finder.match, camera = sky.finder.camera, top = match == nil ? 0 : Float(sky.top), slope = Float(match?.slope ?? SkyCamera.slope) / (1 - top)
            let width = Float(game.width), height = Float(game.height), square = Float(SkyFinder.cell * max(1, Int(scale))), before = match?.sky.faces ?? sky.faces
            func level(_ t: MTLTexture) -> Float { max(0, log2(Float(t.width) * slope / height)) }
            let air = Air(turn: SIMD4(Float(cos(camera.yaw)), Float(sin(camera.yaw)), Float(cos(camera.pitch)), Float(sin(camera.pitch))),
                          size: SIMD4(slope * width / height, slope, width / square / Float(sky.finder.wide), height / square / Float(sky.finder.high)),
                          gain: match?.gain ?? .zero, bias: (match?.bias ?? .zero) / 255, level: level(sky.faces), top: top, oldLevel: level(before), known: match == nil ? 0 : 1)
            draw(self.sky, [game, near, inside, sky.faces, before], air, to: [canvas], in: commands)
            if look.shader == .off { return }
            game = canvas
        }
        // Effect sizes are in points, so they look the same on Retina and normal screens.
        var u = Uniforms(pixel: SIMD2(Float(scale) / Float(game.width), Float(scale) / Float(game.height)),
                         mode: look.shader.index, strength: Float(min(1, max(0, look.strength))))
        if let home {
            let window = Float(game.width) / Float(game.height), art = Float(home.art.width) / Float(home.art.height)
            u.page = SIMD4(home.page.color, 1); u.extra = SIMD4(min(1, window / art), min(1, art / window), 0, 0)
            let cards = home.page.cards.map { SIMD4($0, 1) } + Array(repeating: SIMD4<Float>(), count: 4)
            u.cards = (cards[0], cards[1], cards[2], cards[3])
            return draw(self.look, [game, blank, home.art], u, to: [target], in: commands)
        }
        guard let watch, look.shader != .off else { return draw(self.look, [game, blank, blank], u, to: [target], in: commands) }
        var step = u; step.mode = watch.fresh ? 1 : 0
        draw(changes, [game, watch.past[0]], step, to: [watch.changes], in: commands); shrink(watch.changes, in: commands)
        draw(memory, [game, watch.past[0], watch.past[1], watch.past[2]], step, to: watch.next, changes: watch.changes, in: commands); shrink(watch.next[0], in: commands)
        watch.fresh = false; swap(&watch.past, &watch.next)
        u.extra.z = 1
        draw(self.look, [game, watch.past[0], blank], u, to: [target], in: commands)
    }
    /// Finds the flat color behind most of a page, or nil when no color covers enough of it.
    static func page(_ bytes: UnsafeRawPointer, width: Int, height: Int, row: Int) -> Page? {
        var counts: [UInt32: Int] = [:], total = 0, strip: [UInt32: Int] = [:], rows = 0
        for y in stride(from: height / 96, to: height, by: max(1, height / 48)) {
            for x in stride(from: width / 160, to: width, by: max(1, width / 80)) {
                counts[bytes.loadUnaligned(fromByteOffset: y * row + x * 4, as: UInt32.self) & 0xFFFFFF, default: 0] += 1; total += 1
            }
            strip[bytes.loadUnaligned(fromByteOffset: y * row + width / 160 * 4, as: UInt32.self) & 0xFFFFFF, default: 0] += 1; rows += 1
        }
        let common = counts.sorted { $0.value > $1.value }
        guard let top = common.first, top.value * 100 >= total * 8 else { return nil }
        func color(_ key: UInt32) -> SIMD3<Float> { SIMD3(Float(key >> 16 & 255), Float(key >> 8 & 255), Float(key & 255)) / 255 }
        let page = color(top.key), light = page.sum() > 1.5, gray = page.max() - page.min() < 0.05
        // Cards are a little lighter than a dark page, or a little darker than a light one. On a gray page they are gray too.
        var cards = common.dropFirst().prefix { $0.value * 400 >= total }.map { color($0.key) }.filter {
            let step = light ? page - $0 : $0 - page
            return step.min() > -0.02 && step.max() < 0.13 && (!gray || step.max() - step.min() < 0.02)
        }
        // The strip with Roblox's own buttons, down the left side, can be darker than the page.
        if let side = strip.max(by: { $0.value < $1.value }), side.value * 2 > rows, side.key != top.key, abs(color(side.key) - page).max() < 0.13 {
            cards.removeAll { $0 == color(side.key) }; cards.insert(color(side.key), at: 0)
        }
        return Page(color: page, cards: Array(cards.prefix(4)))
    }
    func texture(_ image: CGImage) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: image.width, height: image.height, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]; desc.storageMode = .shared
        guard let ctx = Self.canvas(image.width, image.height), let pixels = ctx.data, let texture = device.makeTexture(descriptor: desc) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        texture.replace(region: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0, withBytes: pixels, bytesPerRow: ctx.bytesPerRow)
        return texture
    }
    private static func canvas(_ width: Int, _ height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }
    /// One still picture, for the previews.
    func image(_ image: CGImage, look: GameShaderPreferences, watch: Watch? = nil, home: CGImage? = nil, sky: SkyPainter? = nil) -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = Self.canvas(w, h), let pixels = ctx.data, let input = texture(image), let output = texture(image), let commands = queue.makeCommandBuffer() else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var swap: (page: Page, art: MTLTexture)?
        if let home, let page = Self.page(pixels, width: w, height: h, row: w * 4), let art = texture(home) { swap = (page, art) }
        let found = sky?.look(pixels, width: w, height: h, row: w * 4, scale: 1, device: device) == true
        encode(input, to: output, look: look, scale: 1, watch: watch, home: swap, sky: found ? sky : nil, in: commands)
        commands.commit(); commands.waitUntilCompleted()
        guard commands.status == .completed else { return nil }
        output.getBytes(pixels, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return ctx.makeImage()
    }
}

/// Reads from Roblox's own log whether a game ("UGCGame") or the home page ("LuaApp") is showing.
struct RobloxStage {
    let folder: URL
    private var file: URL?, offset: UInt64 = 0, rest = "", stage: String?
    init(folder: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Roblox", isDirectory: true)) { self.folder = folder; look() }
    static func latest(in text: String) -> String? {
        guard let start = text.range(of: "setStage: (stage:", options: .backwards), let end = text[start.upperBound...].firstIndex(of: ")") else { return nil }
        return String(text[start.upperBound..<end])
    }
    /// Finds the log Roblox is writing now. shortcut: the newest one, so with two Robloxes open it follows the last one that wrote.
    mutating func look() {
        let logs = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func date(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        let newest = logs.filter { $0.lastPathComponent.contains("_Player_") && !$0.lastPathComponent.contains("CrashHandler") }.max { date($0) < date($1) }
        if newest?.lastPathComponent != file?.lastPathComponent { file = newest; offset = 0; rest = ""; stage = nil }
    }
    mutating func read() -> String? {
        if file == nil { look() }
        guard let file, let handle = try? FileHandle(forReadingFrom: file) else { return stage }
        defer { try? handle.close() }
        try? handle.seek(toOffset: offset)
        guard let new = try? handle.readToEnd(), !new.isEmpty else { return stage }
        offset += UInt64(new.count)
        let text = rest + String(decoding: new, as: UTF8.self)
        stage = Self.latest(in: text) ?? stage
        rest = String(text.suffix(60)) // A line can arrive in two parts.
        return stage
    }
}

/// Receives pictures of the Roblox window from macOS and draws them, filtered, into `layer`.
final class GameShaderStream: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let layer = CAMetalLayer()
    let work = DispatchQueue(label: "nova.game-shader", qos: .userInteractive)
    private let gpu: GameShaderGPU
    private let scale: CGFloat, bar: CGFloat
    private var cache: CVMetalTextureCache?
    private var look: GameShaderPreferences, art: MTLTexture?, page: GameShaderGPU.Page?
    private var watch: GameShaderGPU.Watch?, sky: SkyPainter?
    private let lock = NSLock(); private var drawn = false
    /// Whether the game's sky was found.
    var skyFound: Bool { lock.withLock { drawn } }
    private let stopped: @Sendable (Error) -> Void
    init(gpu: GameShaderGPU, look: GameShaderPreferences, art: MTLTexture?, sky: MTLTexture?, scale: CGFloat, bar: CGFloat, stopped: @escaping @Sendable (Error) -> Void) {
        self.gpu = gpu; self.look = look; self.art = art; self.scale = scale; self.bar = bar; self.stopped = stopped
        self.sky = sky.map { SkyPainter(faces: $0, skies: .shared) }
        super.init()
        CVMetalTextureCacheCreate(nil, nil, gpu.device, nil, &cache)
        layer.device = gpu.device; layer.pixelFormat = .bgra8Unorm
        // Not opaque, or macOS treats Roblox as covered and it can stop drawing.
        layer.isOpaque = false
        layer.contentsScale = scale // No color space here either, so what isn't changed looks exactly like Roblox.
    }
    /// `art` replaces the home page's background. In a game it is nil, and the look and the sky's six sides are used.
    func use(_ look: GameShaderPreferences, art: MTLTexture?, sky: MTLTexture?) {
        work.async {
            if (art == nil) != (self.art == nil) { self.watch?.fresh = true; self.page = nil; self.sky?.forget() }
            if sky !== self.sky?.faces { self.sky = sky.map { SkyPainter(faces: $0, skies: .shared) } }
            self.look = look; self.art = art
        }
    }
    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        // Frames without a picture only say that nothing changed.
        guard type == .screen, sample.isValid, let buffer = sample.imageBuffer, let cache else { return }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        var wrapped: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, buffer, nil, .bgra8Unorm, w, h, 0, &wrapped)
        layer.drawableSize = CGSize(width: w, height: h)
        guard let wrapped, let game = CVMetalTextureGetTexture(wrapped),
              let drawable = layer.nextDrawable(), let commands = gpu.queue.makeCommandBuffer() else { return }
        if let art {
            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            if let bytes = CVPixelBufferGetBaseAddress(buffer) { page = GameShaderGPU.page(bytes, width: w, height: h, row: CVPixelBufferGetBytesPerRow(buffer)) ?? page }
            CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
            gpu.encode(game, to: drawable.texture, look: .init(), scale: scale, home: page.map { ($0, art) }, in: commands)
        } else {
            if watch == nil { watch = gpu.watch(width: w, height: h, scale: scale) }
            var found = false
            if let sky {
                sky.top = Double(bar * scale) / Double(h)
                CVPixelBufferLockBaseAddress(buffer, .readOnly)
                if let bytes = CVPixelBufferGetBaseAddress(buffer) { found = sky.look(bytes, width: w, height: h, row: CVPixelBufferGetBytesPerRow(buffer), scale: scale, device: gpu.device) }
                CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
                lock.withLock { drawn = found || sky.finder.matched }
            }
            gpu.encode(game, to: drawable.texture, look: look, scale: scale, watch: watch, sky: found ? sky : nil, in: commands)
        }
        commands.addCompletedHandler { _ in _ = wrapped } // Keeps the picture alive until the GPU is done with it.
        commands.present(drawable); commands.commit()
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) { stopped(error) }
}

struct RobloxWindow {
    let id: CGWindowID, bounds: CGRect
    /// How tall Roblox's title bar is. It has none when it fills the screen.
    static func bar(_ window: CGRect, screens: [CGRect]) -> CGFloat { screens.contains { abs($0.width - window.width) < 1 && window.height > $0.height - 28 } ? 0 : 28 }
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
