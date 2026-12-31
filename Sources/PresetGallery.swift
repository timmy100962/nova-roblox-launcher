import SwiftUI
import AppKit
import CoreText

struct SetupPreset: Identifiable {
    let id: String
    let name: String
    let color: String
    let font: String
    let cursor: String
    let sound: String
    let texture: String
    let flags: FlagPreferences
}

extension BuiltInAssets {
    static let registeredFonts: Void = {
        for font in fonts {
            if let root = try? root() {
                CTFontManagerRegisterFontsForURL(root.appendingPathComponent(font.file) as CFURL, .process, nil)
            }
        }
    }()
    static let setups = [
        SetupPreset(id: "arcade", name: "Nova Arcade", color: "#9B7BFF", font: "pixel", cursor: "violetArrow", sound: "blip", texture: "Violet", flags: FlagPreferences(texture: 2, msaa: 2)),
        SetupPreset(id: "mint", name: "Mint Circuit", color: "#3FE0AE", font: "soft", cursor: "mintArrow", sound: "pop", texture: "Mint", flags: FlagPreferences(texture: 2, msaa: 4)),
        SetupPreset(id: "amber", name: "Amber Terminal", color: "#FFAE3F", font: "terminal", cursor: "amberArrow", sound: "hit", texture: "Amber", flags: FlagPreferences(texture: 1, msaa: 0))
    ]
}

extension LauncherStore {
    func chooseBuiltIn(_ kind: String, _ id: String) {
        do {
            var p = mods
            let list: [NovaPreset]
            switch kind {
            case "Fonts": list = fonts
            case "Cursors": list = BuiltInAssets.cursors
            case "Sounds": list = BuiltInAssets.sounds
            default: list = BuiltInAssets.textures
            }
            guard let item = list.first(where: { $0.id == id }) else { return }
            switch kind {
            case "Fonts":
                p.fontData = try item.added == nil ? BuiltInAssets.data(item.file) : Data(contentsOf: directory.appendingPathComponent(item.file))
                p.fontExtension = (item.file as NSString).pathExtension; p.fontLabel = item.name; p.fontEnabled = true
            case "Cursors":
                p.cursorData = try BuiltInAssets.data(item.file)
                p.cursorPresetName = item.name; p.cursorTip = nil; p.cursorEnabled = true
            case "Sounds":
                p.soundData = try BuiltInAssets.data(item.file)
                p.soundLabel = item.name; p.soundEnabled = true
                p.soundTarget = item.id == "brick" ? "oof.ogg" : "ouch.ogg"
            default:
                p.texturePreset = item.id
            }
            state.robloxMods = p
            modBuildMessage = "\(item.name) selected. Build the copy to use it."
            modBuildFailed = false
        } catch {
            modBuildMessage = "Could not load the preset: \(error.localizedDescription)"
            modBuildFailed = true
        }
    }
    func loadSetup(_ setup: SetupPreset) {
        do {
            guard let font = BuiltInAssets.fonts.first(where: { $0.id == setup.font }),
                  let cursor = BuiltInAssets.cursors.first(where: { $0.id == setup.cursor }),
                  let sound = BuiltInAssets.sounds.first(where: { $0.id == setup.sound }) else { return }
            var p = RobloxModProfile()
            p.fontData = try BuiltInAssets.data(font.file); p.fontExtension = "ttf"
            p.fontLabel = font.name; p.fontEnabled = true
            p.cursorData = try BuiltInAssets.data(cursor.file); p.cursorPresetName = cursor.name; p.cursorEnabled = true
            p.soundData = try BuiltInAssets.data(sound.file); p.soundLabel = sound.name; p.soundEnabled = true
            p.texturePreset = setup.texture
            state.robloxMods = p
            state.robloxFlags = setup.flags
            modBuildMessage = "\(setup.name) loaded. Build the copy. Graphics flags remain a draft until you apply them."
            modBuildFailed = false
        } catch {
            modBuildMessage = "Could not load the setup: \(error.localizedDescription)"
            modBuildFailed = true
        }
    }
}

struct PresetGallery: View {
    @EnvironmentObject var store: LauncherStore
    @State private var category = "Setups"
    @State private var pending: SetupPreset?
    @State private var previewSound: NSSound?
    private let categories = ["Setups", "Cursors", "Fonts", "Sounds", "Textures", "Graphics"]
    private var items: [NovaPreset] {
        switch category {
        case "Cursors": return BuiltInAssets.cursors
        case "Fonts": return store.fonts
        case "Sounds": return BuiltInAssets.sounds
        case "Textures": return BuiltInAssets.textures
        default: return []
        }
    }
    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                Label("Preset Gallery",systemImage: "sparkles").font(store.font(20,.bold))
                Text("Pick a ready-made setup or customize one category at a time.")
                    .font(store.font(13)).foregroundStyle(.white.opacity(0.74))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(categories,id: \.self) { name in
                            Button { category = name } label: {
                                Text(name).font(store.font(12,.semibold))
                                    .padding(.horizontal, 13).padding(.vertical, 8)
                                    .background(category == name ? store.accent.opacity(0.25) : .white.opacity(0.06),in: Capsule())
                                    .foregroundStyle(category == name ? store.accent : .white.opacity(0.70))
                            }.buttonStyle(.plain)
                        }
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 250),spacing: 10)],spacing: 10) {
                    if category == "Setups" {
                        ForEach(BuiltInAssets.setups) { setup in
                            VStack(alignment: .leading,spacing: 8) {
                                RoundedRectangle(cornerRadius: 9)
                                    .fill(LinearGradient(colors: [Color(hex: setup.color),store.background],startPoint: .topLeading,endPoint: .bottomTrailing))
                                    .frame(height: 55)
                                    .overlay(alignment: .leading) { Image(systemName: "square.stack.3d.up.fill").padding(12) }
                                Text(setup.name).font(store.font(14,.bold))
                                Text("Font, cursor, sound, texture and flag draft")
                                    .font(store.font(11)).foregroundStyle(.white.opacity(0.74))
                                NovaButton(title: "Load setup") { pending = setup }
                            }.padding(11).frame(maxWidth: .infinity, alignment: .leading)
                                .background(.black.opacity(0.15),in: RoundedRectangle(cornerRadius: 13))
                        }
                    } else if category == "Graphics" {
                        ForEach(BuiltInAssets.setups) { setup in
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: "slider.horizontal.3").font(.system(size: 24)).foregroundStyle(Color(hex: setup.color))
                                Text(setup.name).font(store.font(14,.bold))
                                Text("Texture \(setup.flags.texture) · MSAA \(setup.flags.msaa == 0 ? "default" : "\(setup.flags.msaa)x")")
                                    .font(store.font(11)).foregroundStyle(.white.opacity(0.74))
                                NovaButton(title: "Load draft") {
                                    store.state.robloxFlags = setup.flags
                                    store.modBuildMessage = "Graphics draft loaded. Use Apply flags below to save it."
                                    store.modBuildFailed = false
                                }
                            }.padding(11).frame(maxWidth: .infinity,alignment: .leading)
                                .background(.black.opacity(0.15),in: RoundedRectangle(cornerRadius: 13))
                        }
                    } else {
                        ForEach(items) { item in
                            VStack(alignment: .leading,spacing: 8) {
                                preview(item)
                                Text(item.name).font(store.font(14,.bold))
                                Text(item.detail).font(store.font(11)).foregroundStyle(.white.opacity(0.74))
                                HStack(spacing: 5) {
                                    NovaButton(title: "Use") { store.chooseBuiltIn(category, item.id) }
                                    if category == "Sounds" {
                                        RoundIcon(icon: "play.fill",label: "Preview sound") {
                                            previewSound?.stop()
                                            let preview = (item.file as NSString).deletingPathExtension + ".wav"
                                            previewSound = (try? BuiltInAssets.data(preview)).flatMap { NSSound(data: $0) }
                                            previewSound?.play()
                                        }
                                    }
                                }
                            }.padding(11).frame(maxWidth: .infinity,alignment: .leading)
                                .background(.black.opacity(0.15),in: RoundedRectangle(cornerRadius: 13))
                        }
                    }
                }
                if category == "Fonts" { FontTips(downloader: store.modDownloader) }
                Text("Presets change selected assets. Build the copy to use them. Graphics flags require Apply flags.")
                    .font(store.font(11)).foregroundStyle(.white.opacity(0.74))
            }
        }
        .onAppear { _ = BuiltInAssets.registeredFonts }
        .alert(item: $pending) { setup in
            Alert(title: Text("Load \(setup.name)?"),
                  message: Text("This replaces your current mod selections and graphics draft. Existing built copies and imported packs stay on disk."),
                  primaryButton: .default(Text("Load setup")) { store.loadSetup(setup) },
                  secondaryButton: .cancel())
        }
    }
    @ViewBuilder private func preview(_ item: NovaPreset) -> some View {
        if category == "Fonts" {
            Text("Aa 123").font(.custom(item.font, size: 24))
                .frame(maxWidth: .infinity).frame(height: 55)
                .foregroundStyle(store.accent)
        } else if category == "Cursors" || category == "Textures",
           let data = try? BuiltInAssets.data(item.file), let image = NSImage(data: data) {
            Image(nsImage: image).resizable()
                .interpolation(category == "Cursors" ? .none : .high)
                .scaledToFit().frame(maxWidth: .infinity).frame(height: 55)
                .background(store.background,in: RoundedRectangle(cornerRadius: 8))
        } else {
            Image(systemName: item.icon).font(.system(size: 25,weight: .medium))
                .foregroundStyle(store.accent).frame(height: 55)
        }
    }
}
