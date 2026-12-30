import AppKit
import SwiftUI
import UniformTypeIdentifiers
import CoreGraphics

extension LauncherStore {
    var flags: FlagPreferences { state.robloxFlags ?? FlagPreferences() }
    func flagBinding<T>(_ key: WritableKeyPath<FlagPreferences, T>) -> Binding<T> {
        Binding(get: { self.flags[keyPath: key] }, set: { value in
            var flags = self.flags; flags[keyPath: key] = value; self.state.robloxFlags = flags
        })
    }
    func applyFlags() {
        do { try RobloxFlags.apply(flags, directory: directory); notify("Roblox graphics flags saved.") }
        catch { notify(error.localizedDescription) }
    }
    func restoreFlags() {
        do { try RobloxFlags.restore(directory: directory); notify("Previous Roblox flags restored.") }
        catch { notify(error.localizedDescription) }
    }
    func importPack() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let pack = try RobloxPacks.importFolder(url, directory: directory)
            var p = mods; p.packIDs.append(pack.id); state.robloxMods = p
            notify("Mod pack imported.")
        } catch { notify(error.localizedDescription) }
    }
    func togglePack(_ id: String, enabled: Bool) {
        var p = mods
        p.packIDs.removeAll { $0 == id }
        if enabled { p.packIDs.append(id) }
        state.robloxMods = p
        gameShaders.refresh() // It draws the sky of a mod.
    }
    var mods: RobloxModProfile { state.robloxMods ?? RobloxModProfile() }
    func modBinding<T>(_ key: WritableKeyPath<RobloxModProfile, T>) -> Binding<T> {
        Binding(get: { self.mods[keyPath: key] }, set: { value in
            var profile = self.mods
            profile[keyPath: key] = value
            self.state.robloxMods = profile
        })
    }
    var modBuildIssue: String? {
        let p = mods
        guard p.hasEnabledMods else { return "Choose a mod first, like a sky below." }
        if p.fontEnabled && (p.fontData == nil || !["ttf", "otf"].contains(p.fontExtension)) {
            return "Choose a TTF or OTF font, or turn off Replace UI fonts."
        }
        if p.loadingStyle == .image && !(p.loadingImage.map(RobloxLoadingArt.validImage) ?? false) {
            return "Choose a valid loading image, or select another loading style."
        }
        if p.soundEnabled && p.soundData == nil {
            return "Choose an OGG sound, or turn off Replace client sound."
        }
        return nil
    }
    var managedReady: Bool {
        guard let record = managedRecord, record.profile == mods, mods.hasEnabledMods else { return false }
        return RobloxModBuilder.isCurrent(RobloxModBuilder.appURL(directory, record.versionID))
    }
    func enableGeneratedCursor() {
        var p = mods
        p.cursorEnabled = true; p.cursorData = nil; p.cursorPresetName = nil
        state.robloxMods = p
        modBuildMessage = "Colored cursor enabled. You can now build the copy."
        modBuildFailed = false
    }
    private func chooseArt() -> Data? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png,.jpeg,.heic]
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0, size <= 8_000_000 else { notify("Choose an image under 8 MB."); return nil }
            let data = try Data(contentsOf: url)
            guard RobloxLoadingArt.validImage(data) else { notify("Choose an image up to 8192 pixels per side."); return nil }
            return data
        } catch { notify("Could not read the image."); return nil }
    }
    func importLoadingImage() {
        guard let data = chooseArt() else { return }
        var p = mods; p.loadingImage = data; p.loadingStyle = .image; state.robloxMods = p
        notify("Loading image selected. Rebuild the copy to apply.")
    }
    func importHomeImage() {
        guard let data = chooseArt() else { return }
        setRobloxHome { $0.image = data; $0.style = .image }
        notify("Your Roblox background is set.")
    }
    func importRobloxAsset(_ kind: String) {
        let panel = NSOpenPanel()
        switch kind {
        case "font": panel.allowedContentTypes = [UTType(filenameExtension: "ttf")!, UTType(filenameExtension: "otf")!]
        case "cursor": panel.allowedContentTypes = [.png]
        default: panel.allowedContentTypes = [UTType(filenameExtension: "ogg")!]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            let limit = kind == "font" ? 12_000_000 : kind == "cursor" ? 2_000_000 : 8_000_000
            guard size > 0 && size <= limit else { notify("This file is too large."); return }
            let data = try Data(contentsOf: url)
            var p = mods
            if kind == "font" {
                guard let provider = CGDataProvider(data: data as CFData), CGFont(provider) != nil else {
                    notify("This font could not be read."); return
                }
                p.fontData = data; p.fontExtension = url.pathExtension.lowercased()
                p.fontLabel = url.lastPathComponent; p.fontEnabled = true
            } else if kind == "cursor" {
                guard RobloxModBuilder.pngIsValid(data) else { notify("Choose a PNG up to 1024 × 1024."); return }
                p.cursorData = data; p.cursorPresetName = nil; p.cursorEnabled = true
            } else {
                guard data.starts(with: Data("OggS".utf8)) else { notify("Choose an OGG audio file."); return }
                p.soundData = data; p.soundLabel = url.lastPathComponent; p.soundEnabled = true
            }
            state.robloxMods = p; notify("Asset imported.")
        } catch { notify("Could not read the file.") }
    }
    func buildManagedRoblox() {
        guard !modBusy else { return }
        if let issue = modBuildIssue {
            modBuildMessage = issue; modBuildFailed = true; return
        }
        let profile = mods, folder = directory
        modBusy = true
        modBuildMessage = "Copying and verifying Roblox. This can take a minute."
        modBuildFailed = false
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    let built = try RobloxModBuilder.build(profile: profile, directory: folder)
                    RobloxModBuilder.removeOldBuilds(folder, keeping: built.versionID, running: RobloxModBuilder.running)
                    return built
                }.value
                managedRecord = result
                modBuildMessage = "Copy built successfully. Now press Launch Roblox. If Roblox is open, quit it first."
                modBuildFailed = false
            } catch {
                let message = "Build failed: \(error.localizedDescription)"
                modBuildMessage = message; modBuildFailed = true
                try? Data(message.utf8).write(to: folder.appendingPathComponent("mod-build.log"), options: .atomic)
            }
            modBusy = false
        }
    }
    private var moddedApp: URL? { managedReady ? managedRecord.map { RobloxModBuilder.appURL(directory, $0.versionID) } : nil }
    /// False when nothing was opened, so callers don't cover the reason with a success message.
    func openRoblox(_ link: URL) -> Bool {
        let modded = mods.hasEnabledMods
        var running = RobloxModBuilder.running.first
        // The normal Roblox in the menu bar would open the game without the mods.
        if modded, running?.standardizedFileURL.path != moddedApp?.standardizedFileURL.path, RobloxModBuilder.onlyInMenuBar { running = nil }
        if modded, running == nil, moddedApp == nil {
            navigate(.mods); notify("Build the current Roblox mods first."); return false
        }
        switch RobloxLinks.receiver(link: link, running: running, modded: modded ? moddedApp ?? running : nil) {
        case .running(let app): open(link, with: app, newCopy: false)
        case .modded(let app): open(link, with: app, newCopy: true)
        case .busy: notify("Quit Roblox first, then open this link."); return false
        case .system: guard NSWorkspace.shared.open(link) else { notify("Could not open Roblox."); return false }
        }
        gameOverlay.arm()
        return true
    }
    func openManaged() {
        guard let app = moddedApp else { notify("Build the current mod profile first."); return }
        guard RobloxModBuilder.running.isEmpty || RobloxModBuilder.onlyInMenuBar else { notify("Quit Roblox first, then press Launch Roblox."); return }
        open(nil, with: app, newCopy: true)
        gameOverlay.arm()
    }
    private func open(_ link: URL?, with app: URL, newCopy: Bool) {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = newCopy
        let completion: @Sendable (NSRunningApplication?, Error?) -> Void = { [weak self] _, error in
            if let error { Task { @MainActor in self?.notify("Could not launch: \(error.localizedDescription)") } }
        }
        Task {
            if newCopy {
                guard await RobloxModBuilder.quitMenuBar() else { notify("Quit Roblox first. It has an icon in the menu bar at the top of the screen."); return }
            }
            if let link { NSWorkspace.shared.open([link], withApplicationAt: app, configuration: config, completionHandler: completion) }
            else { NSWorkspace.shared.openApplication(at: app, configuration: config, completionHandler: completion) }
        }
    }
    func revealManaged() {
        let folder = RobloxModBuilder.root(directory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }
}

private enum ModsDialog: String, Identifiable {
    case build, applyFlags, restoreFlags
    var id: String { rawValue }
}

struct RobloxModsView: View {
    @EnvironmentObject var store: LauncherStore
    @State private var dialog: ModsDialog?
    @State private var deleting: RobloxPack?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Panel {
                    VStack(alignment: .leading, spacing: 10) {
                        Eyebrow(text: "Roblox client")
                        Text("Mod Studio").font(store.font(25,.bold))
                        Text("Choose assets for a separate Roblox copy. Quit Roblox before launching the copy here or from your library.")
                            .font(store.font(14)).foregroundStyle(.white.opacity(0.74))
                        Text("Roblox warns that modified clients can lead to account action. Use Studio for supported in-game UI changes.")
                            .font(store.font(12)).foregroundStyle(Color(hex: "#FFD078"))
                        HStack {
                            NovaButton(title: store.modBusy ? "Building…" : "Build modded copy",icon: "shippingbox",primary: true) {
                                if let issue = store.modBuildIssue {
                                    store.modBuildMessage = issue; store.modBuildFailed = true
                                } else { dialog = .build }
                            }
                                .disabled(store.modBusy)
                            NovaButton(title: "Launch Roblox",icon: "play.fill") { store.openManaged() }
                                .disabled(!store.managedReady || store.modBusy)
                        }
                        if !store.mods.hasEnabledMods {
                            NovaButton(title: "Enable colored cursor",icon: "cursorarrow") { store.enableGeneratedCursor() }
                            Text("Pick a sky, a mod or FPS mode below, or enable the colored cursor to start.")
                                .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                        }
                        if let message = store.modBuildMessage {
                            Text(message).font(store.font(13,.medium))
                                .foregroundStyle(store.modBuildFailed ? Color(hex: "#FF9999") : Color(hex: "#52E3AE"))
                                .textSelection(.enabled)
                        }
                        Text(store.managedReady ? "Current profile is built." : "Build a copy after choosing your mods.")
                            .font(store.font(12)).foregroundStyle(store.managedReady ? Color(hex: "#52E3AE") : .white.opacity(0.55))
                    }
                }
                GetModsPanel(downloader: store.modDownloader) { dialog = .build }
                SkyPanel(controller: store.gameShaders)
                FPSPanel()
                CrosshairPanel()
                GameShaderPanel(controller: store.gameShaders)
                RobloxHomePanel(controller: store.gameShaders)
                PresetGallery()
                LoadingScreenStudio()
                LazyVGrid(columns: [GridItem(.flexible(),alignment: .top),GridItem(.flexible(),alignment: .top)],spacing: 15) {
                    Panel {
                        VStack(alignment: .leading, spacing: 13) {
                            Label("Roblox font",systemImage: "textformat").font(store.font(17,.bold))
                            Toggle("Replace UI fonts",isOn: store.modBinding(\.fontEnabled)).tint(store.accent)
                            Text(store.mods.fontLabel.isEmpty ? "No font selected" : store.mods.fontLabel)
                                .font(store.font(12)).foregroundStyle(.white.opacity(0.74)).lineLimit(2)
                            NovaButton(title: "Choose TTF / OTF",icon: "folder") { store.importRobloxAsset("font") }
                        }
                    }
                    Panel {
                        VStack(alignment: .leading, spacing: 13) {
                            Label("Roblox cursor",systemImage: "cursorarrow").font(store.font(17,.bold))
                            Toggle("Replace arrow cursors",isOn: store.modBinding(\.cursorEnabled)).tint(store.accent)
                            ColorPicker("Generated color",selection: Binding(get: { Color(hex: store.mods.cursorColor) },set: {
                                if let hex = $0.hexString {
                                    var p = store.mods; p.cursorColor = hex; p.cursorData = nil; p.cursorPresetName = nil; store.state.robloxMods = p
                                }
                            }),supportsOpacity: false)
                            Text(store.mods.cursorPresetName ?? (store.mods.cursorData == nil ? "Generated arrow" : "Custom PNG selected"))
                                .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                            HStack {
                                NovaButton(title: "Choose PNG",icon: "photo") { store.importRobloxAsset("cursor") }
                                if store.mods.cursorData != nil {
                                    NovaButton(title: "Generated") {
                                        var p = store.mods; p.cursorData = nil; p.cursorPresetName = nil; store.state.robloxMods = p
                                    }
                                }
                            }
                        }
                    }
                    Panel {
                        VStack(alignment: .leading, spacing: 13) {
                            Label("Roblox sound",systemImage: "speaker.wave.2").font(store.font(17,.bold))
                            Toggle("Replace client sound",isOn: store.modBinding(\.soundEnabled)).tint(store.accent)
                            Picker("Sound target",selection: Binding(
                                get: { store.mods.soundTarget ?? "ouch.ogg" },
                                set: { value in var p = store.mods; p.soundTarget = value; store.state.robloxMods = p }
                            )) {
                                Text("Damage · ouch").tag("ouch.ogg")
                                Text("Legacy death · oof").tag("oof.ogg")
                            }
                            Text("Try Brick Clatter in the preset gallery. Games may use their own sounds.")
                                .font(store.font(11)).foregroundStyle(.white.opacity(0.74))
                            Text(store.mods.soundLabel.isEmpty ? "No sound selected" : store.mods.soundLabel)
                                .font(store.font(12)).foregroundStyle(.white.opacity(0.74)).lineLimit(2)
                            NovaButton(title: "Choose OGG",icon: "folder") { store.importRobloxAsset("sound") }
                        }
                    }
                    Panel {
                        VStack(alignment: .leading, spacing: 13) {
                            Label("Managed copies",systemImage: "folder").font(store.font(17,.bold))
                            Text("Your original Roblox installation is left alone. Building a new copy deletes the older ones. A copy that's open goes the next time you build.")
                                .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                            NovaButton(title: "Open copies folder",icon: "folder") { store.revealManaged() }
                        }
                    }
                }
                if let texture = store.mods.texturePreset {
                    Panel {
                        HStack {
                            Text("Texture preset: \(texture)").font(store.font(14,.semibold))
                            Spacer()
                            NovaButton(title: "Clear texture preset") {
                                var p = store.mods; p.texturePreset = nil; store.state.robloxMods = p
                            }
                        }
                    }
                }
                Panel {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Mod packs",systemImage: "square.stack.3d.up").font(store.font(17,.bold))
                        Text("Mods you got with a link are here, too. You can also import a folder that has a content or PlatformContent folder inside, like Roblox has. Built-in choices take priority.")
                            .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                        NovaButton(title: "Import mod folder",icon: "folder.badge.plus") { store.importPack() }
                        ForEach(RobloxPacks.list(store.directory)) { pack in
                            HStack(spacing: 12) {
                                Toggle(isOn: Binding(
                                    get: { store.mods.packIDs.contains(pack.id) },
                                    set: { store.togglePack(pack.id, enabled: $0) }
                                )) {
                                    Text("\(pack.name) · \(pack.files.count) files").font(store.font(13,.semibold))
                                    if let credit = pack.credit { Text(credit).font(store.font(11)).foregroundStyle(.white.opacity(0.74)) }
                                }.tint(store.accent)
                                RoundIcon(icon: "trash",label: "Delete \(pack.name)") { deleting = pack }
                            }
                        }
                    }
                }
                Panel {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Graphics Fast Flags",systemImage: "slider.horizontal.3").font(store.font(17,.bold))
                        Text("These optional settings apply to all Roblox launches on this Mac. Roblox may ignore unsupported flags.")
                            .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                        Picker("Texture quality",selection: store.flagBinding(\.texture)) {
                            Text("Default").tag(-1)
                            Text("Level 0").tag(0); Text("Level 1").tag(1); Text("Level 2").tag(2); Text("Level 3").tag(3)
                        }
                        Picker("MSAA samples",selection: store.flagBinding(\.msaa)) {
                            Text("Default").tag(0)
                            ForEach([2,4,8],id: \.self) { Text("\($0)x").tag($0) }
                        }
                        HStack {
                            NovaButton(title: "Apply flags",primary: true) { dialog = .applyFlags }
                                .disabled(store.flags.texture == -1 && store.flags.msaa == 0)
                            NovaButton(title: "Restore backup") { dialog = .restoreFlags }
                                .disabled(RobloxFlags.backup(store.directory) == nil)
                        }
                    }
                }
                Text("Roblox updates can change asset paths. Nova checks the signature of your Roblox before copying it and does not patch Roblox game code. Some Roblox UI elements use game-provided fonts and cursors.")
                    .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
            }.padding(28)
        }
        .confirmationDialog("Delete \(deleting?.name ?? "this mod")?",isPresented: Binding(get: { deleting != nil },set: { if !$0 { deleting = nil } }),presenting: deleting) { pack in
            Button("Delete",role: .destructive) { store.removePack(pack.id) }
        } message: { _ in Text("This deletes Nova's copy of the mod. You can install it again later.") }
        .alert(item: $dialog) { item in
            switch item {
            case .build:
                return Alert(
                    title: Text("Build a separate Roblox copy?"),
                    message: Text("Nova will copy Roblox and replace selected assets. The copy loses Roblox's own signature, and your installed Roblox stays as it is. Roblox warns that modified clients may lead to account action. Studio is the supported option for your own games."),
                    primaryButton: .default(Text("Build copy")) { store.buildManagedRoblox() },
                    secondaryButton: .cancel()
                )
            case .applyFlags, .restoreFlags:
                return Alert(
                    title: Text("Change shared Roblox settings?"),
                    message: Text("This changes the shared Roblox ClientAppSettings.json. Nova keeps a backup and will not overwrite settings changed by another app."),
                    primaryButton: .default(Text("Confirm")) {
                        if item == .applyFlags { store.applyFlags() } else { store.restoreFlags() }
                    },
                    secondaryButton: .cancel()
                )
            }
        }
    }
}

struct LoadingScreenStudio: View {
    @EnvironmentObject var store: LauncherStore
    private var style: Binding<RobloxLoadingStyle> {
        Binding(get: { store.mods.loadingStyle ?? .original }, set: { value in
            var p = store.mods; p.loadingStyle = value; store.state.robloxMods = p
        })
    }
    private func color(_ key: WritableKeyPath<RobloxModProfile, String?>, fallback: String) -> Binding<String> {
        Binding(get: { store.mods[keyPath: key] ?? fallback }, set: { value in
            var p = store.mods; p[keyPath: key] = value; store.state.robloxMods = p
        })
    }
    var body: some View {
        Panel {
            VStack(alignment: .leading,spacing: 13) {
                Label("Roblox loading screen",systemImage: "photo.on.rectangle").font(store.font(19,.bold))
                Text("This replaces the local loading background texture in the built copy. Games may supply their own loading screen.")
                    .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                Picker("Loading background",selection: style) {
                    ForEach(RobloxLoadingStyle.allCases) { Text($0.rawValue).tag($0) }
                }
                if style.wrappedValue != .original {
                    if style.wrappedValue != .image {
                        HexEditor(label: "Color",value: color(\.loadingColor,fallback: "#10121E"))
                    }
                    if style.wrappedValue == .gradient {
                        HexEditor(label: "Second color",value: color(\.loadingAccent,fallback: "#34245A"))
                    }
                    if style.wrappedValue == .image {
                        NovaButton(title: "Choose image",icon: "photo") { store.importLoadingImage() }
                    }
                    if let data = try? RobloxLoadingArt.render(store.mods), let image = NSImage(data: data) {
                        Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 180)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    Text("Build the copy to apply. Custom loading art takes priority over preset textures.")
                        .font(store.font(11)).foregroundStyle(.white.opacity(0.74))
                }
            }
        }
    }
}
