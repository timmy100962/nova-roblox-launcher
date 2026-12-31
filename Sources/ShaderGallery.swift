import SwiftUI
import AppKit
import Metal

struct ShaderLook: Identifiable {
    let name: String
    let mode: ShaderMode
    let accent: String
    let secondary: String
    let background: String
    var glow: Double = 0.8
    var font: String? = nil
    var id: String { name }
    static let all: [ShaderLook] = [
        .init(name: "Violet Aurora",mode: .aurora,accent: "#9B7BFF",secondary: "#41DDE8",background: "#10121E"),
        .init(name: "Crimson Terminal",mode: .retro,accent: "#F35A56",secondary: "#FFB197",background: "#260909",font: "NovaDotMatrix"),
        .init(name: "Neon Prism",mode: .prism,accent: "#FF48C4",secondary: "#59DFFF",background: "#160D27"),
        .init(name: "Signal Grid",mode: .grid,accent: "#65F2AE",secondary: "#3CE2D8",background: "#0A1918"),
        .init(name: "Deep Nebula",mode: .nebula,accent: "#A667FF",secondary: "#33C8FF",background: "#100E24"),
        .init(name: "Liquid Pearl",mode: .liquid,accent: "#A1B7FF",secondary: "#5DEBE3",background: "#101827"),
        .init(name: "Holo Spectrum",mode: .holo,accent: "#FF77BF",secondary: "#76E7FF",background: "#171227"),
        .init(name: "Solar Horizon",mode: .sunset,accent: "#FF7049",secondary: "#FFD166",background: "#271314"),
        .init(name: "Pixel Rain",mode: .pixel,accent: "#52EFA1",secondary: "#B3FF79",background: "#081810"),
        .init(name: "Wave Field",mode: .waves,accent: "#4F8CFF",secondary: "#7CE9F5",background: "#0B1527"),
        .init(name: "Arctic Frost",mode: .frost,accent: "#B8EFFF",secondary: "#78A8FF",background: "#101A29"),
        .init(name: "Pulse Rings",mode: .tunnel,accent: "#FF9C55",secondary: "#FF58A1",background: "#211124"),
        .init(name: "Satin Violet",mode: .silk,accent: "#A78BFA",secondary: "#F5A9FF",background: "#1C1229"),
        .init(name: "Ocean Silk",mode: .silk,accent: "#30C9BE",secondary: "#537FFF",background: "#0A1925"),
        .init(name: "Honeycomb",mode: .lattice,accent: "#FFC45C",secondary: "#FF7849",background: "#21170B"),
        .init(name: "Mint Mesh",mode: .lattice,accent: "#55F2AA",secondary: "#70CCFF",background: "#081D19"),
        .init(name: "Lagoon",mode: .caustic,accent: "#32D6E5",secondary: "#6FA7FF",background: "#071A24"),
        .init(name: "Pool Light",mode: .caustic,accent: "#57E7AF",secondary: "#C8F9EF",background: "#0D2224"),
        .init(name: "Pink Vapor",mode: .vapor,accent: "#FF76BE",secondary: "#A584FF",background: "#211027"),
        .init(name: "Dusk Haze",mode: .vapor,accent: "#FFAA70",secondary: "#946AFF",background: "#22152A"),
        .init(name: "Volcanic",mode: .ember,accent: "#FF703A",secondary: "#FFCF64",background: "#24100D"),
        .init(name: "Blue Sparks",mode: .ember,accent: "#569BFF",secondary: "#85F1FF",background: "#0B162B"),
        .init(name: "Matrix Mint",mode: .terminal,accent: "#50F898",secondary: "#9AFFDD",background: "#081A13"),
        .init(name: "Amber Console",mode: .terminal,accent: "#FFC15C",secondary: "#F77744",background: "#22160B")
    ]
}

enum ShaderSnapshot {
    private static let cache = NSCache<NSString,NSImage>()
    static func image(_ look: ShaderLook) -> NSImage? {
        if let hit = cache.object(forKey: look.id as NSString) { return hit }
        guard let device = NovaGPU.device, let pipeline = NovaGPU.pipeline,
              let queue = device.makeCommandQueue() else { return nil }
        let w = 288, h = 144
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,width: w,height: h,mipmapped: false)
        desc.usage = [.renderTarget,.shaderRead]; desc.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: desc), let command = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        var u = ShaderUniforms(background: NovaGPU.color(look.background),accent: NovaGPU.color(look.accent),
                               secondary: NovaGPU.color(look.secondary),parameters: SIMD4(0,Float(look.glow),look.mode.index,0))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&u,length: MemoryLayout<ShaderUniforms>.stride,index: 0)
        encoder.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: 3)
        encoder.endEncoding(); command.commit(); command.waitUntilCompleted()
        guard command.status == .completed else { return nil }
        var pixels = [UInt8](repeating: 0,count: w*h*4)
        texture.getBytes(&pixels,bytesPerRow: w*4,from: MTLRegionMake2D(0,0,w,h),mipmapLevel: 0)
        let bitmap = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let cg = CGImage(width: w,height: h,bitsPerComponent: 8,bitsPerPixel: 32,bytesPerRow: w*4,
                               space: CGColorSpaceCreateDeviceRGB(),bitmapInfo: bitmap,provider: provider,
                               decode: nil,shouldInterpolate: true,intent: .defaultIntent) else { return nil }
        let image = NSImage(cgImage: cg,size: NSSize(width: w,height: h))
        cache.setObject(image,forKey: look.id as NSString); return image
    }
}

struct ShaderPresetGallery: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View {
        Panel {
            VStack(alignment: .leading,spacing: 14) {
                Label("Shader presets",systemImage: "sparkles").font(store.font(20,.bold))
                Text("Apply a GPU background and color palette to Nova. Crimson Terminal also uses the dot-matrix font.")
                    .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                if store.appearance.backgroundKind != .theme {
                    NovaButton(title: "Show shader background",icon: "rectangle") {
                        var a = store.appearance; a.backgroundKind = .theme; store.state.appearance = a
                        store.notify("Theme background enabled.")
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150,maximum: 250),spacing: 12)],spacing: 12) {
                    ForEach(ShaderLook.all) { look in
                        VStack(alignment: .leading,spacing: 8) {
                            ShaderLookPreview(look: look)
                            Text(look.name).font(store.font(14,.bold))
                            Text(look.mode.rawValue).font(store.font(11)).foregroundStyle(.white.opacity(0.74))
                            NovaButton(title: "Apply",icon: "checkmark") {
                                var t = store.theme
                                t.shader = look.mode; t.accent = look.accent; t.secondary = look.secondary
                                t.background = look.background; t.glow = look.glow
                                if let font = look.font { t.fontName = font }
                                store.state.theme = t; store.notify("\(look.name) applied.")
                            }
                        }.padding(10).frame(maxWidth: .infinity,alignment: .leading)
                            .background(.black.opacity(0.14),in: RoundedRectangle(cornerRadius: 14))
                    }
                }
                Text("These shaders change Nova’s window. To change how Roblox looks, use Game shaders in Roblox Mods. Roblox Studio lighting presets are available in Game HUD → Export Studio scripts.")
                    .font(store.font(11)).foregroundStyle(.white.opacity(0.74))
            }
        }
    }
}

private struct ShaderLookPreview: View {
    let look: ShaderLook
    @State private var image: NSImage?
    var body: some View {
        ZStack {
            Color(hex: look.background)
            if let image { Image(nsImage: image).resizable().scaledToFill() }
            else {
                LinearGradient(colors: [Color(hex: look.background),Color(hex: look.accent).opacity(0.6),
                                        Color(hex: look.secondary).opacity(0.5)],startPoint: .bottomLeading,endPoint: .topTrailing)
            }
        }.frame(height: 76).clipped().clipShape(RoundedRectangle(cornerRadius: 9))
            .onAppear { image = ShaderSnapshot.image(look) }
    }
}

struct GameShaderPanel: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var controller: GameShaderController
    var body: some View {
        Panel {
            VStack(alignment: .leading,spacing: 14) {
                Label("Game shaders",systemImage: "camera.filters").font(store.font(20,.bold))
                Text("Pick a look for Roblox. It works in every game, and you don't need to build a copy.")
                    .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 165,maximum: 260),spacing: 12,alignment: .top)],spacing: 12) {
                    ForEach(GameShader.allCases) { shader in
                        let on = store.gameShader.shader == shader
                        Button { store.setGameShader { $0.shader = shader } } label: {
                            VStack(alignment: .leading,spacing: 6) {
                                GameShaderPreview(shader: shader)
                                Text(shader.rawValue).font(store.font(14,.bold))
                                Text(shader.detail).font(store.font(11)).foregroundStyle(.white.opacity(0.74))
                            }.padding(10).frame(maxWidth: .infinity,alignment: .leading)
                                .background(.black.opacity(0.14),in: RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(on ? store.accent : .white.opacity(0.08),lineWidth: on ? 2 : 1))
                        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                if store.gameShader.shader != .off { GameShaderStrength() }
                if !controller.message.isEmpty { Text(controller.message).font(store.font(12,.semibold)).foregroundStyle(store.accent) }
                Text("Nova records only the Roblox window and draws the look on top, so Roblox itself isn't changed. Nothing is saved or sent. Your Mac shows a recording icon while a shader is on. Shaders stay off on the Roblox home page. In a game, a look starts once you move or look around, because Nova finds menus by watching what stays still. A big menu can still look a little different while it's open. Shaders use more battery and add a tiny delay.")
                    .fixedSize(horizontal: false,vertical: true).font(store.font(11)).foregroundStyle(.white.opacity(0.74))
            }
        }
    }
}

struct GameShaderStrength: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View {
        SettingSlider(label: "Strength",value: Binding(get: { store.gameShader.strength },set: { value in store.setGameShader { $0.strength = value } }),
                      range: 0.2...1,format: { "\(Int($0 * 100))%" })
    }
}

/// Picks what shows behind the games and friends in the Roblox app.
struct RobloxHomePanel: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var controller: GameShaderController
    private func value(_ key: WritableKeyPath<RobloxHomePreferences, String>) -> Binding<String> {
        Binding(get: { store.robloxHome[keyPath: key] },set: { new in store.setRobloxHome { $0[keyPath: key] = new } })
    }
    var body: some View {
        let home = store.robloxHome
        Panel {
            VStack(alignment: .leading,spacing: 13) {
                Label("Roblox background",systemImage: "photo.artframe").font(store.font(19,.bold))
                Text("Changes the color behind your games and friends in the Roblox app. You don't need to build a copy.")
                    .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                Picker("Background",selection: Binding(get: { home.style },set: { style in
                    if style == .image && home.image == nil { store.importHomeImage() } else { store.setRobloxHome { $0.style = style } }
                })) { ForEach(RobloxLoadingStyle.allCases) { Text($0.rawValue).tag($0) } }
                if home.style == .solid || home.style == .gradient { HexEditor(label: "Color",value: value(\.color)) }
                if home.style == .gradient { HexEditor(label: "Second color",value: value(\.second)) }
                if home.style == .image { NovaButton(title: "Choose image",icon: "photo") { store.importHomeImage() } }
                if home.style != .original {
                    if let art = try? RobloxLoadingArt.draw(home.style,color: home.color,second: home.second,picture: home.image,width: 480,height: 270) {
                        Image(decorative: art,scale: 1).resizable().scaledToFit().frame(maxHeight: 160).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    if !controller.message.isEmpty { Text(controller.message).font(store.font(12,.semibold)).foregroundStyle(store.accent) }
                    Text("Nova draws this on top of the Roblox window, so Roblox itself isn't changed. Nothing is saved or sent. Your Mac shows a recording icon while it's on. Very bright pictures are darkened so you can still read the text.")
                        .font(store.font(11)).foregroundStyle(.white.opacity(0.74))
                }
            }
        }
    }
}

struct GameShaderPreview: View {
    let shader: GameShader
    var height: CGFloat = 92
    @State private var image: CGImage?
    var body: some View {
        Color.black.opacity(0.3).frame(height: height)
            .overlay { if let image { Image(decorative: image,scale: 1).resizable().scaledToFill() } }
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .onAppear {
                if image == nil, let scene = GameShaderScene.image() {
                    image = GameShaderGPU.shared?.image(scene,look: GameShaderPreferences(shader: shader)) ?? scene
                }
            }
    }
}

struct FontGallery: View {
    @EnvironmentObject var store: LauncherStore
    @State private var query = ""
    private var fonts: [NovaPreset] {
        store.fonts.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        Panel {
            VStack(alignment: .leading,spacing: 14) {
                Label("Font gallery",systemImage: "textformat").font(store.font(20,.bold))
                Text("\(store.fonts.count) fonts. Use one in Nova, or pick it for Roblox and build the copy.")
                    .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                HStack {
                    TextField("Search fonts",text: $query).textFieldStyle(.nova)
                    NovaButton(title: "Add your own",icon: "plus") { store.importFont() }
                }
                FontTips(downloader: store.modDownloader)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190,maximum: 280),spacing: 10)],spacing: 10) {
                    ForEach(fonts) { font in
                        VStack(alignment: .leading,spacing: 8) {
                            Text("Nova 0123").font(.custom(font.font,size: 19)).lineLimit(1)
                                .frame(maxWidth: .infinity,minHeight: 44,alignment: .leading)
                                .foregroundStyle(store.accent)
                            Text(font.name).font(store.font(14,.semibold))
                            HStack(spacing: 6) {
                                NovaButton(title: "Nova") { store.state.theme.fontName = font.font; store.notify("\(font.name) applied to Nova.") }
                                NovaButton(title: "Roblox") { store.chooseBuiltIn("Fonts",font.id); store.navigate(.mods) }
                            }
                        }.padding(10).frame(maxWidth: .infinity,alignment: .leading)
                            .background(.black.opacity(0.14),in: RoundedRectangle(cornerRadius: 13))
                    }
                }
                if fonts.isEmpty { Text("No matching fonts.").font(store.font(13)).foregroundStyle(.white.opacity(0.74)) }
                Text("Nova's fonts cover basic Latin letters. \(BuiltInAssets.fonts.filter { $0.file.contains("/Open/") }.count) of them are free fonts by other people, and their licenses come with Nova. \(FontTip.all.map(\.name).joined(separator: ", ")) come from DaFont and are for personal use only. Fonts you add stay on this Mac.")
                    .font(store.font(11)).foregroundStyle(.white.opacity(0.74))
            }
        }
    }
}
