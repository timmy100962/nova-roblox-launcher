import SwiftUI
import AppKit
import CoreText

extension BuiltInAssets {
    static let registeredFonts: Void = {
        for font in fonts {
            if let root = try? root() {
                CTFontManagerRegisterFontsForURL(root.appendingPathComponent(font.file) as CFURL, .process, nil)
            }
        }
    }()
}

extension LauncherStore {
    func chooseBuiltIn(_ kind: String, _ id: String) {
        do {
            var p = mods
            let list: [NovaPreset]
            switch kind {
            case "Fonts": list = fonts
            case "Cursors": list = BuiltInAssets.cursors
            default: list = BuiltInAssets.sounds
            }
            guard let item = list.first(where: { $0.id == id }) else { return }
            switch kind {
            case "Fonts":
                p.fontData = try item.added == nil ? BuiltInAssets.data(item.file) : Data(contentsOf: directory.appendingPathComponent(item.file))
                p.fontExtension = (item.file as NSString).pathExtension; p.fontLabel = item.name; p.fontEnabled = true
            case "Cursors":
                p.cursorData = try BuiltInAssets.data(item.file)
                p.cursorPresetName = item.name; p.cursorTip = nil; p.cursorEnabled = true
            default:
                p.soundData = try BuiltInAssets.data(item.file)
                p.soundLabel = item.name; p.soundEnabled = true
                p.soundTarget = item.id == "brick" ? "oof.ogg" : "ouch.ogg"
            }
            state.robloxMods = p
            modBuildMessage = "\(item.name) selected. Build the copy to use it."
            modBuildFailed = false
        } catch {
            modBuildMessage = "Could not load the preset: \(error.localizedDescription)"
            modBuildFailed = true
        }
    }
}

struct PresetGallery: View {
    @EnvironmentObject var store: LauncherStore
    @State private var category = "Fonts"
    @State private var previewSound: NSSound?
    private let categories = ["Fonts", "Sounds"]
    private var items: [NovaPreset] {
        category == "Fonts" ? store.fonts : BuiltInAssets.sounds
    }
    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                Label("Fonts and sounds",systemImage: "textformat").font(store.font(20,.bold))
                Text("Pick a font or a sound for Roblox, then build the copy.")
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
                if category == "Fonts" { FontTips(downloader: store.modDownloader) }
            }
        }
        .onAppear { _ = BuiltInAssets.registeredFonts }
    }
    @ViewBuilder private func preview(_ item: NovaPreset) -> some View {
        if category == "Fonts" {
            Text("Aa 123").font(.custom(item.font, size: 24))
                .frame(maxWidth: .infinity).frame(height: 55)
                .foregroundStyle(store.accent)
        } else {
            Image(systemName: item.icon).font(.system(size: 25,weight: .medium))
                .foregroundStyle(store.accent).frame(height: 55)
        }
    }
}
