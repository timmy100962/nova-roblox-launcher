import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Movement sounds, emoji colors and plain textures, on the Roblox Mods page.
struct MoreMods: View {
    @EnvironmentObject var store: LauncherStore
    private func small(_ text: String) -> some View { Text(text).font(store.font(12)).foregroundStyle(.white.opacity(0.74)).fixedSize(horizontal: false, vertical: true) }
    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                Label("Movement sounds", systemImage: "figure.walk").font(store.font(17, .bold))
                ForEach(SoundSpot.allCases) { spot in
                    HStack {
                        Text(spot.name).font(store.font(13, .semibold)).frame(width: 110, alignment: .leading)
                        Menu(store.mods.sounds?[spot.rawValue]?.name ?? "Roblox's own") {
                            Button("Roblox's own") { store.setSound(nil, for: spot) }
                            ForEach(BuiltInAssets.sounds) { item in Button(item.name) { if let data = try? BuiltInAssets.data(item.file) { store.setSound(ModSound(name: item.name, data: data), for: spot) } } }
                            Divider()
                            Button("Your own file…") { store.pickSound(for: spot) }
                        }.frame(maxWidth: 220)
                        if let sound = store.mods.sounds?[spot.rawValue] { Button { SoundPreview.play(sound.data) } label: { Image(systemName: "play.fill") }.buttonStyle(.plain).help("Listen") }
                    }
                }
                small("MP3 or OGG, up to 2 MB. Only you hear them, and games with their own sounds keep those.")
            }
        }
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                Label("Emojis and textures", systemImage: "face.smiling").font(store.font(17, .bold))
                Picker("Emoji color", selection: Binding(get: { store.mods.emoji }, set: { store.setEmoji($0) })) {
                    Text("Roblox's own").tag(EmojiStyle?.none)
                    ForEach(EmojiStyle.allCases) { Text($0.rawValue).tag(Optional($0)) }
                }.frame(maxWidth: 300)
                small("Changes the colors of emojis in Roblox, like in the chat. Only you see it.")
                Divider()
                Toggle("Plain textures", isOn: Binding(get: { store.mods.plainTextures == true }, set: { store.setPlain($0) })).tint(store.accent)
                small("Makes plastic, studs and water smooth. Grass, brick and wood come from Roblox's servers, so those stay. FPS mode already does this.")
            }
        }
    }
}

@MainActor enum SoundPreview {
    private static var sound: NSSound?
    static func play(_ data: Data) { sound?.stop(); sound = NSSound(data: data); sound?.play() }
}

extension LauncherStore {
    func setEmoji(_ style: EmojiStyle?) { choose(style.map { "\($0.rawValue) emojis selected." } ?? "Roblox's own emojis selected.") { $0.emoji = style } }
    func setPlain(_ on: Bool) { choose(on ? "Plain textures selected." : "Plain textures turned off.") { $0.plainTextures = on ? true : nil } }
    func setSound(_ sound: ModSound?, for spot: SoundSpot) {
        choose("\(spot.name): \(sound?.name ?? "Roblox's own sound").") { p in var all = p.sounds ?? [:]; all[spot.rawValue] = sound; p.sounds = all.isEmpty ? nil : all }
    }
    func pickSound(for spot: SoundSpot) {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.mp3, UTType(filenameExtension: "ogg") ?? .audio]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), ModSound.fits(data) else { notify("Pick an MP3 or OGG file up to 2 MB."); return }
        setSound(ModSound(name: url.lastPathComponent, data: data), for: spot)
    }
}
