import AppKit
import SwiftUI
import MetalKit

struct ShaderUniforms {
    var background: SIMD4<Float>
    var accent: SIMD4<Float>
    var secondary: SIMD4<Float>
    var parameters: SIMD4<Float>
}

enum NovaGPU {
    static let device = MTLCreateSystemDefaultDevice()
    static let pipeline: MTLRenderPipelineState? = {
        guard let device else { return nil }
        let source = """
        #include <metal_stdlib>
        using namespace metal;
        struct Vertex { float4 position [[position]]; float2 uv; };
        struct Uniforms { float4 bg; float4 accent; float4 secondary; float4 params; };
        vertex Vertex novaVertex(uint id [[vertex_id]]) {
            float2 p = float2((id << 1) & 2, id & 2);
            Vertex v;
            v.position = float4(p * 2.0 - 1.0, 0, 1);
            v.uv = float2(p.x, 1.0 - p.y);
            return v;
        }
        float hash21(float2 p) {
            p = fract(p * float2(123.34, 456.21));
            p += dot(p, p + 45.32);
            return fract(p.x * p.y);
        }
        float noise21(float2 p) {
            float2 i = floor(p), f = fract(p);
            f = f*f*(3.0-2.0*f);
            return mix(mix(hash21(i),hash21(i+float2(1,0)),f.x),
                       mix(hash21(i+float2(0,1)),hash21(i+float2(1,1)),f.x),f.y);
        }
        fragment float4 novaFragment(Vertex v [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
            float2 p = v.uv;
            float t = u.params.x;
            float strength = u.params.y;
            int mode = int(u.params.z);
            float wave = sin(p.x * 5.0 + p.y * 3.0 + t * 0.32);
            float halo = exp(-5.0 * length(p - float2(0.82 + 0.07 * sin(t*0.13), 0.06)));
            float3 col = u.bg.rgb;
            if (mode == 1) {
                float ribbon = exp(-11.0 * abs(p.y - 0.12 - 0.12 * wave));
                col += u.accent.rgb * halo * strength * 0.22;
                col += u.secondary.rgb * ribbon * strength * 0.035;
            } else if (mode == 2) {
                float scan = 0.5 + 0.5 * cos(p.y * 950.0);
                col += u.accent.rgb * halo * strength * 0.19;
                col *= 0.88 + 0.12 * scan;
            } else if (mode == 3) {
                float bands = 0.5 + 0.5 * sin((p.x - p.y * 0.65) * 19.0 + t * 0.25);
                col += mix(u.accent.rgb, u.secondary.rgb, bands) * halo * strength * 0.28;
            } else if (mode == 4) {
                float2 grid = abs(fract(p * float2(38.0, 26.0)) - 0.5);
                float line = smoothstep(0.465, 0.495, max(grid.x, grid.y));
                col += u.secondary.rgb * line * (0.015 + halo * strength * 0.07);
                col += u.accent.rgb * halo * strength * 0.12;
            }
            else if (mode == 5) {
                float2 q = p*float2(3.8,3.0) + float2(t*0.025,0);
                float n = noise21(q)*0.56 + noise21(q*2.1)*0.29 + noise21(q*4.2)*0.15;
                col += mix(u.accent.rgb,u.secondary.rgb,n) * smoothstep(0.30,0.88,n) * strength * 0.48;
                float stars = step(0.994,hash21(floor(p*float2(310,190))));
                col += stars * strength * 0.55;
            } else if (mode == 6) {
                float a = sin(p.y*12.0 + sin(p.x*7.0+t*0.32)*2.0 + t*0.25);
                float shine = pow(0.5+0.5*a, 7.0);
                float broad = 0.5+0.5*sin(p.x*5.0-p.y*4.0+t*0.18);
                col += mix(u.accent.rgb,u.secondary.rgb,broad) * (shine*0.33+broad*0.05) * strength;
            } else if (mode == 7) {
                float band = 0.5+0.5*sin((p.x+p.y*0.8)*32.0+t*0.35);
                float scan = 0.75+0.25*cos(p.y*600.0);
                col += mix(u.accent.rgb,u.secondary.rgb,band)*band*scan*strength*0.30;
            } else if (mode == 8) {
                float horizon = exp(-abs(p.y-0.58)*7.0);
                float sun = 1.0-smoothstep(0.17,0.18,length((p-float2(0.74,0.42))*float2(1.6,1.0)));
                col += mix(u.accent.rgb,u.secondary.rgb,clamp(1.0-p.y,0.0,1.0)) *
                       (horizon*0.27+sun*0.20)*strength;
            } else if (mode == 9) {
                float2 cell = floor(p*float2(80,48));
                float n = hash21(cell+floor(t*0.15));
                float edge = smoothstep(0.1,0.9,1.0-length(p-float2(0.76,0.25)));
                col += mix(u.accent.rgb,u.secondary.rgb,n)*step(0.73,n)*edge*strength*0.29;
            } else if (mode == 10) {
                float a = sin(length(p-float2(0.7,0.3))*49.0-t*0.6);
                float b = sin(length(p-float2(0.25,0.8))*38.0+t*0.4);
                float v = pow(0.5+0.25*a+0.25*b,4.0);
                col += mix(u.accent.rgb,u.secondary.rgb,0.5+0.5*a)*v*strength*0.32;
            } else if (mode == 11) {
                float n = noise21(p*18.0+float2(t*0.03,0));
                float ridge = 1.0-smoothstep(0.0,0.09,abs(n-0.5));
                col += mix(u.secondary.rgb,u.accent.rgb,n)*(ridge*0.14+n*0.10)*strength;
            } else if (mode == 12) {
                float d = length((p-float2(0.76,0.27))*float2(1.45,1.0));
                float ring = pow(0.5+0.5*cos(d*65.0-t*1.1),12.0)*exp(-d*2.2);
                col += mix(u.accent.rgb,u.secondary.rgb,d)*ring*strength*0.55;
            } else if (mode == 13) {
                float fold = sin(p.y*18.0 + 3.0*sin(p.x*5.0+t*0.2));
                float shine = pow(0.5+0.5*fold, 5.0);
                col += mix(u.accent.rgb,u.secondary.rgb,p.x)*shine*strength*0.34;
            } else if (mode == 14) {
                float2 q = p*float2(18.0,12.0);
                float2 size = float2(1.0,1.73205);
                float2 a = fmod(q,size)-size*0.5;
                float2 b = fmod(q+size*0.5,size)-size*0.5;
                float2 h = abs(length(a)<length(b) ? a : b);
                float d = max(dot(h,float2(0.866025,0.5)),h.y);
                float edge = smoothstep(0.42,0.48,d);
                col += mix(u.accent.rgb,u.secondary.rgb,0.5+0.5*sin(p.x*6.0+t*0.2))*edge*strength*0.22;
            } else if (mode == 15) {
                float a = sin(p.x*29.0+sin(p.y*19.0+t*0.4)*2.0);
                float b = sin(p.y*27.0+sin(p.x*23.0-t*0.3)*2.0);
                float light = pow(clamp(1.0-abs(a+b)*0.5,0.0,1.0),6.0);
                col += mix(u.accent.rgb,u.secondary.rgb,p.y)*light*strength*0.4;
            } else if (mode == 16) {
                float n = noise21(p*float2(2.0,8.0)+float2(t*0.04,0));
                float bands = 0.5+0.5*sin(p.y*28.0+n*5.0);
                col += mix(u.accent.rgb,u.secondary.rgb,n)*bands*strength*0.23;
            } else if (mode == 17) {
                float2 q = p*float2(110.0,65.0);
                q.y += t*0.6;
                float spark = step(0.973,hash21(floor(q))) * (1.0-fract(q.y));
                col += mix(u.accent.rgb,u.secondary.rgb,hash21(floor(q)))*spark*strength*0.75;
                col += u.accent.rgb*halo*strength*0.15;
            } else if (mode == 18) {
                float2 q = p*float2(65.0,40.0);
                float speed = 0.5+hash21(float2(floor(q.x),0))*1.3;
                q.y += t*speed;
                float trail = fract(q.y)*step(0.78,hash21(floor(q)));
                col += mix(u.accent.rgb,u.secondary.rgb,fract(q.x*0.3))*trail*strength*0.35;
            }
            return float4(clamp(col, 0.0, 1.0), 1.0);
        }
        """
        guard let library = try? device.makeLibrary(source: source, options: nil),
              let vertex = library.makeFunction(name: "novaVertex"),
              let fragment = library.makeFunction(name: "novaFragment") else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = vertex; d.fragmentFunction = fragment
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        return try? device.makeRenderPipelineState(descriptor: d)
    }()
    static func color(_ hex: String) -> SIMD4<Float> {
        let n = UInt32((HexColor.normalize(hex) ?? "#10121E").dropFirst(), radix: 16) ?? 0
        return SIMD4(Float((n >> 16) & 255)/255, Float((n >> 8) & 255)/255, Float(n & 255)/255, 1)
    }
}

struct ShaderBackground: NSViewRepresentable {
    var theme: LauncherTheme
    var reduceMotion: Bool
    func makeCoordinator() -> Renderer { Renderer() }
    func makeNSView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: NovaGPU.device)
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColorMake(0.06, 0.07, 0.12, 1)
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 24
        view.delegate = context.coordinator
        configure(view, renderer: context.coordinator)
        return view
    }
    func updateNSView(_ view: MTKView, context: Context) { configure(view, renderer: context.coordinator) }
    private func configure(_ view: MTKView, renderer: Renderer) {
        renderer.configure(theme: theme, animate: theme.animated && !theme.lowPower && !reduceMotion)
        view.isPaused = !renderer.animate
        view.enableSetNeedsDisplay = !renderer.animate
        if !renderer.animate { view.needsDisplay = true }
    }
    final class Renderer: NSObject, MTKViewDelegate {
        var animate = true
        private var uniforms = ShaderUniforms(background: .zero, accent: .zero, secondary: .zero, parameters: .zero)
        private var queue = NovaGPU.device?.makeCommandQueue()
        func configure(theme: LauncherTheme, animate: Bool) {
            self.animate = animate
            uniforms.background = NovaGPU.color(theme.background)
            uniforms.accent = NovaGPU.color(theme.accent)
            uniforms.secondary = NovaGPU.color(theme.secondary)
            uniforms.parameters.y = Float(min(1,max(0,theme.glow)))
            uniforms.parameters.z = (theme.shader ?? .aurora).index
        }
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
        func draw(in view: MTKView) {
            guard let pipeline = NovaGPU.pipeline, let queue,
                  let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
                  let command = queue.makeCommandBuffer(), let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
            uniforms.parameters.x = animate ? Float(ProcessInfo.processInfo.systemUptime.truncatingRemainder(dividingBy: 1000)) : 0
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ShaderUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            command.present(drawable); command.commit()
        }
    }
}
